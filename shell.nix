# Development shell, deliberately not a flake.
#
# `nix-shell` evaluates this file in place, so entering the shell copies nothing
# of this tree to the store, works before a new file is `git add`ed, and needs
# no lock of its own beyond .tack/pins.lock.json. A flake dev shell would copy
# the whole checkout, submodules included, on every entry.
#
# `nix develop -f shell.nix` works too for anyone who wants the newer UI.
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
    stable.nixfmt-tree
    stable.nixd
    # The test scripts beside each app and the switch helpers are bash.
    stable.bash
    stable.coreutils
    stable.git
    stable.jq
    stable.python3
  ];
}
