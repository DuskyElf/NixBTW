# The source tree for the laptop and the homelab.
#
# Dependencies are tack pins: .tack/pins.toml states intent and is public,
# .tack/pins.lock.json names the exact commits and is not. `import ./.tack`
# returns them as flake-shaped inputs, and that is all this file does with
# dependencies, so everything that reads the tree as a flake still works.
#
# One catch comes from that privacy: a git flake eval sees tracked files only,
# so it cannot see the ignored lock and cannot evaluate this tree. Anything
# using this flake must reference it as `path:<checkout>`, for example
# `nixos-rebuild switch --flake "path:$PWD#asus"`. The switch helpers do not use
# this file at all; they evaluate nix/entry.nix, which needs no flake.
#
# The lock is untracked, so a fresh clone must run `tack update` once before
# either form can resolve.
{
  description = "DuskyElf's dotfiles";

  # Declarations and wiring. Everything that computes lives in lib/, the
  # machine-wide config in base/, apps in apps/, the machines in hosts/.
  outputs =
    { self, ... }@args:
    let
      inputs =
        if builtins.pathExists ./.tack/pins.lock.json then
          (import ./.tack) { overrides = args.tackOverrides or { }; }
        else
          throw ''
            .tack/pins.lock.json is not in this flake's source.
            The lock is deliberately untracked here, so a git flake eval cannot see
            it and `tack update` alone will not fix this form. Evaluate with a path:
            reference instead, which is what the switch helpers do:

                nixos-rebuild switch --flake "path:$PWD#asus"
                nix eval "path:$PWD#kernelVersions"

            A fresh clone also needs `tack update` once before the path: form can
            resolve. nix/entry.nix is the flake-free entry point and needs neither.
          '';

      dotfiles = import ./lib { inherit inputs; };
      hosts = dotfiles.hosts;
    in
    {
      # The kernel each host runs, keyed by host name. One question to a
      # candidate pin returns every machine's answer, so CI never re-derives a
      # selection that lives in the host files:
      #   nix eval --json "path:$PWD#kernelVersions"
      # after moving nixpkgs-kernel-update in .tack/pins.toml and running
      # `tack update nixpkgs-kernel-update`. The laptop's value is
      # hosts/asus/stable-kernel.nix; the homelab names its LTS series in
      # hosts/homelab/kernel.nix. Both read the same pin, so one rev moves both
      # kernels, and either can move alone.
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
