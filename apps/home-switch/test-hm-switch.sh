#!/usr/bin/env bash
# Shims for nix/nix-instantiate/nix-env against a temp tree/store/state; no real store, profile or state is touched.
set -euo pipefail

# Case 3 only means something if the test itself does not run under C.
export LC_ALL=C LANG=C

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
script=$here/hm-switch.sh
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

ok() { echo "ok: $*"; }

if [ ! -x "$script" ]; then
  fail "$script is missing or not executable"
fi

repo=$work/dotfiles
store=$work/store
state=$work/state
bin=$work/bin
mkdir -p "$repo/apps/home-switch" "$repo/nix" "$store" "$state/nix/profiles" "$bin" "$work/home"
printf '{ }\n' > "$repo/nix/entry.nix"
cp -- "$script" "$repo/apps/home-switch/hm-switch.sh"
under_test=$repo/apps/home-switch/hm-switch.sh
# Dotted names sort before letters under C and after them under en_US.
printf 'ignored\n' > "$repo/.gitignore"

cat > "$bin/nix" << 'SHIM'
#!/usr/bin/env bash
# Stand-in for the two nix calls the switch makes. The derivation is named
# after the tree's content, so an edit produces a different generation and a
# revert reproduces the earlier one.
set -euo pipefail

if [ "${1:-}" = build ]; then
    printf 'build\n' >> "$HM_TEST_BUILDS"
    if [ -n "${HM_TEST_BUILD_FAIL:-}" ]; then
        echo "shim nix: error: builder for the cached derivation failed" >&2
        exit 1
    fi
    link= drv= skip=
    for arg in "$@"; do
        if [ -n "$skip" ]; then
            link=$arg
            skip=
            continue
        fi
        case $arg in
            --out-link) skip=1 ;;
            build | --*) ;;
            *) drv=$arg ;;
        esac
    done
    [ -n "$link" ] && [ -n "$drv" ] || {
        echo "shim nix: unexpected build arguments: $*" >&2
        exit 2
    }
    out=${drv%'^*'}
    out=${out%.drv}
    mkdir -p "$out"
    if [ -z "${HM_TEST_NO_GENVERSION:-}" ]; then
        printf '1\n' > "$out/gen-version"
    fi
    cat > "$out/activate" <<'ACT'
#!/usr/bin/env bash
printf '%s\n' "$0" >> "$HM_TEST_ACTS"
[ -z "${HM_TEST_ACT_FAIL:-}" ] || exit 1
ACT
    chmod +x "$out/activate"
    ln -sfn "$out" "$link"
    exit 0
fi

echo "shim nix: unsupported invocation: $*" >&2
exit 2
SHIM

cat > "$bin/nix-instantiate" << 'SHIM'
#!/usr/bin/env bash
# Stand-in for the one instantiate call the switch makes. The derivation is
# named after the tree content, and the GC warning the real tool prints when no
# root is given is reproduced so the script's filter is exercised.
set -euo pipefail
[ "${1:-}" = "$HM_TEST_REPO/nix/entry.nix" ] || {
    echo "shim nix-instantiate: unexpected file: ${1:-}" >&2
    exit 2
}
[ "${2:-}" = -A ] || {
    echo "shim nix-instantiate: unexpected arguments: $*" >&2
    exit 2
}
case "${3:-}" in
    'home."duskyelf@'*'".activationPackage') ;;
    *) echo "shim nix-instantiate: unexpected attribute: ${3:-}" >&2; exit 2 ;;
esac
if [ -n "${HM_TEST_EVAL_FAIL:-}" ]; then
    echo "shim nix-instantiate: error: cannot evaluate the entry point" >&2
    exit 1
fi
printf "warning: you did not specify '--add-root'; the result might be removed by the garbage collector\n" >&2
if [ -n "${HM_TEST_EVAL_EDIT:-}" ]; then
    printf 'edited by the shim\n' > "$HM_TEST_REPO/edited-by-nix"
fi
hash=$( (cd -- "$HM_TEST_REPO" && find . -type f -print0 | sort -z | xargs -0 sha256sum | sha256sum) | cut -c1-32)
drv=$HM_TEST_STORE/$hash-home-manager-generation.drv
printf 'built from %s\n' "$HM_TEST_REPO" > "$drv"
printf 'eval\n' >> "$HM_TEST_EVALS"
printf '%s' "$drv"
SHIM

