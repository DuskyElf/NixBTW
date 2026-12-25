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

[ -f "$paths_file" ] || {
  echo "no paths file at $paths_file" >&2
  exit 1
}
mapfile -t PATHS < <(grep . "$paths_file" || true)

hash_of() {
  local h=${1##*/}
  printf '%s' "${h%%-*}"
}

# The manifest for a release, fetched as one question. A complete release
# answers with PACKAGED. A release that died mid-upload has narinfos but no
# PACKAGED: seed the manifest from their StorePath lines so a rerun unions
# instead of replacing and orphaning the earlier assets. A release that does
# not exist answers empty. Anything else is a transport failure and exits:
# treating it as empty would let a later write drop paths the release carries.
MANIFEST_COMPLETE=0
manifest_for_release() { # <tag> <out>
  local tag=$1 out=$2 tmpdir assets err
  MANIFEST_COMPLETE=0
  err=$(mktemp)
  if ! assets=$(gh release view "$tag" --repo "$RELEASE_REPO" \
    --json assets -q '.assets[].name' 2> "$err"); then
    if grep -qi 'not found' "$err"; then
      rm -f "$err"
      : > "$out"
      return 0
    fi
    echo "could not read release $tag: $(cat "$err")" >&2
    rm -f "$err"
    exit 1
  fi
  rm -f "$err"
  if printf '%s\n' "$assets" | grep -qx PACKAGED; then
    gh release download "$tag" --repo "$RELEASE_REPO" \
      --pattern PACKAGED --output "$out" --clobber || {
      echo "could not download PACKAGED from $tag" >&2
      exit 1
    }
    MANIFEST_COMPLETE=1
    return 0
  fi
  if ! printf '%s\n' "$assets" | grep -q '\.narinfo$'; then
    # The release was created but nothing was uploaded yet.
    : > "$out"
    return 0
  fi
  tmpdir=$(mktemp -d)
  gh release download "$tag" --repo "$RELEASE_REPO" \
    --pattern '*.narinfo' --dir "$tmpdir" --clobber || {
    echo "could not download the narinfos of incomplete release $tag" >&2
    rm -rf "$tmpdir"
    exit 1
  }
  sed -n 's|^StorePath: ||p' "$tmpdir"/*.narinfo > "$out" 2> /dev/null || : > "$out"
  sort -u "$out" -o "$out"
  rm -rf "$tmpdir"
}

# Releases hold only the paths that run published, so deleting a release can
# delete the only surviving copy of a path both kept locks still need. Before
# anything is pruned, every path in a doomed release that the survivor does
# not already carry is copied into the survivor release (nar asset first,
# rewritten narinfo, then the survivor manifest gains the path, uploaded
# last). Carrying is what makes "keep the newest two" actually keep the
# current and previous locks substitutable.
prune() {
  gh release list --repo "$RELEASE_REPO" --limit 100 --json tagName \
    -q '.[] | select(.tagName | test("^(daily-|kernel-)")) | .tagName' |
    sort -Vr > ./all-releases
  # Daily releases keep their newest KEEP_DAILY. Legacy kernel- releases
  # retire outright once a daily survivor exists to carry their paths into:
  # the kernel tag scheme is gone, and top-two-per-prefix would keep the
  # last two legacy releases served forever.
  : > ./prune-list
  grep '^daily-' ./all-releases | tail -n "+$((KEEP_DAILY + 1))" >> ./prune-list || true
  if grep -q '^daily-' ./all-releases || [ -f ./PACKAGED ]; then
    grep '^kernel-' ./all-releases >> ./prune-list || true
  fi
  grep -vxF "$tag" ./prune-list > ./prune-list.tmp || true
  mv ./prune-list.tmp ./prune-list
  [ -s ./prune-list ] || return 0

  # The survivor is this run's release when it has a manifest; a run that
  # published nothing today carries into the newest kept release instead.
  survivor_tag=$tag
  if [ ! -f ./PACKAGED ] && [ ! -f ./PACKAGED.published ]; then
    survivor_tag=$(grep '^daily-' ./all-releases | grep -vxF -f ./prune-list | head -n1)
  fi
  [ -n "$survivor_tag" ] || {
    echo "no release survives to carry paths into" >&2
    exit 1
  }
  survivor_manifest=./survivor-PACKAGED
  if [ -f ./PACKAGED ]; then
    cp ./PACKAGED "$survivor_manifest"
  elif [ -f ./PACKAGED.published ] && [ "$survivor_tag" = "$tag" ]; then
    cp ./PACKAGED.published "$survivor_manifest"
  else
    manifest_for_release "$survivor_tag" "$survivor_manifest"
  fi

  gained=0
  while read -r old; do
    [ -n "$old" ] || continue
    dir="./carry-$old"
    rm -rf "$dir" && mkdir -p "$dir"
    gh release download "$old" --repo "$RELEASE_REPO" \
      --pattern PACKAGED --dir "$dir" --clobber 2> /dev/null || true
    gh release download "$old" --repo "$RELEASE_REPO" \
      --pattern '*.narinfo' --pattern '*.nar.xz' \
      --dir "$dir" --clobber || {
      echo "could not download $old to carry its paths" >&2
      exit 1
    }
    carried_manifest="$dir/PACKAGED"
    if [ ! -f "$carried_manifest" ]; then
      # An incomplete release: carry what its narinfos still name.
      sed -n 's|^StorePath: ||p' "$dir"/*.narinfo | sort -u > "$dir/derived-PACKAGED" || true
      carried_manifest="$dir/derived-PACKAGED"
    fi
    ASSET_BASE_SURVIVOR="https://github.com/$RELEASE_REPO/releases/download/$survivor_tag"
    while read -r carried; do
      [ -n "$carried" ] || continue
      grep -qxF "$carried" "$survivor_manifest" && continue
      h=$(hash_of "$carried")
      narinfo="$dir/$h.narinfo"
      [ -f "$narinfo" ] || {
        echo "$old carries no narinfo for $carried; refusing to prune its only copy" >&2
        exit 1
      }
      nar=$(sed -n 's|^URL: .*\/||p' "$narinfo")
      [ -f "$dir/$nar" ] || {
        echo "$old carries no asset $nar for $carried; refusing to prune its only copy" >&2
        exit 1
      }
      mkdir -p ./carried-narinfos
      sed "s|^URL: .*|URL: $ASSET_BASE_SURVIVOR/$nar|" "$narinfo" > "./carried-narinfos/$h.narinfo"
      gh release upload "$survivor_tag" "$dir/$nar" --repo "$RELEASE_REPO" --clobber
      gh release upload "$survivor_tag" "./carried-narinfos/$h.narinfo" --repo "$RELEASE_REPO" --clobber
      printf '%s\n' "$carried" >> "$survivor_manifest"
      gained=1
      echo "carried $carried from $old into $survivor_tag"
    done < "$carried_manifest"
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

if [ "${#PATHS[@]}" -eq 0 ]; then
  echo "no heavy paths to publish"
  prune
  exit 0
fi

# A rerun whose PACKAGED manifest already covers every planned path uploads
# nothing. A push failure after publishing leaves this release orphaned, and
# the next run reuses it exactly here.
manifest_for_release "$tag" ./PACKAGED.published
if [ "$MANIFEST_COMPLETE" = 1 ]; then
  missing=$(comm -23 <(sort "$paths_file") <(sort ./PACKAGED.published)) || {
    echo "could not compare against the published manifest" >&2
    exit 1
  }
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
  [ -e "$p" ] || {
    echo "planned path $p is missing" >&2
    exit 1
  }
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
  [ -f "./public-cache/nar/$nar" ] ||
    {
      echo "narinfo $h points at nar/$nar, which the copy did not write" >&2
      exit 1
    }
  nars+=("./public-cache/nar/$nar")
  sed "s|^URL: nar/|URL: $ASSET_BASE/|" "./public-cache/$h.narinfo" > "./narinfos/$h.narinfo"
  grep -q "^URL: $ASSET_BASE/$nar\$" "./narinfos/$h.narinfo" ||
    {
      echo "narinfo $h still points at a relative URL" >&2
      exit 1
    }
done

gh release view "$tag" --repo "$RELEASE_REPO" > /dev/null 2>&1 ||
  gh release create "$tag" --repo "$RELEASE_REPO" \
    --title "Daily cache $tag" \
    --notes "Nar assets for the signed cache at $CACHE_URL, mirrored as narinfos on gh-pages. Read by .github/workflows/daily.yml. Deleting this while a generation still runs these paths turns its rollback into a local build."
gh release upload "$tag" "${nars[@]}" --repo "$RELEASE_REPO" --clobber
gh release upload "$tag" ./narinfos/*.narinfo --repo "$RELEASE_REPO" --clobber
# Union with any manifest this tag already carries: a second run the same
# day adds paths, it does not replace the earlier ones.
{
  [ -f ./PACKAGED.published ] && cat ./PACKAGED.published
  printf '%s\n' "${PATHS[@]}"
} |
  sort -u > ./PACKAGED
# PACKAGED last: a half-finished upload never looks complete to the next run.
gh release upload "$tag" ./PACKAGED --repo "$RELEASE_REPO" --clobber
echo "uploaded ${#nars[@]} nars to $tag"

prune
