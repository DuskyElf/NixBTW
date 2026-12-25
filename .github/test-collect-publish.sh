#!/usr/bin/env bash
# Rehearse collect-heavy.sh and publish-heavy.sh end to end against stubbed
# nix, nix-store and gh.
#
# Fixtures: a declared path built here and served nowhere (published), a
# declared-closure path upstream or the signed cache already serves, a
# fixed-output download, a buildenv wrapper, and a substituted path (no
# local log), none of which publish. The publisher must sign, upload nars and narinfos,
# upload PACKAGED last, reuse a complete release, and prune to the newest
# two daily releases without touching this run's tag.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$here/.." && pwd)
mkdir -p "$repo/.tmp"
work=$(mktemp -d "$repo/.tmp/test-collect-publish.XXXXXX")
trap 'rm -rf "$work"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() {
  echo "FAIL $1"
  fail=1
}

bin=$work/bin
mkdir -p "$bin" "$work/logs"
for tool in jq python3; do
  command -v "$tool" > /dev/null || {
    echo "needs $tool (nix shell nixpkgs#jq)" >&2
    exit 1
  }
done

# --- fixture store paths ---------------------------------------------------
store=$work/store
mkdir -p "$store"
rust=$store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-voxtype-1.3.2
go=$store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-upstream-go-tool
signed=$store/ffffffffffffffffffffffffffffffff-already-signed-lib
download=$store/12121212121212121212121212121212-downloaded-app
wrapper=$store/34343434343434343434343434343434-wrapped-app
subst=$store/dddddddddddddddddddddddddddddddd-substituted-lib
mkdir -p "$rust" "$go" "$signed" "$download" "$wrapper" "$subst"
rust_drv=/nix/store/aaaaaaaaaaaa-voxtype.drv
root_drv=/nix/store/999999999999-toplevel.drv

# Every fixture except the substituted path has a local build log: built
# here is proven by the log existing, never by what it contains.
for d in aaaaaaaaaaaa-voxtype bbbbbbbbbbbb-tool ffffffffffff-signed-lib 121212121212-downloaded-app 343434343434-wrapped-app; do
  printf '+ builder ran\n' > "$work/logs/$d.drv.log"
done
# The substituted path deliberately has no log fixture.

cat > "$bin/nix-store" << SHIM
#!/usr/bin/env bash
set -euo pipefail
if [ "\$1 \$2" = "-q --requisites" ]; then
  case " \$* " in
    *"$root_drv"*) printf '%s\n' "$root_drv" "$rust_drv" ;;
    *) printf '%s\n' "$rust" "$go" "$signed" "$download" "$wrapper" "$subst" ;;
  esac
  exit 0
fi
if [ "\$1" = "--verify-path" ]; then
  [ -d "\$2" ] && exit 0 || exit 1
fi
if [ "\$1 \$2" = "-q --outputs" ]; then
  # The ghost output was never built; collect must skip it, not die on it.
  printf '%s\n' "$rust" "$store/77777777777777777777777777777777-never-built"
  exit 0
fi
if [ "\$1 \$2" = "-q --deriver" ]; then
  case \$3 in
    "$rust") echo "$rust_drv" ;;
    "$go") echo /nix/store/bbbbbbbbbbbb-tool.drv ;;
    "$signed") echo /nix/store/ffffffffffff-signed-lib.drv ;;
    "$download") echo /nix/store/121212121212-downloaded-app.drv ;;
    "$wrapper") echo /nix/store/343434343434-wrapped-app.drv ;;
    "$subst") echo /nix/store/dddddddddddd-lib.drv ;;
    *) echo "unknown-deriver" ;;
  esac
  exit 0
fi
echo "stub nix-store: unsupported: \$*" >&2; exit 1
SHIM

