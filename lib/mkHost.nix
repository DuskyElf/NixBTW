# Assembles one host's NixOS and home configs; identity from
# hosts/<name>/config.nix reaches every module as `hostConfig`. checkHalf fails
# eval when a split app lands in the wrong list, which would otherwise apply
# quietly. Evaluate with e.g.:
#   nix eval --raw --no-write-lock-file "path:$PWD#nixosConfigurations.asus.config.system.build.toplevel.drvPath"
{
  inputs,
  pkgs,
  jail,
}:
{
  host,
  ...
}:
assert host ? config && host ? system && host ? home;
let
  lib = inputs.nixpkgs-stable.lib;
  hostConfig = (import ./host.nix { inherit lib; }).load host.config;
  brightness = import ./brightness.nix {
    pkgs = pkgs.stable;
    backlight = hostConfig.hardware.backlight;
  };

  # `apps/x/home.nix`/`system.nix` declare their half by name; anything else passes.
  appsDir = "${toString ../apps}/";
  repoDir = "${toString ../.}/";

  halfOf =
    module:
    let
      path = if builtins.isPath module then toString module else "";
    in
    if lib.hasPrefix appsDir path then
      if lib.hasSuffix "/home.nix" path then
        "home"
      else if lib.hasSuffix "/system.nix" path then
        "system"
      else
        null
    else
      null;

  checkHalf =
    kind: modules:
    builtins.map (
      module:
      let
        half = halfOf module;
      in
      if half == null || half == kind then
        module
      else
        throw "${hostConfig.hostName}: ${lib.removePrefix repoDir (toString module)} is a ${half} module, imported into the ${kind} list"
    ) modules;

  # Packages CI builds and publishes: selected kernel and nvidia driver,
  # plus packages marked passthru.declaredForCache (flake declaredPackages).
  isDeclared = pkg: (pkg.passthru.declaredForCache or false) == true;

  # Mistakes that would evaluate clean yet install nothing fail here: the
  # old host.apps block, and ssh.aliases without the module rendering it.
  opensshHome = ../apps/openssh/home.nix;

  host' =
    if host ? apps then
      throw "${hostConfig.hostName}: host.apps is gone; import each app module into the system or home list"
    else if hostConfig.ssh.aliases != { } && !builtins.elem opensshHome host.home then
      throw "${hostConfig.hostName}: ssh.aliases is set, so ${lib.removePrefix repoDir (toString opensshHome)} belongs in the home list"
    else
      host;


  nixos = lib.nixosSystem {
    inherit (pkgs) system;
    specialArgs = {
      inherit
        inputs
        jail
        hostConfig
        ;
      pkgs-unstable-frozen = pkgs.unstable-frozen;
      pkgs-kernel-update = pkgs.kernel-update;
    };
    modules = [
      # Without this, nixpkgs.hostPlatform has no value; lib/pkgs.nix is the source.
      { nixpkgs.hostPlatform = pkgs.system; }
      ../base/core.nix
    ]
    ++ checkHalf "system" host'.system
    # Only an install reads this; an installed host must not carry it.
    ++ lib.optionals (host ? disko) [
      inputs.disko.nixosModules.disko
      host.disko
    ];
  };

  home = inputs.home-manager.lib.homeManagerConfiguration {
    pkgs = pkgs.stable;
    modules = [
      ../base/home.nix
    ]
    ++ checkHalf "home" host'.home;
    extraSpecialArgs = {
      inherit
        inputs
        jail
        hostConfig
        brightness
        ;
      pkgs-unstable-frozen = pkgs.unstable-frozen;
      pkgs-unstable-small-daily = pkgs.unstable-small-daily;
      pkgs-voxtype-fork = pkgs.voxtype-fork;
    };
  };

  declaredPackages =
    let
      s = nixos.config;
      h = home.config;
      listed = map (pkg: pkg.drvPath) (
        builtins.filter isDeclared (s.environment.systemPackages ++ h.home.packages)
      );
      explicit = [
        s.boot.kernelPackages.kernel.drvPath
      ]
      ++ lib.optional ((s.hardware.nvidia.package or null) != null) s.hardware.nvidia.package.drvPath;
    in
    lib.unique (explicit ++ listed);
in
{
  # flake.nix names its outputs from these.
  inherit
    hostConfig
    nixos
    home
    declaredPackages
    ;
}
