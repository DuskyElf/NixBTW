#!/usr/bin/env bash
# Move the daily pins for one daily run, kernel forward-only.
#
#   daily-relock.sh <pin>...
#
# Re-locks exactly the named pins (the workflow names the host's daily pins
# plus the kernel pin, explicitly, so frozen pins cannot float). Then it
# compares candidate and current kernelVersions for every host: forward or
# unchanged stands, any host backwards holds the kernel pin at its locked
# rev in the candidate lock while the other pins still move, and a missing
# answer fails the run before anything builds.
#
# Env: GITHUB_TOKEN is passed through to tack by the caller.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
[ "$#" -gt 0 ] || {
  echo "usage: daily-relock.sh <pin>..." >&2
  exit 2
}
pins=("$@")

tmp=$(mktemp)
trap 'rm -f "$tmp" "$tmp.pinned" "$tmp.candidate"' EXIT

# The pinned side is the tracked lock as committed.
nix eval --json "path:$PWD#kernelVersions" > "$tmp.pinned"

tack update "${pins[@]}"

nix eval --json "path:$PWD#kernelVersions" > "$tmp.candidate"

set +e
"$here/kernel-hold.sh" "$tmp.pinned" "$tmp.candidate" > "$tmp"
rc=$?
set -e
cat "$tmp"
case $rc in
  0) ;;
  3)
    echo "holding nixpkgs-kernel-update at its locked rev"
    python3 - << 'PY'
import json, subprocess, sys

lock_path = ".tack/pins.lock.json"
orig = json.loads(subprocess.check_output(
    ["git", "show", "HEAD:.tack/pins.lock.json"], text=True))
pin = "nixpkgs-kernel-update"
if pin not in orig:
    sys.exit(f"{pin} has no locked rev to hold at")
lock = json.load(open(lock_path))
lock[pin] = orig[pin]
json.dump(lock, open(lock_path, "w"), indent=2, sort_keys=True)
open(lock_path, "a").write("\n")
PY
    ;;
  *) exit "$rc" ;;
esac
