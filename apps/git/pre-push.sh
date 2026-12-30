#!/usr/bin/env bash
# Pre-push gate for this checkout. Home Manager points core.hooksPath at a
# wrapper around this script, so hooks stay inert in every other repository.
# A clean push of HEAD caches its passed check by commit id; public pushes
# repeat the same commit for the secondary remote and skip the rerun.
set -euo pipefail

dots=$(cd -- "$(dirname -- "$(readlink -f -- "$0")")/../.." && pwd)
top=$(git rev-parse --show-toplevel 2> /dev/null) || exit 0
[ "$top" = "$dots" ] || exit 0

head_oid=$(git rev-parse HEAD 2> /dev/null) || exit 0
clean=1
[ -z "$(git status --porcelain)" ] || clean=0

oids=()
while read -r _ oid _ _; do
  [ "$oid" = "0000000000000000000000000000000000000000" ] && continue
  oids+=("$oid")
done
[ "${#oids[@]}" -gt 0 ] || exit 0

all_head=1
for oid in "${oids[@]}"; do
  [ "$oid" = "$head_oid" ] || all_head=0
done

cache=$(git rev-parse --absolute-git-dir)/check-passed
if [ "$clean" = 1 ] && [ "$all_head" = 1 ] &&
  [ -f "$cache" ] && [ "$(cat "$cache")" = "$head_oid" ]; then
  echo "pre-push: check already passed for ${head_oid:0:7}" >&2
  exit 0
fi

echo "pre-push: running check.sh for ${head_oid:0:7}" >&2
nix-shell --run ./check.sh < /dev/null

if [ "$clean" = 1 ] && [ "$all_head" = 1 ]; then
  printf '%s\n' "$head_oid" > "$cache"
fi
