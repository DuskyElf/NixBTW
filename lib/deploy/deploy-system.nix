# Public recipe for the private deploy wrapper. lib/deploy/bootstrap.sh
# substitutes @ROOT@ with the checkout path. The generated deploy-system/ stays
# gitignored. It is its own git repo, pushed to the private NixBTW-deploy
# remote. Each machine's daily run commits the pin lock it moved in its own
# checkout; pushing that repo is the user's.
#
# This is a facade, not a pinning layer. Every dependency is a pin in
# .tack/pins.toml, and .tack/pins.lock.json in the checkout is the lock; there
# is nothing left here to declare or follow.
#
# It exists because a switch must evaluate the checkout's untracked pin lock,
# and a git flake input sees tracked files only. A `path:` input would see it
# but copies the whole tree, .git included. So every switch evaluates this file
# with --override-input my-dotfiles path:<checkout>, as nixos-switch.sh and
# hm-switch.sh do. The input below is only the name that override replaces: a
# switch that forgets the override fails with flake.nix's message, because a git
# input cannot see the untracked lock and there is no other way in.
#
# The wrapper carries no flake.lock: the only input is overridden on every real
# switch, so a lock here would pin nothing. The private lock is
# deploy-system/pins.lock.json, a copy of the checkout's, kept for restoring a
# known-good pin set on a fresh machine.
{
  description = "Local deploy wrapper for @ROOT@";

  inputs.my-dotfiles.url = "git+file://@ROOT@?shallow=1";

  outputs =
    { my-dotfiles, ... }:
    {
      nixosConfigurations = my-dotfiles.nixosConfigurations;
      homeConfigurations = my-dotfiles.homeConfigurations;
    };
}
