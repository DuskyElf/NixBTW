# Compatibility entry point; deps are tack pins via `import ./.tack`
# (ADR 0002, 0003, 0013). All computation lives in lib/.
{
  description = "DuskyElf's dotfiles";

  outputs =
    { self, ... }@args:
    let
      inputs = (import ./.tack) { overrides = args.tackOverrides or { }; };

      dotfiles = import ./lib { inherit inputs; };
      hosts = dotfiles.hosts;
    in
    {
      # Pins CI moves, from each host's dailyUpdate.pins (a host edit, not a
      # workflow edit): nix eval --json ".#dailyPins"
      dailyPins = builtins.listToAttrs (
        map (host: {
          name = host.hostConfig.hostName;
          value = host.hostConfig.dailyUpdate.pins;
        }) hosts
      );

      # Each host's kernel version from its stable-kernel.nix, so CI never
      # re-derives the selection: nix eval --json "path:$PWD#kernelVersions"
      kernelVersions = builtins.listToAttrs (
        map (host: {
          name = host.hostConfig.hostName;
          value = host.nixos.config.boot.kernelPackages.kernel.version;
        }) hosts
      );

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

      # `nix fmt` runs treefmt over treefmt.toml, the same config `nix-shell --run treefmt` reads.
      formatter.${dotfiles.pkgs.system} = dotfiles.pkgs.stable.treefmt;
    };
}
