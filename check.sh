#!/usr/bin/env bash
# Local check: formatting, shell lint, the kept fake-based tests, and
# evaluation of both halves for every host. One command for the pre-push hook
# and PR CI:
#
#   nix-shell --run ./check.sh
#
# Independent jobs run in parallel; evaluation only, no closure builds. The
# daily run stays the declared-build-and-push gate.
set -euo pipefail

cd "$(dirname "$0")"

if [ ! -f apps/wallpaper/wallpaper-guardian/flake.nix ] ||
  [ ! -f apps/nvim/neovimBTW/flake.nix ]; then
  git submodule update --init --recursive
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

labels=()
pids=()
run() {
  local label=$1
  shift
  local log="$work/${#labels[@]}.log"
  labels+=("$label")
  ("$@") > "$log" 2>&1 &
  pids+=("$!")
}

shell_lint() {
  find . -name '*.sh' \
    -not -path './.git/*' \
    -not -path './apps/opencode/skills/*' \
    -not -path './apps/nvim/neovimBTW/*' \
    -not -path './apps/wallpaper/wallpaper-guardian/*' \
    -not -path './.tmp/*' |
    sort |
    xargs shellcheck -S warning
}

eval_drv() {
  nix eval --raw "$1" > /dev/null
}

run "== formatting (treefmt.toml)" treefmt --ci
run "== shell lint" shell_lint

for test in \
  .github/test-banner-compare.sh \
  .github/test-declared-packages.sh \
  .github/test-daily-workflow.sh \
  .github/test-kernel-hold.sh \
  .github/test-pre-push.sh \
  apps/daily-update/test-daily-update.sh \
  apps/home-switch/test-hm-switch.sh \
  apps/power/test-power.sh \
  apps/quickshell/test-focus-notify.sh \
  apps/t3code/test-chrome-shim.sh; do
  run "-- $test" bash "$test"
done

hosts=$(nix eval --json "path:$PWD#dailyPins" | jq -r 'keys[]')
home_keys=$(nix eval --json --apply 'builtins.attrNames' "path:$PWD#homeConfigurations")
for host in $hosts; do
  home_key=$(jq -r --arg suffix "@$host" '.[] | select(endswith($suffix))' <<< "$home_keys" | head -n 1)
  [ -n "$home_key" ] || {
    echo "no home configuration for $host" >&2
    exit 1
  }
  run "evaluated $host (system)" eval_drv "path:$PWD#nixosConfigurations.$host.config.system.build.toplevel.drvPath"
  run "evaluated $host (home $home_key)" eval_drv "path:$PWD#homeConfigurations.$home_key.config.home.activationPackage.drvPath"
done

status=0
for i in "${!pids[@]}"; do
  if ! wait "${pids[$i]}"; then
    status=1
  fi
done

for i in "${!labels[@]}"; do
  printf '%s\n' "${labels[$i]}"
  cat "$work/$i.log"
done

if [ "$status" -ne 0 ]; then
  echo "check failed" >&2
  exit 1
fi
echo "check passed"
