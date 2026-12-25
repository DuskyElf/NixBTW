#!/usr/bin/env bash
# Fixture version pairs for kernel-hold.sh: forward moves, unchanged holds
# nothing, any host backwards holds the pin, a missing answer fails.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
fail=0

case_run() { # <name> <pinned> <candidate> <want-rc> <want-stdout>
  printf '%s\n' "$2" >"$scratch/pinned.json"
  printf '%s\n' "$3" >"$scratch/candidate.json"
  out=$("$here/kernel-hold.sh" "$scratch/pinned.json" "$scratch/candidate.json" 2>/dev/null) && rc=0 || rc=$?
  if [ "$rc" = "$4" ] && [ "$out" = "$5" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1: rc=$rc out='$out', wanted rc=$4 out='$5'"
    fail=1
  fi
}

case_run both-forward '{"asus":"7.3.5","second":"6.18.64"}' '{"asus":"7.3.6","second":"6.18.65"}' 0 \
  'asus 7.3.5 7.3.6
second 6.18.64 6.18.65'

case_run unchanged '{"asus":"7.3.6"}' '{"asus":"7.3.6"}' 0 ''

case_run one-moves '{"asus":"7.3.6","second":"6.18.64"}' '{"asus":"7.3.6","second":"6.18.65"}' 0 \
  'second 6.18.64 6.18.65'

case_run backwards-holds '{"asus":"7.3.7","second":"6.18.64"}' '{"asus":"7.3.6","second":"6.18.65"}' 3 \
  'second 6.18.64 6.18.65'

case_run missing-candidate '{"asus":"7.3.5","second":"6.18.64"}' '{"asus":"7.3.6"}' 1 ''
case_run missing-pinned '{"asus":"7.3.5","second":null}' '{"asus":"7.3.6","second":"6.18.65"}' 1 ''
case_run no-hosts '{}' '{}' 1 ''

exit "$fail"