cat > "$bin/nix" << SHIM
#!/usr/bin/env bash
set -euo pipefail
case "\${1:-}" in
  log)
    drv=\${2##*/}
    f="$work/logs/\$drv.log"
    [ -f "\$f" ] || exit 1
    cat "\$f" ;;
  path-info)
    # The Go tool answers at cache.nixos.org; the signed lib only at the
    # signed cache. Both are substitutable and never republished.
    [ "\${4:-}" = "$go" ] && exit 0
    [ "\${4:-}" = "$signed" ] && [ "\${3:-}" != "https://cache.nixos.org" ] && exit 0
    exit 1 ;;
  derivation)
    # \$2 is "show", \$3 the derivation path.
    case "\${3##*/}" in
      121212121212-downloaded-app.drv)
        printf '%s\n' '{"derivations":{"121212121212-downloaded-app.drv":{"builder":"/nix/store/x-curl/bin/curl","env":{"name":"downloaded-app","outputHash":"sha256-deadbeef"},"outputs":{"out":{"hash":"sha256-deadbeef"}}}}}' ;;
      343434343434-wrapped-app.drv)
        printf '%s\n' '{"derivations":{"343434343434-wrapped-app.drv":{"builder":"/nix/store/x-buildenv/bin/buildenv","env":{"name":"wrapped-app-wrapper"},"outputs":{"out":{"path":"/nix/store/34343434343434343434343434343434-wrapped-app"}}}}}' ;;
      *)
        d=\${3##*/}
        printf '{"derivations":{"%s":{"builder":"/nix/store/x-bash/bin/bash","env":{"name":"fixture"},"outputs":{"out":{"path":"/nix/store/x"}}}}}\n' "\$d" ;;
    esac ;;
  store)
    [ "\$2" = sign ] || { echo "stub nix: unsupported store \$*" >&2; exit 1; }
    printf 'sign %s\n' "\${@:4}" >> "$work/calls" ;;
  copy)
    printf 'copy %s\n' "$*" >> "$work/calls"
    dest=\${3#file://}; dest=\${dest%% *}
    for p in "\${@:3}"; do :; done
    for p in "\$@"; do
      case \$p in "$store"/*) ;; *) continue;; esac
      h=\${p##*/}; h=\${h%%-*}
      mkdir -p "\$dest/nar"
      printf 'fake nar for %s\n' "\$p" > "\$dest/nar/\$h.nar.xz"
      { printf 'URL: nar/%s.nar.xz\n' "\$h"
        printf 'Sig: kernel-cache-name:fake\n'; } > "\$dest/\$h.narinfo"
    done ;;
  *) echo "stub nix: unsupported: \$*" >&2; exit 1 ;;
esac
SHIM

cat > "$bin/gh" << SHIM
#!/usr/bin/env bash
set -euo pipefail
printf 'gh %s\n' "\$*" >> "$work/calls"
if [ "\$1 \$2" = "release list" ]; then
  # Real gh applies its -q filter before printing; the stub does the same.
  printf '%s\n' daily-2026-12-20 daily-2026-12-21 daily-2026-12-22 daily-2026-12-23 kernel-7.3.0 kernel-7.3.1 kernel-7.3.2
  exit 0
