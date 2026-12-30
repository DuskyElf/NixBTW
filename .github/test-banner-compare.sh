#!/usr/bin/env bash
# A wrong banner answer is silent, so a refusal must leave index.html
# byte-identical.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
helper=$repo/.github/banner-bump.py
index=$repo/assets/banner-source/index.html
mkdir -p "$repo/.tmp"
scratch=$(mktemp -d "$repo/.tmp/test-banner-compare.XXXXXX")
trap 'rm -rf "$scratch"; rmdir "$repo/.tmp" 2>/dev/null || true' EXIT

command -v python3 > /dev/null || {
  echo "test-banner-compare: python3 is needed" >&2
  exit 1
}
[ -f "$helper" ] || {
  echo "test-banner-compare: no $helper" >&2
  exit 1
}
[ -f "$index" ] || {
  echo "test-banner-compare: no $index" >&2
  exit 1
}

cat > "$scratch/compare.sh" << 'SH'
#!/usr/bin/env bash
set -euo pipefail
python3 .github/banner-bump.py apply \
  --html assets/banner-source/index.html --versions "${FAKE_VERSIONS-}"
SH

fail=0

# check_case <name> <flake versions json> <expected exit> <html state> [mutator]
# The html state is same or changed. A mutator mangles the fixture copy before
# the run, so "same" proves no partial edit even when the helper refused.
check_case() {
  local name=$1 versions=$2 want_rc=$3 want_html=$4
  local mutator=${5:-}
  local dir=$scratch/$name
  mkdir -p "$dir/.github" "$dir/assets/banner-source"
  cp "$helper" "$dir/.github/banner-bump.py"
  cp "$index" "$dir/assets/banner-source/index.html"
  if [ -n "$mutator" ]; then
    "$mutator" "$dir/assets/banner-source/index.html"
  fi
  cp "$dir/assets/banner-source/index.html" "$dir/index.orig"
  (
    set +e
    cd "$dir"
    FAKE_VERSIONS="$versions" \
      bash "$scratch/compare.sh" > "$dir/log" 2>&1
    echo $? > "$dir/rc"
  )

  local rc ok=1
  rc=$(cat "$dir/rc")
  [ "$rc" = "$want_rc" ] || {
    echo "FAIL $name: exit $rc, wanted $want_rc"
    ok=0
  }
  case $want_html in
    same)
      cmp -s "$dir/assets/banner-source/index.html" "$dir/index.orig" ||
        {
          echo "FAIL $name: index.html changed on a run that should not write"
          ok=0
        }
      ;;
    changed)
      cmp -s "$dir/assets/banner-source/index.html" "$dir/index.orig" &&
        {
          echo "FAIL $name: index.html did not change"
          ok=0
        }
      ;;
  esac
  if [ "$ok" = 1 ]; then echo "ok   $name"; else
    echo "--- log"
    awk '{print "    " $0}' "$dir/log"
    fail=1
  fi
}

count_of() {
  { grep -oF -- "$2" "$1" || true; } | wc -l | tr -d ' '
}

expect_count() {
  local name=$1 literal=$2 want=$3
  local file=$scratch/$name/assets/banner-source/index.html
  local got
  got=$(count_of "$file" "$literal")
  if [ "$got" = "$want" ]; then
    echo "ok   $name has $want x $literal"
  else
    echo "FAIL $name: expected $want occurrence(s) of '$literal', found $got"
    fail=1
  fi
}

mutate_aria_zsh() {
  sed -i 's/zsh 5\.9\.2\. Real logos/zsh 5.9.9. Real logos/' "$1"
  grep -qF 'zsh 5.9.9. Real logos' "$1"
}

mutate_duplicate_tmux() {
  sed -i 's|<span>tmux 3\.8</span>|<span>tmux 3.8</span><span>tmux 3.8</span>|' "$1"
  [ "$(count_of "$1" '<span>tmux 3.8</span>')" = 2 ]
}

base='{"release":"26.11","codeName":"Zokor","kernel":"7.3.11","zsh":"5.9.2","tmux":"3.8"}'

check_case none "$base" 0 same

# One value moves: both zsh copies (aria and fact) follow in the same write.
check_case zsh-only \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.11","zsh":"5.10.0","tmux":"3.8"}' \
  0 changed
expect_count zsh-only 'zsh 5.10.0' 2
expect_count zsh-only 'zsh 5.9.2' 0

check_case multiple-move \
  '{"release":"26.12","codeName":"Bokor","kernel":"7.4.1","zsh":"5.10.0","tmux":"3.9"}' \
  0 changed
expect_count multiple-move 'NixOS 26.12 (Bokor) x86_64' 1
expect_count multiple-move 'NixOS 26.12, kernel 7.4.1, zsh 5.10.0.' 1
expect_count multiple-move 'Linux 7.4.1' 1
expect_count multiple-move 'zsh 5.10.0' 2
expect_count multiple-move '<span>tmux 3.9</span>' 1
expect_count multiple-move '5.9.2' 0
expect_count multiple-move 'tmux 3.8' 0

# One bad flake answer is a broken run, not a partial bump.
check_case bad-answer 'not json' 1 same

# Disagreeing or duplicated copies in index.html are refused untouched.
check_case aria-mismatch \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.11","zsh":"5.10.0","tmux":"3.8"}' \
  1 same mutate_aria_zsh
check_case duplicate-copy \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.11","zsh":"5.9.2","tmux":"3.9"}' \
  1 same mutate_duplicate_tmux

exit "$fail"
