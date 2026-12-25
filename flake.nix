# The source tree for the laptop.
#
# Dependencies are tack pins: .tack/pins.toml states intent and
# .tack/pins.lock.json names the exact commits. Both are tracked, so a fresh
# clone evaluates immediately. `import ./.tack` returns them as flake-shaped
# inputs, and that is all this file does with dependencies, so everything that
# reads the tree as a flake still works.
{
  description = "DuskyElf's dotfiles";

  # Declarations and wiring. Everything that computes lives in lib/, the
  # machine-wide config in base/, apps in apps/, the machines in hosts/.
  outputs =
    { self, ... }@args:
    let
      inputs = (import ./.tack) { overrides = args.tackOverrides or { }; };

      dotfiles = import ./lib { inherit inputs; };
      hosts = dotfiles.hosts;
    in
    {
      # The pins the daily CI run moves, keyed by host name, from each host's
      # dailyUpdate.pins. One list in the host data, read by CI here, so adding
      # a daily pin is a host edit, not a workflow edit:
      #   nix eval --json ".#dailyPins"
      dailyPins = builtins.listToAttrs (
        map (host: {
          name = host.hostConfig.hostName;
          value = host.hostConfig.dailyUpdate.pins;
        }) hosts
      );

      # The packages the daily run builds and publishes, per host, as
      # derivation paths: the kernel and nvidia driver each host selected,
      # plus every package marked passthru.declaredForCache at its definition
      # site (lib/mkHost.nix aggregates). One declaration decides both the
      # build list and the publish list:
      #   nix eval --json ".#declaredPackages"
      declaredPackages = builtins.listToAttrs (
        map (host: {
          name = host.hostConfig.hostName;
          value = host.declaredPackages;
        }) hosts
      );

      # The kernel each host runs, keyed by host name. One question to a
      # candidate pin returns every machine's answer, so CI never re-derives a
      # selection that lives in the host files:
      #   nix eval --json "path:$PWD#kernelVersions"
      # after the daily run re-locks nixpkgs-kernel-update. The value comes from
      # hosts/asus/stable-kernel.nix, which reads that pin.
      kernelVersions = builtins.listToAttrs (
        map (host: {
          name = host.hostConfig.hostName;
          value = host.nixos.config.boot.kernelPackages.kernel.version;
        }) hosts
      );

      # Both names come from hosts/<name>/config.nix, so the outputs follow a
      # host rename or a new user without an edit here.
      nixosConfigurations = builtins.listToAttrs (
        map (host: {
          name = host.hostConfig.hostName;
          value = host.nixos;
        }) hosts
      );
      homeConfigurations = builtins.listToAttrs (
        map (host: {
          name = "${host.hostConfig.user.name}@${host.hostConfig.hostName}";
          value = host.home;
        }) hosts
      );

      # `nix fmt` runs nixfmt-tree over the repo.
      formatter.${dotfiles.pkgs.system} = dotfiles.pkgs.stable.nixfmt-tree;
    };
}
