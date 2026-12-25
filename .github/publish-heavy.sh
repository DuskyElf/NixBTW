#!/usr/bin/env bash
# Publish heavy compilations to the signed cache, as one daily release.
#
#   publish-heavy.sh <tag> <paths-file>
#
# Signs each path, copies it to a file cache, rewrites its narinfo at the
# release asset base, and uploads nars, narinfos and finally the PACKAGED
# manifest (uploaded last, so its presence means the release is complete and
# a rerun can reuse it). Then prunes daily releases to the newest
# KEEP_DAILY (default 2), never the release just published.
#
# Env: RELEASE_REPO, CACHE_URL, CACHE_KEY_NAME, NIX_SECRET_KEY, GH_TOKEN,
# KEEP_DAILY. This generalizes the old compile-kernel upload step: kernel and
# nvidia paths arrive here as heavy compilations like any other.
set -euo pipefail

tag=${1:?usage: publish-heavy.sh <tag> <paths-file>}
paths_file=${2:?usage: publish-heavy.sh <tag> <paths-file>}
: "${RELEASE_REPO:?RELEASE_REPO is needed}"
: "${CACHE_URL:?CACHE_URL is needed}"
: "${CACHE_KEY_NAME:?CACHE_KEY_NAME is needed}"
KEEP_DAILY=${KEEP_DAILY:-2}

mapfile -t PATHS < <(grep . "$paths_file" 2>/dev/null || true)

hash_of() { local h=${1##*/}; printf '%s' "${h%%-*}"; }

prune() {
  gh release list --repo "$RELEASE_REPO" --limit 100 --json tagName \
    -q '.[] | select(.tagName | test("^daily-")) | .tagName' \
    | sort -Vr | tail -n "+$((KEEP_DAILY + 1))" > ./prune-list
  while read -r old; do
    [ -n "$old" ] || continue
    [ "$old" = "$tag" ] && continue
    echo "pruning $old"
    gh release delete "$old" --repo "$RELEASE_REPO" --yes --cleanup-tag
  done < ./prune-list
}

if [ "${#PATHS[@]}" -eq 0 ]; then
  echo "no heavy paths to publish"
  prune
  exit 0
fi

# A rerun whose PACKAGED manifest already covers every planned path uploads
# nothing. A push failure after publishing leaves this release orphaned, and
# the next run reuses it exactly here.
if gh release download "$tag" --repo "$RELEASE_REPO" \
     --pattern PACKAGED --output ./PACKAGED.published --clobber 2>/dev/null; then
  missing=$(comm -23 <(sort "$paths_file") <(sort ./PACKAGED.published)) || {
    echo "could not compare against the published manifest" >&2; exit 1; }
  if [ -z "$missing" ]; then
    echo "release $tag already carries every planned path"
    prune
    exit 0
  fi
  echo "not in the published manifest yet:"
  printf '  %s\n' "$missing"
fi

: "${NIX_SECRET_KEY:?NIX_SECRET_KEY is needed to sign paths}"
printf '%s' "$NIX_SECRET_KEY" > ./nix-secret-key
chmod 600 ./nix-secret-key
mkdir -p ./public-cache
# Sign before copying: a file cache only exports signatures already recorded.
nix store sign --key-file ./nix-secret-key "${PATHS[@]}"
rm -f ./nix-secret-key
nix copy --to "file://$PWD/public-cache" "${PATHS[@]}"

for p in "${PATHS[@]}"; do
  [ -e "$p" ] || { echo "planned path $p is missing" >&2; exit 1; }
done

for p in "${PATHS[@]}"; do
  if ! grep -q "^Sig: $CACHE_KEY_NAME:" "./public-cache/$(hash_of "$p").narinfo"; then
    echo "narinfo for $p is not signed by $CACHE_KEY_NAME" >&2
    exit 1
  fi
done

ASSET_BASE="https://github.com/$RELEASE_REPO/releases/download/$tag"
mkdir -p ./narinfos
nars=()
for p in "${PATHS[@]}"; do
  h=$(hash_of "$p")
  nar=$(sed -n 's|^URL: nar/||p' "./public-cache/$h.narinfo")
  [ -f "./public-cache/nar/$nar" ] \
    || { echo "narinfo $h points at nar/$nar, which the copy did not write" >&2; exit 1; }
  nars+=("./public-cache/nar/$nar")
  sed "s|^URL: nar/|URL: $ASSET_BASE/|" "./public-cache/$h.narinfo" > "./narinfos/$h.narinfo"
  grep -q "^URL: $ASSET_BASE/$nar\$" "./narinfos/$h.narinfo" \
    || { echo "narinfo $h still points at a relative URL" >&2; exit 1; }
done

gh release view "$tag" --repo "$RELEASE_REPO" >/dev/null 2>&1 \
  || gh release create "$tag" --repo "$RELEASE_REPO" \
       --title "Daily cache $tag" \
       --notes "Nar assets for the signed cache at $CACHE_URL, mirrored as narinfos on gh-pages. Read by .github/workflows/daily.yml. Deleting this while a generation still runs these paths turns its rollback into a local build."
gh release upload "$tag" "${nars[@]}" --repo "$RELEASE_REPO" --clobber
gh release upload "$tag" ./narinfos/*.narinfo --repo "$RELEASE_REPO" --clobber
printf '%s\n' "${PATHS[@]}" > ./PACKAGED
# PACKAGED last: a half-finished upload never looks complete to the next run.
gh release upload "$tag" ./PACKAGED --repo "$RELEASE_REPO" --clobber
echo "uploaded ${#nars[@]} nars to $tag"

prune
