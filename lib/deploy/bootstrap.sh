#!/usr/bin/env bash
# Creates deploy-system/ for a public-only checkout, and keeps the two copies
# of the pin lock in agreement.
#
# The real wrapper is private; lib/deploy/deploy-system.nix is its public
# recipe. A clone has neither deploy-system/ nor .tack/pins.lock.json, both
# gitignored: on the laptop the directory is restored from the private repo and
# this script then installs its pins.lock.json, which is the lock that makes the
# checkout evaluate. A public-only checkout gets a wrapper from this script and
# has to run `tack update` once, because the exact revisions are not published.
#
# Take the tree with its submodules. The pins read apps/nvim/neovimBTW and
# apps/wallpaper/wallpaper-guardian as path inputs, so clone
# https://github.com/DuskyElf/NixBTW with --recurse-submodules. A checkout that
# predates their move under apps/ needs `git submodule sync --recursive` and
# then `git submodule update --init` after pulling, or those pins are empty
# directories.
#
# Usage: lib/deploy/bootstrap.sh
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
deploy="$root/deploy-system"
lock="$root/.tack/pins.lock.json"

# The private wrapper carries the only versioned copy of the pin lock. Restoring
# it before anything evaluates is what makes a fresh machine build the closure
# it did yesterday instead of today's channel tips, and filing a lock the
# checkout already has is what keeps the wrapper current on a machine that just
# ran `tack update`.
#
# A wrapper lock that is already tracked is never overwritten from the checkout:
# on a restored machine the wrapper is the authority, and the daily run is what
# moves it afterwards.
sync_lock() {
  if [ -s "$deploy/pins.lock.json" ] && [ ! -s "$lock" ]; then
    cp -- "$deploy/pins.lock.json" "$lock"
    echo "bootstrap-deploy: restored $lock from the private wrapper"
  elif [ -s "$lock" ] &&
    ! git -C "$deploy" cat-file -e HEAD:pins.lock.json 2>/dev/null; then
    cp -- "$lock" "$deploy/pins.lock.json"
    git -C "$deploy" add pins.lock.json
    git -C "$deploy" -c user.name="deploy-bootstrap" -c user.email="deploy-bootstrap@localhost" \
      commit -q -m "deploy pin lock" || true
    echo "bootstrap-deploy: filed the pin lock with the wrapper"
  fi
}

if git -C "$deploy" rev-parse --git-dir >/dev/null 2>&1; then
  sync_lock
fi

if [ -e "$deploy/flake.nix" ]; then
  echo "bootstrap-deploy: $deploy/flake.nix already exists, leaving it alone" >&2
  echo "bootstrap-deploy: pins move with 'tack update' in $root; the wrapper has nothing to lock" >&2
  exit 0
fi

mkdir -p "$deploy"
sed "s|@ROOT@|$root|g" "$root/lib/deploy/deploy-system.nix" > "$deploy/flake.nix"

# Nix ignores a flake file inside a git repo unless it is tracked. A nested
# repo, like the private wrapper, keeps deploy-system/ out of the parent index.
if [ ! -e "$deploy/.git" ]; then
  git -C "$deploy" init -q
fi
git -C "$deploy" add flake.nix
git -C "$deploy" -c user.name="deploy-bootstrap" -c user.email="deploy-bootstrap@localhost" \
  commit -q -m "deploy wrapper" || true

if [ -s "$lock" ]; then
  sync_lock
else
  echo "bootstrap-deploy: no pin lock yet; run 'tack update' in $root" >&2
  echo "bootstrap-deploy: then this script again to file the lock with the wrapper" >&2
fi

echo
echo "rebuild with:"
echo "  $root/apps/home-switch/hm-switch.sh"
echo "  sudo nixos-rebuild switch --no-write-lock-file --flake $deploy#<host> --override-input my-dotfiles path:$root --cores <cores>"
echo "    (<host> is the hosts/ directory name and <cores> is that host's"
echo "     dailyUpdate.cores: 16 on the laptop, 2 on the homelab. The raw form is"
echo "     for the first switch; after it, sudo /usr/local/sbin/nixos-switch.sh is"
echo "     what the daily run calls.)"
