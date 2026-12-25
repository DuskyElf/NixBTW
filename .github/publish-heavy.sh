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

# Releases hold only the paths that run published, so deleting a release can
# delete the only surviving copy of a path both kept locks still need. Before
# anything is pruned, every path in a doomed release that the survivor does
# not already carry is copied into the survivor release (nar asset first,
# rewritten narinfo, then the survivor manifest gains the path, uploaded
# last). Carrying is what makes "keep the newest two" actually keep the
# current and previous locks substitutable.
prune() {
  gh release list --repo "$RELEASE_REPO" --limit 100 --json tagName \
    -q '.[] | select(.tagName | test("^daily-")) | .tagName' \
    | sort -Vr > ./daily-releases
  tail -n "+$((KEEP_DAILY + 1))" ./daily-releases | grep -vxF "$tag" > ./prune-list || true
  [ -s ./prune-list ] || return 0

  # The survivor is this run's release when it has a manifest; a run that
  # published nothing today carries into the newest kept release instead.
  survivor_tag=$tag
  if [ ! -f ./PACKAGED ] && [ ! -f ./PACKAGED.published ]; then
    survivor_tag=$(grep -vxF -f ./prune-list ./daily-releases | head -n1)
  fi
  [ -n "$survivor_tag" ] || { echo "no release survives to carry paths into" >&2; exit 1; }
  survivor_manifest=./survivor-PACKAGED
  if [ -f ./PACKAGED ]; then
    cp ./PACKAGED "$survivor_manifest"
  elif [ -f ./PACKAGED.published ] && [ "$survivor_tag" = "$tag" ]; then
    cp ./PACKAGED.published "$survivor_manifest"
  else
    gh release download "$survivor_tag" --repo "$RELEASE_REPO" \
      --pattern PACKAGED --output "$survivor_manifest" --clobber 2>/dev/null || : >"$survivor_manifest"
  fi

  gained=0
  while read -r old; do
    [ -n "$old" ] || continue
    dir="./carry-$old"
    rm -rf "$dir" && mkdir -p "$dir"
    gh release download "$old" --repo "$RELEASE_REPO" \
      --pattern PACKAGED --pattern '*.narinfo' --pattern '*.nar.xz' \
      --dir "$dir" --clobber || { echo "could not download $old to carry its paths" >&2; exit 1; }
    ASSET_BASE_SURVIVOR="https://github.com/$RELEASE_REPO/releases/download/$survivor_tag"
    while read -r carried; do
      [ -n "$carried" ] || continue
      grep -qxF "$carried" "$survivor_manifest" && continue
      h=$(hash_of "$carried")
      narinfo="$dir/$h.narinfo"
      [ -f "$narinfo" ] || { echo "$old carries no narinfo for $carried; refusing to prune its only copy" >&2; exit 1; }
      nar=$(sed -n 's|^URL: .*\/||p' "$narinfo")
      [ -f "$dir/$nar" ] || { echo "$old carries no asset $nar for $carried; refusing to prune its only copy" >&2; exit 1; }
      mkdir -p ./carried-narinfos
      sed "s|^URL: .*|URL: $ASSET_BASE_SURVIVOR/$nar|" "$narinfo" > "./carried-narinfos/$h.narinfo"
      gh release upload "$survivor_tag" "$dir/$nar" --repo "$RELEASE_REPO" --clobber
      gh release upload "$survivor_tag" "./carried-narinfos/$h.narinfo" --repo "$RELEASE_REPO" --clobber
      printf '%s\n' "$carried" >> "$survivor_manifest"
      gained=1
      echo "carried $carried from $old into $survivor_tag"
    done < "$dir/PACKAGED"
  done < ./prune-list

  if [ "$gained" = 1 ]; then
    sort -u "$survivor_manifest" -o "$survivor_manifest"
    cp "$survivor_manifest" ./PACKAGED
    # The survivor manifest goes up last, after every asset it now names.
    gh release upload "$survivor_tag" ./PACKAGED --repo "$RELEASE_REPO" --clobber
  fi

  while read -r old; do
    [ -n "$old" ] || continue
    echo "pruning $old"
    gh release delete "$old" --repo "$RELEASE_REPO" --yes --cleanup-tag
  done < ./prune-list
}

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
# Union with any manifest this tag already carries: a second run the same
# day adds paths, it does not replace the earlier ones.
{ [ -f ./PACKAGED.published ] && cat ./PACKAGED.published; printf '%s\n' "${PATHS[@]}"; } \
  | sort -u > ./PACKAGED
# PACKAGED last: a half-finished upload never looks complete to the next run.
gh release upload "$tag" ./PACKAGED --repo "$RELEASE_REPO" --clobber
echo "uploaded ${#nars[@]} nars to $tag"

prune
