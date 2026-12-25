#!/usr/bin/env bash
# Which of the declared packages' paths are worth publishing?
#
#   collect-heavy.sh <declared-drvs-file> <root-drvs-file>
#
# Prints one store path per line: paths in the declared packages' closure
# that were built here (a local build log exists for their derivation),
# that no public cache or the signed cache already serves, and that are
# not downloads (fixed-output derivations), buildEnv wrappers or
# generated config (buildenv builders), or packages named *-wrapper.
# Declaration decides eligibility; a local build log is the proof a path
# was built on CI. There is no build-log content scan.
#
# Every declared derivation must appear in some root's closure; one that
# resolves to nothing in either closure is stale and fails the run
# before anything is published.
set -euo pipefail

declared_file=${1:?usage: collect-heavy.sh <declared-drvs-file> <root-drvs-file>}
roots_file=${2:?usage: collect-heavy.sh <declared-drvs-file> <root-drvs-file>}
[ -f "$declared_file" ] || {
  echo "no declared file at $declared_file" >&2
  exit 1
}
[ -f "$roots_file" ] || {
  echo "no roots file at $roots_file" >&2
  exit 1
}

mapfile -t declared < <(grep . "$declared_file")
mapfile -t roots < <(grep . "$roots_file")
[ "${#declared[@]}" -gt 0 ] || {
  echo "no declared packages named" >&2
  exit 1
}
[ "${#roots[@]}" -gt 0 ] || {
  echo "no roots named" >&2
  exit 1
}

# Every derivation in both closures, once, for the stale check.
nix-store -q --requisites "${roots[@]}" | sort -u > "$roots_file.requisites"
for drv in "${declared[@]}"; do
  grep -qxF "$drv" "$roots_file.requisites" || {
    echo "declared package $drv is in no closure; the declaration is stale" >&2
    exit 1
  }
done

# Every output path of every declared package, then each one's closure.
declared_outputs=$(nix-store -q --outputs "${declared[@]}")
# An output that was not built (a secondary output the build did not
# produce) must not kill the collect for the outputs that were.
valid_outputs=()
for p in $declared_outputs; do
  if nix-store --verify-path "$p" 2> /dev/null; then
    valid_outputs+=("$p")
  else
    echo "declared output $p is not valid here; skipping it" >&2
  fi
done
[ "${#valid_outputs[@]}" -gt 0 ] || {
  echo "no declared outputs were built" >&2
  exit 1
}
nix-store -q --requisites "${valid_outputs[@]}" | sort -u > "$declared_file.requisites"

substitutable() {
  nix path-info --store https://cache.nixos.org "$1" > /dev/null 2>&1 && return 0
  [ -n "${CACHE_URL:-}" ] && nix path-info --store "$CACHE_URL" "$1" > /dev/null 2>&1
}

# Downloads, wrappers and generated config, by derivation kind rather
# than by what a build log says: fixed-output derivations (outputHash on
# the derivation or any output) are downloads and text files, buildenv
# builders assemble wrappers and generated trees, and a *-wrapper name
# is a wrapper even when its builder is an ordinary shell.
excluded_kind() {
  local drv=$1 fixed builder name
  # One field per line: empty fields (a hash that is absent) must survive,
  # which tab-splitting would collapse away.
  local info_lines
  mapfile -t info_lines < <(nix derivation show "$drv" | jq -r --arg d "$(basename "$drv")" '
    (.derivations // .)[$d]
    | [ (.env.outputHash // ""),
        ([.outputs[]? | .hash // ""] | join("")),
        (.builder // ""),
        (.env.name // .name // "") ] | .[]')
  # A derivation this store cannot show (its deriver was substituted or
  # collected) cannot prove itself built here; treat it as excluded.
  [ "${#info_lines[@]}" -eq 4 ] || return 0
  fixed="${info_lines[0]}${info_lines[1]}"
  builder=${info_lines[2]}
  name=${info_lines[3]}
  [ -z "$fixed" ] || return 0
  case $builder in
    *buildenv*) return 0 ;;
  esac
  case $name in
    *-wrapper) return 0 ;;
  esac
  return 1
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
  excluded_kind "$drv" && continue
  substitutable "$path" && continue
  printf '%s\n' "$path"
done < "$declared_file.requisites"
