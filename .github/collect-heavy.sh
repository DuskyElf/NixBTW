#!/usr/bin/env bash
# Which of these roots' paths are heavy compilations worth publishing?
#
#   collect-heavy.sh <roots-file>
#
# Prints one store path per line: paths in the roots' closure that were built
# here (a build log exists) rather than substituted, that no public cache or
# the signed cache already serves, and whose build log the classifier calls
# a real compilation. Downloads, wraps and generated config stay unpublished
# and may build locally.
#
# A substituted path has no local build log, so "no log" reads as not built
# here. The substitutability check runs only for paths the classifier already
# called heavy, so the common case costs no network lookups.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
roots_file=${1:?usage: collect-heavy.sh <roots-file>}
[ -f "$roots_file" ] || {
  echo "no roots file at $roots_file" >&2
  exit 1
}

mapfile -t roots < <(grep . "$roots_file")
[ "${#roots[@]}" -gt 0 ] || {
  echo "no roots named" >&2
  exit 1
}

# Every path in both closures, once.
nix-store -q --requisites "${roots[@]}" | sort -u > "$roots_file.requisites"

substitutable() {
  nix path-info --store https://cache.nixos.org "$1" > /dev/null 2>&1 && return 0
  [ -n "${CACHE_URL:-}" ] && nix path-info --store "$CACHE_URL" "$1" > /dev/null 2>&1
}

tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
while read -r path; do
  [ -n "$path" ] || continue
  drv=$(nix-store -q --deriver "$path" 2> /dev/null) || continue
  [ -n "$drv" ] && [ "$drv" != "unknown-deriver" ] || continue
  # No local log means this path was substituted, not built here.
  nix log "$drv" > "$tmp" 2> /dev/null || continue
  [ -s "$tmp" ] || continue
  "$here/classify-heavy.sh" "$tmp" || continue
  substitutable "$path" && continue
  printf '%s\n' "$path"
done < "$roots_file.requisites"
