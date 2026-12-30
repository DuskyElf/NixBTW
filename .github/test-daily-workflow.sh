#!/usr/bin/env bash
# Rehearse daily-relock.sh against stubbed nix, tack and git, and pin the
# workflow's job order: build-push evaluates, checks, builds declared packages
# and pushes, and commit needs build-push, so the lock commit cannot land
# before the cache push succeeds.
#
# Cases: a forward kernel move stands; a backwards candidate holds the
# kernel pin at its locked rev in the candidate lock while the other pins
# still move; the named pin list reaches tack exactly, kernel pin included.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$here/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0
ok() { echo "ok   $1"; }
bad() {
  echo "FAIL $1"
  fail=1
}

for tool in jq python3; do
  command -v "$tool" > /dev/null || {
    echo "needs $tool (nix shell nixpkgs#jq)" >&2
    exit 1
  }
done

bin=$work/bin
mkdir -p "$bin"

# Fake nix: kernelVersions answers from the lock fixture's state file, which
# the fake tack flips when it "updates" the kernel pin.
cat > "$bin/nix" << SHIM
#!/usr/bin/env bash
set -euo pipefail
case "\${3:-}" in *#kernelVersions) ;; *) echo "stub nix: unsupported: $*" >&2; exit 1;; esac
if [ "\$1" = eval ]; then
  cat "$work/\$(cat "$work/state")"
  exit 0
fi
echo "stub nix: unsupported: \$*" >&2; exit 1
SHIM

cat > "$bin/tack" << SHIM
#!/usr/bin/env bash
set -euo pipefail
[ "\${1:-}" = update ] || { echo "stub tack: unsupported: \$*" >&2; exit 1; }
printf '%s\n' "\$*" >> "$work/tack.log"
cp "\$FAKE_CANDIDATE_LOCK" .tack/pins.lock.json
printf 'candidate' > "$work/state"
SHIM

cat > "$bin/git" << SHIM
#!/usr/bin/env bash
set -euo pipefail
if [ "\$1 \$2" = "show HEAD:.tack/pins.lock.json" ]; then
  cat "\$FAKE_HEAD_LOCK"
  exit 0
fi
echo "stub git: unsupported: \$*" >&2; exit 1
SHIM
chmod +x "$bin/nix" "$bin/tack" "$bin/git"

make_lock() { # <file> <stable-rev> <kernel-rev>
  python3 - "$1" "$2" "$3" << 'PY'
import json, sys
path, stable, kernel = sys.argv[1:4]
json.dump({
  "nixpkgs-stable": {"rev": stable},
  "nixpkgs-unstable-small-daily": {"rev": "small-1"},
  "nixpkgs-kernel-update": {"rev": kernel},
  "nixpkgs-unstable-frozen": {"rev": "frozen-1"},
}, open(path, "w"), indent=2, sort_keys=True)
PY
}

run_case() { # <name> <pinned.json> <candidate.json> <want-kernel-rev> <want-stable-rev>
  local name=$1
  local dir=$work/$name
  mkdir -p "$dir/.tack"
  printf '%s\n' "$2" > "$work/pinned"
  printf '%s\n' "$3" > "$work/candidate"
  make_lock "$work/head.lock" stable-old kernel-old
  make_lock "$work/candidate.lock" "$5" kernel-new
  cp "$work/head.lock" "$dir/.tack/pins.lock.json"
  : > "$work/tack.log"
  printf 'pinned' > "$work/state"
  (
    cd "$dir"
    PATH="$bin:$PATH" FAKE_HEAD_LOCK="$work/head.lock" \
      FAKE_CANDIDATE_LOCK="$work/candidate.lock" \
      "$here/daily-relock.sh" nixpkgs-stable nixpkgs-kernel-update \
      > "$dir/log" 2>&1
  ) || {
    bad "$name: relock failed"
    cat "$dir/log"
    return
  }
  grep -qx 'update nixpkgs-stable nixpkgs-kernel-update' "$work/tack.log" &&
    ok "$name: tack named exactly the daily pins" ||
    bad "$name: tack log is: $(cat "$work/tack.log")"
  kernel_rev=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["nixpkgs-kernel-update"]["rev"])' "$dir/.tack/pins.lock.json")
  stable_rev=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["nixpkgs-stable"]["rev"])' "$dir/.tack/pins.lock.json")
  frozen_rev=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["nixpkgs-unstable-frozen"]["rev"])' "$dir/.tack/pins.lock.json")
  [ "$kernel_rev" = "$4" ] && [ "$stable_rev" = "$5" ] && [ "$frozen_rev" = frozen-1 ] &&
    ok "$name: lock kernel=$kernel_rev stable=$stable_rev frozen=$frozen_rev" ||
    bad "$name: lock kernel=$kernel_rev stable=$stable_rev frozen=$frozen_rev"
}