fi
if [ "\$1 \$2" = "release download" ]; then
  # A --dir download (the prune carry) copies the seeded fixture release.
  dir=
  prev=
  for a in "\$@"; do [ "\$prev" = --dir ] && dir=\$a; prev=\$a; done
  if [ -n "\$dir" ]; then
    tag=\$3
    src="$work/carry-fixtures/\$tag"
    [ -d "\$src" ] && cp "\$src"/* "\$dir/"
    exit 0
  fi
  # PACKAGED exists only when the test pre-seeded the release directory.
  if [ ! -f "$work/packaged-fixture" ]; then
    case \$3 in
      daily-2026-12-2[0-3]|kernel-*)
        out=
        prev=
        for a in "\$@"; do [ "\$prev" = --output ] && out=\$a; prev=\$a; done
        : >"\$out"; exit 0 ;;
      *) exit 1 ;;
    esac
  fi
  out=
  prev=
  for a in "\$@"; do [ "\$prev" = --output ] && out=\$a; prev=\$a; done
  cp "$work/packaged-fixture" "\$out"
  exit 0
fi
if [ "\$1 \$2" = "release view" ]; then
  tag=\$3
  if [ -f "$work/view-assets-fixture" ]; then cat "$work/view-assets-fixture"; exit 0; fi
  if [ -f "$work/packaged-fixture" ]; then echo PACKAGED; exit 0; fi
  if [ -d "$work/carry-fixtures/\$tag" ]; then ls "$work/carry-fixtures/\$tag"; exit 0; fi
  case \$tag in
    daily-2026-12-2[0-3]|kernel-*) echo PACKAGED; exit 0 ;;
  esac
  echo "release not found" >&2; exit 1
fi
exit 0
SHIM
chmod +x "$bin/nix" "$bin/nix-store" "$bin/gh"

# --- collect ----------------------------------------------------------------
printf '%s
' "$rust_drv" > "$work/declared"
printf '%s
' "$root_drv" > "$work/roots"
got=$(cd "$work" && PATH="$bin:$PATH" CACHE_URL=https://example.invalid "$here/collect-heavy.sh" "$work/declared" "$work/roots" | sort)
if [ "$got" = "$rust" ]; then ok "collect publishes only the declared, locally built, unserved path"; else bad "collect got: $got"; fi

# A declared derivation in no closure is stale: the run fails and
# publishes nothing.
printf '%s
' "$rust_drv" /nix/store/zzzzzzzzzzzz-stale.drv > "$work/declared-stale"
stale_out=$(cd "$work" && PATH="$bin:$PATH" CACHE_URL=https://example.invalid "$here/collect-heavy.sh" "$work/declared-stale" "$work/roots" 2> /dev/null) && stale_rc=0 || stale_rc=$?
if [ "$stale_rc" != 0 ] && [ -z "$stale_out" ]; then
  ok "stale declaration fails the collect with nothing published"
else
  bad "stale declaration: rc=$stale_rc out=$stale_out"
fi

# --- publish ---------------------------------------------------------------
# Prune fixtures: the oldest daily release is the only copy of a carried
# kernel path; the next holds only the rust path this run also publishes.
carried=$store/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee-kernel-7.3.11
mkdir -p "$carried" "$work/carry-fixtures/daily-2026-12-20" "$work/carry-fixtures/daily-2026-12-21"
printf '%s\n' "$carried" > "$work/carry-fixtures/daily-2026-12-20/PACKAGED"
printf 'fake nar\n' > "$work/carry-fixtures/daily-2026-12-20/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.nar.xz"
{
  printf 'URL: https://github.com/owner/repo/releases/download/daily-2026-12-20/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.nar.xz\n'
  printf 'Sig: kernel-cache-name:fake\n'
} > "$work/carry-fixtures/daily-2026-12-20/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.narinfo"
printf '%s\n' "$rust" > "$work/carry-fixtures/daily-2026-12-21/PACKAGED"
printf 'fake nar\n' > "$work/carry-fixtures/daily-2026-12-21/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.nar.xz"
{
  printf 'URL: https://github.com/owner/repo/releases/download/daily-2026-12-21/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.nar.xz\n'
  printf 'Sig: kernel-cache-name:fake\n'
} > "$work/carry-fixtures/daily-2026-12-21/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.narinfo"
for kt in kernel-7.3.0 kernel-7.3.1 kernel-7.3.2; do
  mkdir -p "$work/carry-fixtures/$kt"
  : > "$work/carry-fixtures/$kt/PACKAGED"
done
printf '%s\n' "$rust" > "$work/heavy"
(
  cd "$work"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" > publish.log 2>&1
) || {
  bad "publish failed"
  cat "$work/publish.log"
}

grep -q '^sign ' "$work/calls" && ok "paths signed before copy" || bad "no sign call"
sign_line=$(grep -n '^sign ' "$work/calls" | head -n1 | cut -d: -f1)
copy_line=$(grep -n '^copy ' "$work/calls" | head -n1 | cut -d: -f1)
[ -n "$sign_line" ] && [ -n "$copy_line" ] && [ "$sign_line" -lt "$copy_line" ] &&
  ok "signing precedes copying" || bad "copy ran before signing (sign=$sign_line copy=$copy_line)"
nar_up=$(grep -n 'release upload.*\.nar\.xz' "$work/calls" | head -n1 | cut -d: -f1)
info_up=$(grep -n 'release upload.*\.narinfo' "$work/calls" | head -n1 | cut -d: -f1)
packaged_up=$(grep -n 'release upload.*PACKAGED' "$work/calls" | tail -n1 | cut -d: -f1)
[ -n "$nar_up" ] && [ -n "$info_up" ] && [ -n "$packaged_up" ] && [ "$nar_up" -lt "$packaged_up" ] && [ "$info_up" -lt "$packaged_up" ] &&
  ok "nar and narinfo uploads precede the final PACKAGED" || bad "asset uploads missing or after PACKAGED (nar=$nar_up info=$info_up packaged=$packaged_up)"
# PACKAGED uploaded after the nars and narinfos.
last_upload=$(grep '^gh release upload' "$work/calls" | tail -n1)
case $last_upload in *./PACKAGED*) ok "PACKAGED uploaded last" ;; *) bad "last upload is not PACKAGED: $last_upload" ;; esac
[ -f "$work/narinfos/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.narinfo" ] && ok "narinfo rewritten in narinfos/" || bad "narinfo missing"
grep -qx "URL: https://github.com/owner/repo/releases/download/daily-2026-12-25/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.nar.xz" \
  "$work/narinfos/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.narinfo" &&
  ok "narinfo points at the release asset" || bad "narinfo URL not rewritten"
# Prune keeps the newest two daily releases plus this run's, never kernel-*.
grep -q 'release delete daily-2026-12-20' "$work/calls" && grep -q 'release delete daily-2026-12-21' "$work/calls" &&
  ok "prune keeps newest two daily releases" || bad "prune did not drop the two oldest dailies"
grep -q 'release delete daily-2026-12-22' "$work/calls" && bad "newest daily wrongly pruned" || ok "newest daily kept"
grep -q 'release delete daily-2026-12-23' "$work/calls" && bad "second-newest daily wrongly pruned" || ok "second-newest daily kept"
grep -q 'release delete kernel-7.3.0' "$work/calls" && grep -q 'release delete kernel-7.3.1' "$work/calls" &&
  grep -q 'release delete kernel-7.3.2' "$work/calls" &&
  ok "all legacy kernel releases retire once a daily survivor exists" || bad "legacy kernel releases were not all retired"
grep -q 'release delete daily-2026-12-25' "$work/calls" && bad "current release pruned" || ok "current release kept"
grep -q "release upload daily-2026-12-25 ./carry-daily-2026-12-20/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.nar.xz" "$work/calls" &&
  ok "doomed release's unique path carried into the survivor" || bad "carried kernel path was not uploaded to the survivor"
carry_line=$(grep -n 'carry-daily-2026-12-20' "$work/calls" | head -n1 | cut -d: -f1)
delete_line=$(grep -n 'release delete daily-2026-12-20' "$work/calls" | head -n1 | cut -d: -f1)
[ -n "$carry_line" ] && [ -n "$delete_line" ] && [ "$carry_line" -lt "$delete_line" ] &&
  ok "carry happens before the delete" || bad "release deleted before its paths were carried"
grep -qxF "$carried" "$work/PACKAGED" &&
  ok "survivor manifest gained the carried path" || bad "survivor PACKAGED lacks the carried path"
grep -qx "URL: https://github.com/owner/repo/releases/download/daily-2026-12-25/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.nar.xz" \
  "$work/carried-narinfos/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.narinfo" &&
  ok "carried narinfo points at the survivor release" || bad "carried narinfo URL not rewritten"

# --- incomplete release heals from its narinfos -----------------------------
# A release that died mid-upload has narinfos but no PACKAGED. The publisher
# seeds the manifest from those narinfos and unions, instead of replacing
# the manifest and orphaning the earlier assets.
: > "$work/calls"
mkdir -p "$work/carry-fixtures/daily-2026-12-25"
printf 'StorePath: %s\n' "$carried" > "$work/carry-fixtures/daily-2026-12-25/eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee.narinfo"
rm -f "$work/PACKAGED" "$work/PACKAGED.published"
(
  cd "$work"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" > publish4.log 2>&1
) || {
  bad "incomplete-release publish failed"
  cat "$work/publish4.log"
}
grep -qxF "$carried" "$work/PACKAGED" && grep -qxF "$rust" "$work/PACKAGED" &&
  ok "incomplete release manifest healed from narinfos and unioned" || bad "healed PACKAGED lacks a path: $(cat "$work/PACKAGED" 2> /dev/null)"

# --- same-day rerun unions the manifest -------------------------------------
# A second publish under a tag that already carries the kernel path must
# write the union, not replace the manifest with only today's paths.
: > "$work/calls"
printf '%s\n' "$carried" > "$work/packaged-fixture"
printf 'sign-baseline\n' >> "$work/calls"
(
  cd "$work"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" > publish3.log 2>&1
) || {
  bad "same-day publish failed"
  cat "$work/publish3.log"
}
grep -qxF "$carried" "$work/PACKAGED" && grep -qxF "$rust" "$work/PACKAGED" &&
  ok "same-day manifest is the union of old and new paths" || bad "same-day PACKAGED is not the union: $(cat "$work/PACKAGED")"
rm -f "$work/packaged-fixture"

# --- reuse a complete release ----------------------------------------------
printf '%s\n' "$rust" > "$work/packaged-fixture"
# Seed the survivor manifest explicitly: prune must find the carried path
# already present, so this case does not depend on a previous case's files.
printf '%s\n%s\n' "$carried" "$rust" | sort -u > "$work/PACKAGED"
: > "$work/calls"
(
  cd "$work"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" > publish2.log 2>&1
) || {
  bad "reuse publish failed"
  cat "$work/publish2.log"
}
grep -q '^sign ' "$work/calls" && bad "complete release re-signed" || ok "complete release reused without re-signing"
grep -q 'release upload' "$work/calls" && bad "complete release re-uploaded" || ok "complete release not re-uploaded"

# --- a created-but-empty release does not wedge the rerun -------------------
: > "$work/view-assets-fixture"
mkdir -p "$work/noassets-run"
: > "$work/calls"
(
  cd "$work/noassets-run"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" > publish6.log 2>&1
) || {
  bad "no-assets release publish failed"
  cat "$work/noassets-run/publish6.log"
}
grep -qxF "$rust" "$work/noassets-run/PACKAGED" 2> /dev/null &&
  ok "release with no assets yet is treated as empty, not fatal" || bad "no-assets release was not handled as empty"
rm -f "$work/view-assets-fixture"

# --- an empty heavy list is a successful day --------------------------------
rm -f "$work/packaged-fixture"
: > "$work/empty-heavy"
: > "$work/calls"
mkdir -p "$work/empty-run"
(
  cd "$work/empty-run"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-26 "$work/empty-heavy" > publish5.log 2>&1
) || {
  bad "empty heavy list failed"
  cat "$work/empty-run/publish5.log"
}
grep -q '^sign ' "$work/calls" && bad "empty heavy list signed paths" || ok "empty heavy list publishes nothing and exits 0"
grep -q 'release delete daily-2026-12-20' "$work/calls" &&
  ok "empty heavy list still prunes" || bad "empty heavy list did not reach prune"

exit "$fail"
