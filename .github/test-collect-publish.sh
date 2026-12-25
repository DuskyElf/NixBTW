#!/usr/bin/env bash
# Rehearse collect-heavy.sh and publish-heavy.sh end to end against stubbed
# nix, nix-store and gh.
#
# Fixtures: a Rust-built path (heavy, unpublished), a Go-built path upstream
# already serves (heavy but substitutable, so not published), a
# download-and-wrap path (built here, not a compilation), and a substituted
# path (no local log). The publisher must sign, upload nars and narinfos,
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
bad() { echo "FAIL $1"; fail=1; }

bin=$work/bin
mkdir -p "$bin" "$work/logs"
for tool in jq python3; do
  command -v "$tool" >/dev/null || { echo "needs $tool (nix shell nixpkgs#jq)" >&2; exit 1; }
done

# --- fixture store paths ---------------------------------------------------
store=$work/store
mkdir -p "$store"
rust=$store/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-voxtype-1.3.2
go=$store/bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb-upstream-go-tool
wrap=$store/cccccccccccccccccccccccccccccccc-wrapped-app
subst=$store/dddddddddddddddddddddddddddddddd-substituted-lib
mkdir -p "$rust" "$go" "$wrap" "$subst"

cat >"$work/logs/aaaaaaaaaaaa-voxtype.drv.log" <<'EOF'
+ cargo build --release
   Compiling voxtype v1.3.2
EOF
cat >"$work/logs/bbbbbbbbbbbb-tool.drv.log" <<'EOF'
+ go build ./cmd/tool
EOF
cat >"$work/logs/cccccccccccc-app.drv.log" <<'EOF'
+ curl -fLo app.AppImage https://example.invalid/app
+ wrapProgram app --prefix PATH : /nix/store/eee/bin
EOF
# The substituted path deliberately has no log fixture.

deriver_of() {
  case $1 in
    "$rust") echo /nix/store/aaaaaaaaaaaa-voxtype.drv ;;
    "$go") echo /nix/store/bbbbbbbbbbbb-tool.drv ;;
    "$wrap") echo /nix/store/cccccccccccc-app.drv ;;
    "$subst") echo /nix/store/dddddddddddd-lib.drv ;;
  esac
}
export -f deriver_of 2>/dev/null || true

cat >"$bin/nix-store" <<SHIM
#!/usr/bin/env bash
set -euo pipefail
if [ "\$1 \$2" = "-q --requisites" ]; then
  printf '%s\n' "$rust" "$go" "$wrap" "$subst"
  exit 0
fi
if [ "\$1 \$2" = "-q --deriver" ]; then
  case \$3 in
    "$rust") echo /nix/store/aaaaaaaaaaaa-voxtype.drv ;;
    "$go") echo /nix/store/bbbbbbbbbbbb-tool.drv ;;
    "$wrap") echo /nix/store/cccccccccccc-app.drv ;;
    "$subst") echo /nix/store/dddddddddddd-lib.drv ;;
    *) echo "unknown-deriver" ;;
  esac
  exit 0
fi
echo "stub nix-store: unsupported: \$*" >&2; exit 1
SHIM

cat >"$bin/nix" <<SHIM
#!/usr/bin/env bash
set -euo pipefail
case "\${1:-}" in
  log)
    drv=\${2##*/}
    f="$work/logs/\$drv.log"
    [ -f "\$f" ] || exit 1
    cat "\$f" ;;
  path-info)
    # Only the Go tool answers upstream: substitutable, never republished.
    [ "\${4:-}" = "$go" ] && exit 0
    exit 1 ;;
  store)
    [ "\$2" = sign ] || { echo "stub nix: unsupported store \$*" >&2; exit 1; }
    printf 'sign %s\n' "\${@:4}" >> "$work/calls" ;;
  copy)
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

