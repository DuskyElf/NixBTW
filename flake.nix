# The source tree for the laptop and the homelab, not the deploy unit.
#
# Dependencies are tack pins: .tack/pins.toml states intent and is public,
# .tack/pins.lock.json names the exact commits and is not. `import ./.tack`
# returns them as flake-shaped inputs, and that is all this file does with
# dependencies, so everything that reads the tree as a flake still works.
#
# One catch comes from that privacy: a git flake eval sees tracked files only,
# so it cannot see the ignored lock and cannot evaluate this tree. Every
# consumer therefore evaluates it through a path: reference, which is why the
# switch helpers pass --override-input my-dotfiles path:<checkout>.
#
# The lock is untracked, so a fresh clone must run `tack update` once. That is
# also why a git-flake eval of this repo cannot see it and a `path:` eval can;
# see lib/deploy/.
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
            reference instead:

                nix eval "path:$PWD#..."  (or the deploy wrapper's override)

            A fresh clone also needs `tack update` once, or the lock restored from
            the private deploy repo, before the path: form can resolve.
          '';

      lib = inputs.nixpkgs.lib;
      dotfiles = import ./lib { inherit inputs; };

      # Every directory under hosts/ is one machine, so a new host is a
      # hosts/<name>/ directory and nothing else. readDir skips the files there
      # (READMEs, patches) and attrNames sorts, so the output set is stable.
      # `hosts/<name>/default.nix` is what mkHost imports.
      hostNames = builtins.attrNames (
        lib.filterAttrs (name: type: type == "directory" && !(lib.hasPrefix "." name)) (
          builtins.readDir ./hosts
        )
      );

      hosts = map (
        name:
        dotfiles.mkHost {
          host = import (./hosts + "/${name}");
        }
      ) hostNames;
    in
    {
      # The kernel each host runs, keyed by host name. One question to a
      # candidate pin returns every machine's answer, so CI never re-derives a
      # selection that lives in the host files:
      #   nix eval --json "path:$PWD#kernelVersions"
      # after moving nixpkgs-fast-release in .tack/pins.toml and running
      # `tack update nixpkgs-fast-release`. The laptop's value is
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