run_case forward '{"asus":"7.3.5"}' '{"asus":"7.3.6"}' kernel-new stable-new
run_case unchanged '{"asus":"7.3.6"}' '{"asus":"7.3.6"}' kernel-new stable-new
run_case backwards '{"asus":"7.3.7"}' '{"asus":"7.3.6"}' kernel-old stable-new

# The workflow's structure is the commit-last guarantee: check the needs
# graph and the narrowed step order rather than trusting one job alone.
workflow=$repo/.github/workflows/daily.yml
needs_of() {
  python3 - "$workflow" "$1" << 'PY'
import re, sys
text = open(sys.argv[1]).read()
job = sys.argv[2]
m = re.search(rf"^  {job}:\n(.*?)(?=^  [A-Za-z0-9_-]+:\n|\Z)", text, re.M | re.S)
body = m.group(1) if m else ""
n = re.search(r"^\s+needs:\s*(\S+)", body, re.M)
print(n.group(1) if n else "")
PY
}
[ "$(needs_of commit)" = "build-push" ] && ok "commit needs build-push" || bad "commit job does not need build-push"
python3 - "$workflow" << 'PY' && ok "commit job has no if: override, so needs gates it" || bad "commit job overrides the needs gate"
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r"^  commit:\n(.*?)(?=^  [A-Za-z0-9_-]+:\n|\Z)", text, re.M | re.S)
sys.exit(1 if (m and re.search(r"^\s+if:", m.group(1), re.M)) else 0)
PY
# The upload action flattens a single-file artifact to its basename, so the
# downloaded lock is candidate/pins.lock.json, not candidate/.tack/...
grep -q 'cp candidate/pins.lock.json .tack/pins.lock.json' "$workflow" &&
  ok "commit copies the flattened single-file artifact" ||
  bad "commit copies the wrong candidate artifact path"

line_of() {
  grep -n -m1 -F -- "$1" "$workflow" | cut -d: -f1 || true
}
relock_at=$(line_of "name: Relock The Daily Pins")
evalcheck_at=$(line_of "name: Evaluate And Check Kernels")
decl_at=$(line_of "name: Build Declared Packages")
push_at=$(line_of "name: Push Declared Outputs To Cachix")
commit_at=$(line_of "name: Commit The Lock To Main")
if [ -n "$relock_at" ] && [ -n "$evalcheck_at" ] &&
  [ -n "$decl_at" ] && [ -n "$push_at" ] && [ -n "$commit_at" ] &&
  [ "$relock_at" -lt "$evalcheck_at" ] &&
  [ "$evalcheck_at" -lt "$decl_at" ] &&
  [ "$decl_at" -lt "$push_at" ] &&
  [ "$push_at" -lt "$commit_at" ]; then
  ok "step order is relock, evaluate and kernel checks, declared build, push, commit"
else
  bad "workflow step order changed: relock=$relock_at evalcheck=$evalcheck_at declared=$decl_at push=$push_at commit=$commit_at"
fi

grep -q 'name: Build Both Closures' "$workflow" &&
  bad "full closure build still in the workflow" || ok "no full closure build step"
grep -q -- '--dry-run' "$workflow" &&
  bad "full closure dry run still in the workflow" || ok "no full closure dry run"
grep -q '#declaredPackages' "$workflow" &&
  ok "declared build reads the declaredPackages output" || bad "declared build does not read declaredPackages"
grep -q 'nix-store --realise' "$workflow" &&
  ok "declared build realises derivations (nix build on a drv builds nothing)" || bad "declared build does not realise"
grep -q 'cachix push "$CACHE_NAME"' "$workflow" &&
  ok "push step uses cachix push" || bad "no cachix push in the workflow"
grep -q 'for drv in "${DECLARED\[@\]}"; do' "$workflow" &&
  ok "push runs once per declared derivation to keep order" ||
  bad "push does not preserve per-derivation order"