cat >"$bin/gh" <<SHIM
#!/usr/bin/env bash
set -euo pipefail
printf 'gh %s\n' "\$*" >> "$work/calls"
if [ "\$1 \$2" = "release list" ]; then
  # Real gh applies its -q filter before printing; the stub does the same.
  printf '%s\n' daily-2026-12-20 daily-2026-12-21 daily-2026-12-22 daily-2026-12-23
  exit 0
fi
if [ "\$1 \$2" = "release download" ]; then
  # PACKAGED exists only when the test pre-seeded the release directory.
  [ -f "$work/packaged-fixture" ] || exit 1
  out=
  prev=
  for a in "\$@"; do [ "\$prev" = --output ] && out=\$a; prev=\$a; done
  cp "$work/packaged-fixture" "\$out"
  exit 0
fi
if [ "\$1 \$2" = "release view" ]; then exit "\${FAKE_GH_VIEW_RC:-1}"; fi
exit 0
SHIM
chmod +x "$bin/nix" "$bin/nix-store" "$bin/gh"

# --- collect ----------------------------------------------------------------
: >"$work/calls"
printf '%s\n' "$rust" >"$work/root"
got=$(cd "$work" && PATH="$bin:$PATH" CACHE_URL=https://example.invalid "$here/collect-heavy.sh" "$work/root" | sort)
if [ "$got" = "$rust" ]; then ok "collect publishes only the rust path"; else bad "collect got: $got"; fi

# --- publish ---------------------------------------------------------------
printf '%s\n' "$rust" >"$work/heavy"
(
  cd "$work"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" >publish.log 2>&1
) || { bad "publish failed"; cat "$work/publish.log"; }

grep -q '^sign ' "$work/calls" && ok "paths signed before copy" || bad "no sign call"
# PACKAGED uploaded after the nars and narinfos.
last_upload=$(grep '^gh release upload' "$work/calls" | tail -n1)
case $last_upload in *./PACKAGED*) ok "PACKAGED uploaded last" ;; *) bad "last upload is not PACKAGED: $last_upload" ;; esac
[ -f "$work/narinfos/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.narinfo" ] && ok "narinfo rewritten in narinfos/" || bad "narinfo missing"
grep -qx "URL: https://github.com/owner/repo/releases/download/daily-2026-12-25/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.nar.xz" \
  "$work/narinfos/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.narinfo" \
  && ok "narinfo points at the release asset" || bad "narinfo URL not rewritten"
# Prune keeps the newest two daily releases plus this run's, never kernel-*.
grep -q 'release delete daily-2026-12-20' "$work/calls" && grep -q 'release delete daily-2026-12-21' "$work/calls" \
  && ok "prune keeps newest two daily releases" || bad "prune did not drop the two oldest dailies"
grep -q 'release delete daily-2026-12-22' "$work/calls" && bad "newest daily wrongly pruned" || ok "newest daily kept"
grep -q 'release delete daily-2026-12-23' "$work/calls" && bad "second-newest daily wrongly pruned" || ok "second-newest daily kept"
grep -q 'release delete kernel-7.3.1' "$work/calls" && bad "kernel release pruned by daily prune" || ok "kernel releases untouched by daily prune"
grep -q 'release delete daily-2026-12-25' "$work/calls" && bad "current release pruned" || ok "current release kept"

# --- reuse a complete release ----------------------------------------------
printf '%s\n' "$rust" >"$work/packaged-fixture"
: >"$work/calls"
(
  cd "$work"
  PATH="$bin:$PATH" RELEASE_REPO=owner/repo CACHE_URL=https://example.invalid \
    CACHE_KEY_NAME=kernel-cache-name NIX_SECRET_KEY=fake GH_TOKEN=fake \
    "$here/publish-heavy.sh" daily-2026-12-25 "$work/heavy" >publish2.log 2>&1
) || { bad "reuse publish failed"; cat "$work/publish2.log"; }
grep -q '^sign ' "$work/calls" && bad "complete release re-signed" || ok "complete release reused without re-signing"
grep -q 'release upload' "$work/calls" && bad "complete release re-uploaded" || ok "complete release not re-uploaded"

exit "$fail"
