#!/usr/bin/env bash
# Push-time check: formatting, shell lint, the kept fake-based tests, and
# evaluation of both halves for every host. One command locally and in CI:
#
#   nix-shell --run ./check.sh
#
# Sized to minutes (evaluation only, no closure builds). The daily run
# stays the declared-build-and-publish gate.
set -euo pipefail

cd "$(dirname "$0")"

if [ ! -f apps/wallpaper/wallpaper-guardian/flake.nix ] ||
  [ ! -f apps/nvim/neovimBTW/flake.nix ]; then
  git submodule update --init --recursive
fi

echo "== formatting (treefmt.toml)"
treefmt --ci

echo "== shell lint"
find . -name '*.sh' \
  -not -path './.git/*' \
  -not -path './apps/opencode/skills/*' \
  -not -path './apps/nvim/neovimBTW/*' \
  -not -path './apps/wallpaper/wallpaper-guardian/*' \
  -not -path './.tmp/*' |
  sort |
  xargs shellcheck -S warning

echo "== tests"
for test in \
  .github/test-banner-compare.sh \
  .github/test-declared-packages.sh \
  .github/test-collect-publish.sh \
  .github/test-daily-workflow.sh \
  .github/test-kernel-hold.sh \
  apps/daily-update/test-daily-update.sh \
  apps/home-switch/test-hm-switch.sh \
  apps/power/test-power.sh \
  apps/quickshell/test-focus-notify.sh \
  apps/t3code/test-chrome-shim.sh; do
  echo "-- $test"
  bash "$test"
done

echo "== evaluation (both halves, every host)"
for host in $(nix eval --json "path:$PWD#dailyPins" | jq -r 'keys[]'); do
  home_key=$(nix eval --json --apply 'builtins.attrNames' "path:$PWD#homeConfigurations" |
    jq -r --arg suffix "@$host" '.[] | select(endswith($suffix))' | head -n 1)
  [ -n "$home_key" ] || {
    echo "no home configuration for $host" >&2
    exit 1
  }
  nix eval --raw "path:$PWD#nixosConfigurations.$host.config.system.build.toplevel.drvPath" > /dev/null
  nix eval --raw "path:$PWD#homeConfigurations.$home_key.config.home.activationPackage.drvPath" > /dev/null
  echo "evaluated $host (system + $home_key)"
done

echo "check passed"