cat > "$bin/nix-env" << 'SHIM'
#!/usr/bin/env bash
# Stand-in for `nix-env --profile <link> --set <generation>`.
set -euo pipefail
[ "${1:-}" = --profile ] && [ "${3:-}" = --set ] || {
    echo "shim nix-env: unexpected arguments: $*" >&2
    exit 2
}
ln -sfn "$4" "$2"
SHIM

# The switch derives its home attribute from id/hostname; pin both so the
# fixture attribute matches on any runner, not just the owner's laptop.
cat > "$bin/id" << 'SHIM'
#!/usr/bin/env bash
printf 'duskyelf\n'
SHIM

cat > "$bin/hostname" << 'SHIM'
#!/usr/bin/env bash
printf 'asus\n'
SHIM

chmod +x "$bin/nix" "$bin/nix-env" "$bin/nix-instantiate" "$bin/id" "$bin/hostname"

# Script arguments for the next run, so an env assignment can come first.
ARGS=
run() {
  env PATH="$bin:$PATH" HOME="$work/home" XDG_STATE_HOME="$state" \
    HM_TEST_REPO="$repo" HM_TEST_STORE="$store" \
    HM_TEST_EVALS="$work/evals" HM_TEST_BUILDS="$work/builds" \
    HM_TEST_ACTS="$work/acts" "$@" \
    "$under_test" $ARGS
}

reset() {
  : > "$work/evals"
  : > "$work/builds"
  : > "$work/acts"
}

count() {
  if [ -s "$1" ]; then wc -l < "$1" | tr -d ' '; else echo 0; fi
}

cache=$state/hm-switch/drv-cache
activated=$state/hm-switch/activated
profile=$state/nix/profiles/home-manager

profile_is_active() {
  [ -e "$profile" ] && [ -s "$activated" ] &&
    [ "$(readlink -f "$profile")" = "$(cat "$activated")" ]
}

# ---------------------------------------------------------------- cold tree ---
reset
printf 'first\n' > "$repo/apps.nix"
out=$(run)
grep -Fq 'activating' <<< "$out" || fail "cold tree: activation not reported"
profile_is_active || fail "cold tree: profile and marker disagree"
[ -s "$cache" ] || fail "cold tree: cache was not written"
ok "cold tree activates and moves the profile"

# ------------------------------------------------------------- no-op tree -----
reset
out=$(run)
grep -Fq 'already active' <<< "$out" || fail "no-op: unchanged tree not reported active"
mkdir -p "$repo/.git"
printf 'object\n' > "$repo/.git/junk"
out=$(run)
grep -Fq 'already active' <<< "$out" || fail "no-op: .git changed the outcome"
rm -rf "$repo/.git"
LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8 out=$(run)
grep -Fq 'already active' <<< "$out" || fail "no-op: locale changed the outcome"
ok "same tree, .git present and a foreign locale all stay a no-op"

# ----------------------------------------------------------- re-activates -----
reset
printf 'second\n' > "$repo/apps.nix"
out=$(run)
grep -Fq 'activating' <<< "$out" || fail "re-activates: edit was not activated"
profile_is_active || fail "re-activates: edit left profile and marker disagreeing"
reset
chmod +x "$repo/apps.nix"
out=$(run)
# The fake derivation is named by file bytes only, so a mode-only change yields
# the active generation; the eval is the observable sign the key changed.
[ "$(count "$work/evals")" = 1 ] || fail "re-activates: mode change did not re-evaluate"
chmod -x "$repo/apps.nix"
reset
ln -sfn first "$repo/link"
out=$(run)
[ "$(count "$work/evals")" = 1 ] || fail "re-activates: new symlink did not re-evaluate"
reset
ln -sfn second "$repo/link"
out=$(run)
[ "$(count "$work/evals")" = 1 ] || fail "re-activates: retargeted symlink did not re-evaluate"
rm -f "$repo/link"
ok "edit, mode change and symlink retarget each re-activate"

