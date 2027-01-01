# Every machine: account, hostname, nix settings, desktop-free basics.
# Screen/battery/human assumptions live in workstation.nix; bootloader per host.
{
  lib,
  pkgs,
  hostConfig,
  ...
}:
{
  nixpkgs.config.allowUnfree = true;

  # Stable's aggregator needs modules.cer, which MODULE_SIG=no kernels lack;
  # tolerate the missing file so the merge works for both.
  nixpkgs.overlays = [ (import ../lib/overlays/aggregate-modules.nix) ];

  # Groups are policy, so they stay here; login name is host data.
  users.users.${hostConfig.user.name} = {
    isNormalUser = true;
    shell = pkgs.${hostConfig.user.shell};
    description = hostConfig.user.description;
    home = hostConfig.user.home;
    # Headless hosts have no session for the daily timer; linger starts at boot.
    linger = lib.mkIf hostConfig.dailyUpdate.linger true;
    extraGroups = [
      # No "input": that group reads /dev/input and could keylog the sudo
      # password. keyd runs as a system service; evdev tools get sudo instead.
      "wheel"
    ];
  };

  # Tuned kernels lack buildDTBs, so 26.11's default fails eval; pin off.
  hardware.deviceTree.enable = false;

  networking = {
    hostName = hostConfig.hostName;
    # No LAN services here: remote access is tailnet-only. A host opens a LAN
    # port where it declares that service.
    firewall.enable = true;
  };

  # Cache off: a fresh timestamp would let the login user run `sudo -n`
  # anything for the window (ADR 0010).
  security.sudo.extraConfig = "Defaults timestamp_timeout=0";

  time.timeZone = hostConfig.timeZone;
  i18n.defaultLocale = hostConfig.locale.default;

  # Pin-based nixpkgs has no channels; the stub only warns on nix-shell.
  nix.channel.enable = false;

  nix.settings = {
    # Trusted users can run post-build hooks as root; trust is root-only.
    trusted-users = lib.mkForce [ "root" ];

    # Hosts pushing builds add theirs in their system.nix.
    substituters = [
      "https://cache.nixos.org"
      "https://cache.nixos-cuda.org"
      "https://cache.numtide.com"
    ];

    trusted-public-keys = [
      "cache.nixos-cuda.org:74DUi4Ye579gUqzH4ziL9IyiJBlDpMRn9MBN8oNan9M="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];

    experimental-features = [
      "nix-command"
      "flakes"
    ];

    # Cap parallel downloads so a build cannot starve browsing on
    # this connection (defaults: 16 jobs / 25 connections).
    max-substitution-jobs = 2;
    http-connections = 4;
  };

  # Regional formats only; strings stay at the default locale.
  i18n.extraLocaleSettings = lib.mkIf (hostConfig.locale.extra != null) {
    LC_ADDRESS = hostConfig.locale.extra;
    LC_IDENTIFICATION = hostConfig.locale.extra;
    LC_MEASUREMENT = hostConfig.locale.extra;
    LC_MONETARY = hostConfig.locale.extra;
    LC_NAME = hostConfig.locale.extra;
    LC_NUMERIC = hostConfig.locale.extra;
    LC_PAPER = hostConfig.locale.extra;
    LC_TELEPHONE = hostConfig.locale.extra;
    LC_TIME = hostConfig.locale.extra;
  };

  # Bare root setup; configured packages belong in apps/ by name.
  environment.systemPackages = [
    pkgs.vim
    pkgs.git
    pkgs.coreutils-full
    pkgs.btop
    pkgs.ripgrep
    pkgs.fd
    pkgs.jq
    pkgs.file
    pkgs.sqlite
    pkgs.bind.dnsutils
  ];

  system.stateVersion = hostConfig.stateVersion.system; # Leave it as it is
}
