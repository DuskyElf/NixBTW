# This laptop's kernel (ADR 0005, 0007): selection in ./stable-kernel.nix,
# configuration here; the signed cache is declared in system.nix.
{
  lib,
  pkgs-kernel-update,
  ...
}:
let
  kernel = import ./stable-kernel.nix {
    inherit (pkgs-kernel-update) lib;
    kernels = pkgs-kernel-update.linuxKernel.kernels;
  };
in
{
  # stable-kernel.nix picks the newest series with a stable patch release, so
  # a new series never needs an edit here; this is only how it is configured.
  boot.kernelPackages = pkgs-kernel-update.linuxPackagesFor (
    kernel.override {
      ignoreConfigErrors = true;

    }
  );
  # Editing this produces a kernel no cache holds until CI publishes it
  # (ADR 0006); a local build takes roughly two hours.
  boot.kernelPatches = [
    {
      name = "skylake-march";
      patch = ./skylake-march.patch;
      structuredExtraConfig = with lib.kernel; {
        # Never X86_NATIVE_CPU: it sniffs the build host's CPU, so a CI-built
        # kernel would differ from a local one at the same store path and
        # poison the cache. The -march=skylake tuning is a fixed flag in
        # skylake-march.patch instead (deterministic; runs only here).
        X86_NATIVE_CPU = lib.mkForce no;
        X86_INTEL_PSTATE = yes;
        PREEMPT = lib.mkForce yes;
        # nixpkgs' common-config turns PREEMPT_LAZY on for kernels >= 6.18,
        # and Kconfig puts it in the same choice group as PREEMPT, so both
        # set makes generate-config.pl fail with "conflicting answers!".
        PREEMPT_LAZY = lib.mkForce no;
        PREEMPT_DYNAMIC = yes;
        CPU_IDLE = yes;
        INTEL_IDLE = yes;
        SCHED_SMT = yes;
        SCHED_MC = yes;
        SCHED_MC_PRIO = yes;

        # menu must be off for TEO to run; CPU_IDLE selects menu only when TEO is off.
        CPU_IDLE_GOV_TEO = yes;
        CPU_IDLE_GOV_MENU = no;

        # nixpkgs pins 512; this part has 16 threads, so 32 keeps headroom.
        NR_CPUS = lib.mkForce (freeform "32");

        # Debug tax paid every 100ms for the machine's life.
        KFENCE = lib.mkForce no;

        # Soldered RAM, one socket: no hotplug, no DAMON consumer, no P2P DMA.
        MEMORY_HOTPLUG = lib.mkForce no;
        DAMON = lib.mkForce no;

        # zstd decompresses several times faster than xz on every modprobe.
        MODULE_COMPRESS_XZ = lib.mkForce no;
        MODULE_COMPRESS_ZSTD = yes;

        # Only livepatching/data-symbol kprobes need these; perf still works.
        KALLSYMS_ALL = no;

        # Validates every list operation; LIST_HARDENED (selected elsewhere) stays.
        DEBUG_LIST = lib.mkForce no;

        # Coffee Lake predates CET: ENDBR is a NOP, userspace can never use it.
        X86_KERNEL_IBT = no;
        X86_USER_SHADOW_STACK = lib.mkForce no;

        # BPF users here need the JIT; no fallback interpreter is kept.
        BPF_JIT_ALWAYS_ON = lib.mkForce yes;

        # BBR/fq built in, not modular: the default_qdisc sysctl runs before
        # any module could autoload; BBR holds throughput on lossy paths.
        TCP_CONG_BBR = yes;
        DEFAULT_BBR = yes;
        DEFAULT_CUBIC = no;
        NET_SCH_FQ = yes;

        # Hardware this laptop lacks: unbindable modules costing only build,
        # store and cache space. Bound here: i915, nvidia, iwlwifi,
        # snd_hda_intel, nvme, xhci, asus-nb-wmi, I2C-HID touchpads, one webcam.

        # No tuner/capture/radio/SDR. The filter line makes the promptless
        # type switches reachable; nixpkgs keeps camera/USB support on.
        MEDIA_SUPPORT_FILTER = yes;
        MEDIA_DIGITAL_TV_SUPPORT = lib.mkForce no;
        MEDIA_ANALOG_TV_SUPPORT = lib.mkForce no;
        MEDIA_PCI_SUPPORT = lib.mkForce no;
        MEDIA_RADIO_SUPPORT = no;
        MEDIA_SDR_SUPPORT = no;
        MEDIA_TEST_SUPPORT = no;
        MEDIA_PLATFORM_SUPPORT = no;

        # SOF/AVS/SoundWire binds nothing here; HDA codecs untouched.
        SND_SOC = no;

        # No /sys/bus/iio device exists on this machine.
        IIO = no;

        # Only Intel WLAN exists here; no WWAN/NFC. cfg80211/iwlwifi stay.
        WLAN_VENDOR_ADMTEK = no;
        WLAN_VENDOR_ATH = no;
        WLAN_VENDOR_ATMEL = no;
        WLAN_VENDOR_BROADCOM = no;
        WLAN_VENDOR_INTERSIL = no;
        WLAN_VENDOR_MARVELL = no;
        WLAN_VENDOR_MEDIATEK = no;
        WLAN_VENDOR_MICROCHIP = no;
        WLAN_VENDOR_MORSEMICRO = no;
        WLAN_VENDOR_NXP = no;
        WLAN_VENDOR_PURELIFI = no;
        WLAN_VENDOR_RALINK = no;
        WLAN_VENDOR_REALTEK = no;
        WLAN_VENDOR_RSI = no;
        WLAN_VENDOR_SILABS = no;
        WLAN_VENDOR_ST = no;
        WLAN_VENDOR_TI = no;
        WLAN_VENDOR_ZYDAS = no;
        WLAN_VENDOR_QUANTENNA = no;
        WWAN = no;
        NFC = no;

        # GPUs not in this machine; i915/nvidia stay. Dropping AMDGPU also
        # drops i915's HDMI-CEC hook; nothing here speaks CEC.
        DRM_AMDGPU = no;
        DRM_RADEON = no;
        DRM_NOUVEAU = no;
        DRM_XE = no;
        DRM_VMWGFX = no;
        DRM_QXL = no;
        DRM_BOCHS = no;
        DRM_CIRRUS_QEMU = no;
        DRM_VIRTIO_GPU = no;
        DRM_VKMS = no;
        DRM_GUD = no;
        DRM_AST = no;
        DRM_MGAG200 = no;
        DRM_VBOXVIDEO = no;
        DRM_GMA500 = lib.mkForce no;
        DRM_HISI_HIBMC = no;
        DRM_UDL = no;
        DRM_GM12U320 = no;
      };
    }
  ];
}