grep -q 'secrets.CACHIX_AUTH_TOKEN' "$workflow" &&
  ok "push step reads the Cachix token secret" || bad "push step lost the Cachix token"
grep -q 'name: Install Tack And Cachix' "$workflow" &&
  grep -q 'github:NixOS/nixpkgs/nixos-unstable#tack github:NixOS/nixpkgs/nixos-unstable#cachix' "$workflow" &&
  ok "workflow installs tack and cachix in one profile step" ||
  bad "Tack and Cachix install step missing or split"
grep -q 'jq -er .cacheName lib/kernel-cache.json' "$workflow" &&
  ok "workflow fails fast on missing cache constants" ||
  bad "cache constants loaded without -e"
for key in url cacheName keyName publicKey; do
  jq -e --arg k "$key" 'has($k) and (.[$k] | type == "string" and length > 0)' \
    "$repo/lib/kernel-cache.json" > /dev/null &&
    ok "cache constants contain $key" || bad "cache constants lack $key"
done
grep -q 'NIX_SECRET_KEY' "$workflow" &&
  bad "old signing key secret still in the workflow" || ok "Pages signing key secret left CI"
grep -q 'Apply Banner Versions' "$workflow" &&
  bad "banner step still in the daily workflow" || ok "banner step left the daily workflow"
grep -q 'publish-cache.yml' "$workflow" &&
  bad "publish-cache still referenced by the workflow" || ok "reusable cache deploy gone from the workflow"
grep -q 'collect-heavy.sh' "$workflow" &&
  bad "collect step still referenced by the workflow" || ok "collect step gone from the workflow"
grep -q 'publish-heavy.sh' "$workflow" &&
  bad "publish step still referenced by the workflow" || ok "publish script gone from the workflow"
grep -q 'classify-heavy' "$workflow" &&
  bad "classifier still referenced by the workflow" || ok "classifier absent from the workflow"
[ ! -f "$repo/.github/classify-heavy.sh" ] && [ ! -f "$repo/.github/test-classify-heavy.sh" ] &&
  ok "classifier and its fixtures deleted" || bad "classifier files still exist"
[ ! -f "$repo/.github/collect-heavy.sh" ] && [ ! -f "$repo/.github/publish-heavy.sh" ] &&
  ok "collector and publisher scripts deleted" || bad "collector or publisher script still exists"
[ ! -f "$repo/.github/test-collect-publish.sh" ] && [ ! -f "$repo/.github/workflows/publish-cache.yml" ] &&
  ok "publishing fixtures and reusable workflow deleted" || bad "publishing fixtures or reusable workflow still exist"

# Resource bounds: a runner that loses comms mid-build (2026-12-25) keeps
# no log at all, so the disk reclaim and the nix caps stay pinned here.
grep -q 'name: Free Runner Disk Space' "$workflow" &&
  ok "runner disk is reclaimed before the build" ||
  bad "Free Runner Disk Space step missing"
free_at=$(grep -n 'name: Free Runner Disk Space' "$workflow" | cut -d: -f1)
nix_at=$(grep -n 'name: Install Nix' "$workflow" | cut -d: -f1)
[ -n "$free_at" ] && [ -n "$nix_at" ] && [ "$free_at" -lt "$nix_at" ] &&
  ok "disk reclaim runs before Install Nix" ||
  bad "disk reclaim is not before Install Nix"
grep -Eq '^\s+max-jobs = 2$' "$workflow" &&
  ok "nix local build jobs capped at 2" ||
  bad "nix max-jobs cap missing"
grep -Eq '^\s+cores = 2$' "$workflow" &&
  ok "nix cores per job capped at 2" ||
  bad "nix cores cap missing"
python3 - "$repo/.github/workflows/check.yml" << 'PY' && ok "check workflow has no push trigger" || bad "check workflow still runs on push"
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r"^on:\n(.*?)(?=^\S|\Z)", text, re.M | re.S)
body = m.group(1) if m else ""
sys.exit(1 if re.search(r"^\s+push:", body, re.M) else 0)
PY

# The old three daily workflows are gone: one schedule owns the rotation.
for old in check-kernel-update check-banner-versions compile-kernel; do
  [ ! -f "$repo/.github/workflows/$old.yml" ] &&
    ok "$old.yml retired" || bad "$old.yml still exists"
done

exit "$fail"