# ------------------------------------------------------ torn activation -------
reset
printf '%s\n' /nix/store/00000000000000000000000000000000-home-manager-generation > "$activated"
out=$(run)
grep -Fq 'activating' <<< "$out" || fail "torn activation was skipped"
profile_is_active || fail "torn activation: marker not repaired"
ok "a torn activation is repaired by re-activating"

# ------------------------------------------------------- cache recovery -------
reset
printf 'first\n' > "$repo/apps.nix"
out=$(run)
grep -Fq 'activating' <<< "$out" || fail "cache recovery: reverted tree was not activated"
profile_is_active || fail "cache recovery: reverted tree left profile and marker disagreeing"
reset
for dir in "$store"/*-home-manager-generation; do rm -rf "$dir"; done
out=$(run)
grep -Fq 'already active' <<< "$out" || fail "cache recovery: rebuilt active generation not recognised"
reset
printf 'second\n' > "$repo/apps.nix"
out=$(run)
grep -Fq 'activating' <<< "$out" || fail "cache recovery: rebuilt inactive generation was not activated"
profile_is_active || fail "cache recovery: rebuilt generation left profile and marker disagreeing"
reset
rm -rf "$store"
mkdir -p "$store"
out=$(run)
# The re-evaluated generation is the active one, so the sign of recovery is the eval.
[ "$(count "$work/evals")" = 1 ] || fail "cache recovery: missing derivation did not re-evaluate"
profile_is_active || fail "cache recovery: re-evaluated generation left profile and marker disagreeing"
ok "reverted, collected-output and collected-derivation trees all recover"

# --------------------------------------------------- failed activation --------
reset
printf 'fifth\n' > "$repo/apps.nix"
set +e
out=$(run HM_TEST_ACT_FAIL=1)
status=$?
set -e
[ "$status" -ne 0 ] || fail "failed activation: exited 0"
grep -Fq 'activating' <<< "$out" || fail "failed activation: was not attempted"
[ "$(cat "$activated")" != "$(readlink -f "$profile")" ] || fail "failed activation: was recorded as done"
reset
if ! out=$(run); then fail "failed activation: retry exited non-zero"; fi
grep -Fq 'activating' <<< "$out" || fail "failed activation: retry skipped the activation"
profile_is_active || fail "failed activation: retry left profile and marker disagreeing"
ok "a failed activation is retried, not recorded"

# ---------------------------------------------------- legacy generation -------
reset
printf 'third\n' > "$repo/apps.nix"
before=$(readlink -f "$profile")
set +e
out=$(run HM_TEST_NO_GENVERSION=1 2>&1)
status=$?
set -e
[ "$status" -ne 0 ] || fail "legacy generation: exited 0"
grep -Fq 'no gen-version' <<< "$out" || fail "legacy generation: not explained"
[ "$(readlink -f "$profile")" = "$before" ] || fail "legacy generation: profile was moved"
ok "a generation without gen-version is refused"

# ------------------------------------------------------------ eval output -----
reset
printf 'warning case\n' > "$repo/case13.nix"
out=$(run 2>&1)
if grep -Fq "did not specify '--add-root'" <<< "$out"; then
  fail "eval warning leaked to the user"
fi
ok "the instantiate GC warning is filtered"
reset
printf 'failing case\n' > "$repo/case13b.nix"
status=0
out=$(run HM_TEST_EVAL_FAIL=1 2>&1) || status=$?
[ "$status" -ne 0 ] || fail "failed eval: exited 0"
grep -Fq 'cannot evaluate the entry point' <<< "$out" ||
  fail "failed eval: error did not reach the user; got: $out"
[ ! -s "$work/evals" ] || fail "failed eval: recorded a derivation"
ok "a failed eval is reported and builds nothing"

# ------------------------------------------------------------ edit mid-build --
reset
printf 'sixth\n' > "$repo/apps.nix"
out=$(run HM_TEST_EVAL_EDIT=1 2>&1)
grep -Fq 'changed during the build' <<< "$out" || fail "edit mid-build: not reported"
rm -f "$repo/edited-by-nix"
reset
if ! out=$(run); then fail "edit mid-build: follow-up run failed"; fi
[ "$(count "$work/evals")" = 1 ] || fail "edit mid-build: the pre-edit tree reused a stale cache line"
ok "an edit during the build is not cached"

echo
echo "PASS"
