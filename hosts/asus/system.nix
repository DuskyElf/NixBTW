{
  config,
  hostConfig,
  pkgs,
  lib,
  modulesPath,
  ...
}:
let
  disk = import ./disk.nix;

  # The signed cache the CI-built kernel is published to: URL, release repo,
  # signer name and public key in one file, shared with the publish workflows,
  # so a rotated key moves in one place.
  kernelCache = builtins.fromJSON (builtins.readFile ../../lib/kernel-cache.json);

  # Bump version + hash together; hash via nix-prefetch-url on the release URL.
  setupVarVersion = "0.3.1";
  setupVarEfi = pkgs.fetchurl {
    url = "https://github.com/datasone/setup_var.efi/releases/download/${setupVarVersion}/setup_var.efi";
    hash = "sha256-y+V3e2EnbT81BqKLNIRTJukvbBcb/1kXfjkS/iD0mEA=";
  };
  # UX581GV BIOS v309 offsets in Setup(0x1). Single source for the entries below.
  biosUnlockVars = {
    varstore = "Setup(0x1)";
    overclockingLock = "0x78C";
    cfgLock = "0x6F0";
  };
in
{
  networking.useDHCP = lib.mkDefault true;

  # CI kernel cache (ADR 0006): the key name must match the signer exactly or
  # lookups miss silently and the kernel builds here (~2h). Unpublished kernels
  # are skipped by the daily run; a manual switch still compiles them.
  nix.settings.substituters = lib.mkAfter [ kernelCache.url ];
  nix.settings.trusted-public-keys = lib.mkAfter [
    "${kernelCache.keyName}:${kernelCache.publicKey}"
  ];

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    # Logical size, not RAM cost (only swapped pages held, compressed); with
    # no disk swap behind it, the OOM killer is the real ceiling.
    memoryPercent = 75;
  };
  boot.kernel.sysctl = {
    "vm.swappiness" = 180;
    "vm.watermark_boost_factor" = 0;
    "vm.watermark_scale_factor" = 125;
    "vm.page-cluster" = 0;
    # BBR paces through fq; without it the wifi queue bursts.
    "net.core.default_qdisc" = "fq";
  };

  # Full-size /tmp (build sandboxes need several GB there), pinned so a RAM
  # change does not move it silently.
  boot.tmp.useTmpfs = true;
  boot.tmp.tmpfsSize = "16G";
  # Labels, not UUIDs: a reformat changes every UUID (disko writes these).
  fileSystems = {
    "/" = {
      device = "/dev/disk/by-label/${disk.labels.root}";
      fsType = "f2fs";
      options = [
        "noatime"
        "compress_algorithm=zstd:3"
        "compress_mode=fs"
      ];
    };
    "/home" = {
      device = "/dev/disk/by-label/${disk.labels.home}";
      fsType = "f2fs";
      options = [
        "noatime"
        "compress_algorithm=zstd:3"
        "compress_mode=fs"
      ];
    };
    "/boot" = {
      device = "/dev/disk/by-label/${disk.labels.boot}";
      fsType = "vfat";
      options = [
        "fmask=0077"
        "dmask=0077"
      ];
    };
  };

  # User-owned at boot, so first sccache/npm start finds a writable dir.
  systemd.tmpfiles.rules = [
    "d ${hostConfig.cacheRoot} 0755 ${hostConfig.user.name} users -"
  ];

  # Bootloader is per-host hardware (no bootloader in base/core.nix).
  boot.loader = {
    systemd-boot.enable = true;
    efi.canTouchEfiVariables = true;
  };

  # This rev's kernel lacks passthru.target, so name the file explicitly.
  system.boot.loader.kernelFile = "bzImage";

  # BIOS-unlock entries (UX581GV v309); the .efi is pinned above.
  boot.loader.systemd-boot.extraFiles."EFI/tools/setup_var.efi" = setupVarEfi;

  boot.loader.systemd-boot.extraEntries = {
    "bios-read-locks.conf" = ''
      title   BIOS Unlock: Read Current Lock Status
      efi     /EFI/tools/setup_var.efi
      options ${biosUnlockVars.varstore}:${biosUnlockVars.overclockingLock} ${biosUnlockVars.varstore}:${biosUnlockVars.cfgLock}
    '';

    "bios-final-unlock.conf" = ''
      title   BIOS Unlock: DISABLE Overclocking & CFG Locks (0x00)
      efi     /EFI/tools/setup_var.efi
      options ${biosUnlockVars.varstore}:${biosUnlockVars.overclockingLock}=0x00 ${biosUnlockVars.varstore}:${biosUnlockVars.cfgLock}=0x00
    '';

    "bios-reset-lock.conf" = ''
      title   BIOS Lock: ENABLE Overclocking & CFG Locks (0x01 - Stock)
      efi     /EFI/tools/setup_var.efi
      options ${biosUnlockVars.varstore}:${biosUnlockVars.overclockingLock}=0x01 ${biosUnlockVars.varstore}:${biosUnlockVars.cfgLock}=0x01
    '';
  };

  services.undervolt = {
    enable = true;

    coreOffset = -133;
    gpuOffset = -133;

    p1 = {
      window = 28;
      limit = 62;
    };
    p2 = {
      window = 10;
      limit = 75;
    };
  };

  hardware = {
    cpu.intel = {
      updateMicrocode = config.hardware.enableRedistributableFirmware;
    };

    graphics = {
      enable = true;
      extraPackages = with pkgs; [
        intel-media-driver
        libvdpau-va-gl
        vpl-gpu-rt
        #intel-media-sdk # for older iGPUs
      ];
    };

    # dGPU is optional: a missing nvidia module is a power mode, not breakage.
    nvidia = {
      open = true;

      # Stock driver again (26.11 postdates the Linux 7.2 fix): userspace from
      # cache.nixos.org, only the kernel module from our cache. If a kernel
      # jump outruns it again, CI goes red and the mkDriver pin returns here.
      modesetting.enable = true;
      powerManagement.enable = true;
      powerManagement.finegrained = true;
      prime = {
        offload = {
          enable = true;
          enableOffloadCmd = true;
        };
        intelBusId = "PCI:0:2:0";
        nvidiaBusId = "PCI:1:0:0";
      };
    };
  };

  services.xserver.videoDrivers = [
    "modesetting"
    "nvidia"
  ];

  environment.systemPackages = with pkgs; [
    # undervolt comes in with the service above.
    intel-gpu-tools
    cudatoolkit
    #cudaPackages.cudnn
    cudaPackages.cuda_cudart
  ];

  environment.sessionVariables = {
    CUDA_PATH = "${pkgs.cudatoolkit}";
    # Module and userspace must match versions or CUDA refuses to load.
    LD_LIBRARY_PATH = "${config.hardware.nvidia.package}/lib";
    EXTRA_LDFLAGS = "-L/lib -L${config.hardware.nvidia.package}/lib";

    LIBVA_DRIVER_NAME = "iHD"; # for iGPU support from some applicaptions
  };

  boot = {
    kernelParams = [
      "mem_sleep_default=deep"
      # Intel HDR is the only interface that works on this panel (eDP 1.3);
      # nits-based, max 528. Keep =3; auto mode was inconsistent.
      "i915.enable_dpcd_backlight=3"
    ];
    initrd = {
      availableKernelModules = [
        "xhci_pci"
        "nvme"
        "usb_storage"
        "sd_mod"
      ];
      kernelModules = [ ];
    };
    kernelModules = [
      "kvm-intel"
      "msr"
    ];
    extraModulePackages = [ ];
  };

  # auto-generated stuff
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];
}
