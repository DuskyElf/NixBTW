# Development shell, deliberately not a flake: `nix-shell` evaluates this file
# in place, so entering it copies nothing to the store and works on un-added
# files. `./check.sh` inside this shell is the local pre-push check.
let
  pins = import ./.tack { };
  system = builtins.currentSystem;
  stable = pins.nixpkgs-stable.legacyPackages.${system};
  frozen = pins.nixpkgs-unstable-frozen.legacyPackages.${system};
in
stable.mkShellNoCC {
  name = "dotfiles";

  packages = [
    # tack comes from the channel that packages it, which is also the pin that
    # writes the lock this shell reads.
    frozen.tack
    # treefmt.toml is the single definition of what is formatted.
    stable.treefmt
    stable.nixfmt
    stable.shfmt
    stable.shellcheck
    stable.nixd
    # The test scripts beside each app and the switch helpers are bash.
    stable.bash
    stable.coreutils
    stable.git
    stable.jq
    stable.python3
  ];
}
