#!/usr/bin/env bash
# Rehearse daily-relock.sh against stubbed nix, tack and git, and pin the
# workflow's job order: publish needs build-publish, commit needs publish,
# so the lock commit cannot land before the cache deploys and verifies.
#
# Cases: a forward kernel move stands; a backwards candidate holds the
# kernel pin at its locked rev in the candidate lock while the other pins
# still move; the named pin list reaches tack exactly, kernel pin included.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$here/.." && pwd)
mkdir -p "$repo/.tmp"
work=$(mktemp -d "$repo/.tmp/test-daily-workflow.XXXXXX")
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
# graph rather than trusting step order inside one job.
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
[ "$(needs_of publish)" = "build-publish" ] && ok "publish needs build-publish" || bad "publish job does not need build-publish"
python3 - "$workflow" << 'PY' && ok "publish job has no if: override, so needs gates it" || bad "publish job overrides the needs gate"
import re, sys
text = open(sys.argv[1]).read()
m = re.search(r"^  publish:\n(.*?)(?=^  [A-Za-z0-9_-]+:\n|\Z)", text, re.M | re.S)
sys.exit(1 if (m and re.search(r"^\s+if:", m.group(1), re.M)) else 0)
PY
[ "$(needs_of commit)" = "publish" ] && ok "commit needs publish" || bad "commit job does not need publish"
grep -q 'uses: ./.github/workflows/publish-cache.yml' "$workflow" &&
  ok "publish calls the reusable cache deploy" || bad "publish job lost its cache deploy call"

# Publish by declaration: full instantiation first, declared builds only,
# and no classifier anywhere in the gate.
inst_at=$(grep -n 'name: Instantiate Both Closures' "$workflow" | cut -d: -f1)
decl_at=$(grep -n 'name: Build Declared Packages' "$workflow" | cut -d: -f1)
[ -n "$inst_at" ] && [ -n "$decl_at" ] && [ "$inst_at" -lt "$decl_at" ] &&
  ok "instantiation precedes declared builds" || bad "instantiation is not before declared builds"
grep -q 'name: Build Both Closures' "$workflow" &&
  bad "full closure build still in the workflow" || ok "no full closure build step"
grep -q '#declaredPackages' "$workflow" &&
  ok "declared build reads the declaredPackages output" || bad "declared build does not read declaredPackages"
grep -q 'nix-store --realise' "$workflow" &&
  ok "declared build realises derivations (nix build on a drv builds nothing)" || bad "declared build does not realise"
grep -q 'collect-heavy.sh "$RUNNER_TEMP/declared-drvs" "$RUNNER_TEMP/root-drvs"' "$workflow" &&
  ok "collect takes declared and root derivations" || bad "collect step arguments changed"
grep -q 'classify-heavy' "$workflow" &&
  bad "classifier still referenced by the workflow" || ok "classifier absent from the workflow"
[ ! -f "$repo/.github/classify-heavy.sh" ] && [ ! -f "$repo/.github/test-classify-heavy.sh" ] &&
  ok "classifier and its fixtures deleted" || bad "classifier files still exist"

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

# The old three daily workflows are gone: one schedule owns the rotation.
for old in check-kernel-update check-banner-versions compile-kernel; do
  [ ! -f "$repo/.github/workflows/$old.yml" ] &&
    ok "$old.yml retired" || bad "$old.yml still exists"
done

exit "$fail"
