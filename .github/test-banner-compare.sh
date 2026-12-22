#!/usr/bin/env bash
# Exercise the compare step of check-banner-versions.yml against fake nix and
# tack.
#
#   ./.github/test-banner-compare.sh
#
# Why this exists: that step decides whether a banner bump PR is opened at all,
# and it has several outcomes (nothing moves, one value moves, the codename
# moves without the release, every value moves, the flake answer is missing a
# field or empty, and index.html has a surprising shape). Nothing runs it until
# the daily timer does, and a wrong answer there is silent: no PR written at
# all, or a partial edit that rewrites one copy and leaves the other stale. So
# the step is read back out of the YAML and run here against a copy of the real
# index.html, with fakes that model the pin flow: `tack update` writes the lock
# the fresh checkout lacks, and `nix eval` refuses to answer until that lock
# exists, then returns fixture JSON. This also catches a reshuffle of the
# workflow step or the helper that would leave the comparison reading the wrong
# values. The bump message is checked by calling banner-bump.py directly.
#
# Needs bash and python3. No network and no nix store access: every value the
# step asks nix for comes from a fixture. Scratch lives under the repo's
# gitignored .tmp/ and is removed on exit.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd)
workflow=$repo/.github/workflows/check-banner-versions.yml
helper=$repo/.github/banner-bump.py
index=$repo/assets/banner-source/index.html
mkdir -p "$repo/.tmp"
scratch=$(mktemp -d "$repo/.tmp/test-banner-compare.XXXXXX")
trap 'rm -rf "$scratch"; rmdir "$repo/.tmp" 2>/dev/null || true' EXIT
mkdir -p "$scratch/fakebin"

for tool in python3; do
  command -v "$tool" >/dev/null || {
    echo "test-banner-compare: $tool is needed" >&2
    exit 1
  }
done
[ -f "$workflow" ] || { echo "test-banner-compare: no $workflow" >&2; exit 1; }
[ -f "$helper" ] || { echo "test-banner-compare: no $helper" >&2; exit 1; }
[ -f "$index" ] || { echo "test-banner-compare: no $index" >&2; exit 1; }

# Print the `run` block of a named step, dedented, and fail if the step or its
# block is not there: the test reads the real code, it does not keep a copy.
extract() {
  python3 - "$workflow" "$1" <<'PY'
import sys

path, step = sys.argv[1], sys.argv[2]
lines = open(path).read().split("\n")

def indent_of(line):
    return len(line) - len(line.lstrip())

start = next(
    (i for i, line in enumerate(lines) if line.strip() == f"- name: {step}"), None
)
if start is None:
    raise SystemExit(f"no step named {step!r}")
step_indent = indent_of(lines[start])

# The step owns every following line that is blank or indented deeper than its
# `- name:`, so a step that lost its `run:` fails here instead of handing back
# the next step's block.
end = start + 1
while end < len(lines) and (lines[end].strip() == "" or indent_of(lines[end]) > step_indent):
    end += 1

for j in range(start, end):
    if lines[j].strip() in ("run: |", "run: >"):
        indent = indent_of(lines[j])
        body = []
        for line in lines[j + 1 : end]:
            if line.strip() == "":
                body.append("")
            elif indent_of(line) > indent:
                body.append(line[indent + 2 :])
            else:
                break
        while body and body[-1].strip() == "":
            body.pop()
        print("\n".join(body))
        break
else:
    raise SystemExit(f"step {step!r} has no run block")
PY
}

# A nix that answers the one question the step asks, and only after tack has
# written the lock the fresh checkout does not carry.
cat >"$scratch/fakebin/nix" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
if [ "${1:-}" = "eval" ]; then
  [ -f .tack/pins.lock.json ] || {
    echo "fake nix: eval ran before tack update wrote the lock" >&2
    exit 1
  }
  printf '%s\n' "${FAKE_VERSIONS-}"
  exit 0
fi
echo "fake nix: unsupported: $*" >&2
exit 1
SH

# A tack that records what was updated and writes the lock, as the real one
# does.
cat >"$scratch/fakebin/tack" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
[ "${1:-}" = "update" ] || { echo "fake tack: unsupported: $*" >&2; exit 1; }
name=${2:-all}
mkdir -p .tack
printf '{"fake":true,"update":"%s"}\n' "$name" > .tack/pins.lock.json
printf 'update %s\n' "$name" >> "${FAKE_TACK_LOG:?}"
SH

chmod +x "$scratch/fakebin/nix" "$scratch/fakebin/tack"

extract "Compare Banner Versions With Pinned Flake" >"$scratch/compare.sh"

fail=0

# check_case <name> <flake versions json> <expected exit>
#            <expected step output> <expected changes> <html state> [mutator]
# The changes file is seeded first, so "unchanged" proves the step wrote
# nothing, not that it truncated and left an empty file. Output and changes are
# compared as sorted lines, so the test does not pin the order they arrive in.
# The html state is same or changed: an error or no-op has to leave index.html
# byte-identical, and a bump has to move it. A mutator mangles the fixture copy
# before the run, then index.orig is taken from the mangled copy, so "same"
# proves the helper did not write a partial edit even when it refused.
check_case() {
  local name=$1 versions=$2 want_rc=$3 want_out=$4 want_changes=$5 want_html=$6
  local mutator=${7:-}
  local dir=$scratch/$name
  mkdir -p "$dir/.github" "$dir/assets/banner-source" "$dir/.tack"
  cp "$helper" "$dir/.github/banner-bump.py"
  cp "$index" "$dir/assets/banner-source/index.html"
  if [ -n "$mutator" ]; then
    "$mutator" "$dir/assets/banner-source/index.html"
  fi
  cp "$dir/assets/banner-source/index.html" "$dir/index.orig"
  : >"$dir/out"
  printf 'sentinel 1 2\n' >"$dir/changes"
  : >"$dir/tack.log"
  (
    set +e
    cd "$dir"
    PATH=$scratch/fakebin:$PATH \
      FAKE_VERSIONS="$versions" \
      FAKE_TACK_LOG="$dir/tack.log" \
      CHANGES="$dir/changes" GITHUB_OUTPUT="$dir/out" \
      bash "$scratch/compare.sh" >"$dir/log" 2>&1
    echo $? >"$dir/rc"
  )

  local rc out changes want ok=1
  rc=$(cat "$dir/rc")
  [ "$rc" = "$want_rc" ] || { echo "FAIL $name: exit $rc, wanted $want_rc"; ok=0; }
  out=$(sed '/^$/d' "$dir/out" | sort)
  want=$(printf '%s\n' "$want_out" | sed '/^$/d' | sort)
  [ "$out" = "$want" ] \
    || { echo "FAIL $name: step output is"; printf '%s\n' "$out" | awk '{print "    " $0}'; ok=0; }
  changes=$(sed '/^$/d' "$dir/changes" | sort)
  want=$(printf '%s\n' "$want_changes" | sed '/^$/d' | sort)
  [ "$changes" = "$want" ] \
    || { echo "FAIL $name: changes are"; printf '%s\n' "$changes" | awk '{print "    " $0}'; ok=0; }
  case $want_html in
    same)
      cmp -s "$dir/assets/banner-source/index.html" "$dir/index.orig" \
        || { echo "FAIL $name: index.html changed on a run that should not write"; ok=0; }
      ;;
    changed)
      cmp -s "$dir/assets/banner-source/index.html" "$dir/index.orig" \
        && { echo "FAIL $name: index.html did not change"; ok=0; }
      ;;
  esac
  grep -qx 'update all' "$dir/tack.log" \
    || { echo "FAIL $name: tack update (all) did not run"; ok=0; }
  if [ "$ok" = 1 ]; then echo "ok   $name"; else
    echo "--- log"; awk '{print "    " $0}' "$dir/log"; fail=1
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

base='{"release":"26.11","codeName":"Zokor","kernel":"7.3.10","zsh":"5.9.2","tmux":"3.8"}'

# Everything matches today's banner: green, no output, no changes, untouched.
check_case none "$base" 0 '' 'sentinel 1 2' same

# One value moves: both zsh copies (aria and fact) follow in the same write.
check_case zsh-only \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.10","zsh":"5.10.0","tmux":"3.8"}' \
  0 'moved=true' $'zsh\t5.9.2\t5.10.0' changed
expect_count zsh-only 'zsh 5.10.0' 2
expect_count zsh-only 'zsh 5.9.2' 0
expect_count zsh-only 'NixOS 26.11 (Zokor) x86_64' 1
expect_count zsh-only 'Linux 7.3.10' 1
expect_count zsh-only 'kernel 7.3.10' 1
expect_count zsh-only '<span>tmux 3.8</span>' 1

# Kernel alone: the Linux fact and the aria-label copy move together.
check_case kernel-only \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.4.1","zsh":"5.9.2","tmux":"3.8"}' \
  0 'moved=true' $'kernel\t7.3.10\t7.4.1' changed
expect_count kernel-only 'Linux 7.4.1' 1
expect_count kernel-only 'kernel 7.4.1, zsh 5.9.2' 1
expect_count kernel-only '7.3.10' 0
expect_count kernel-only 'zsh 5.9.2' 2

# tmux alone: only the tmux status span carries a version.
check_case tmux-only \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.10","zsh":"5.9.2","tmux":"3.9"}' \
  0 'moved=true' $'tmux\t3.8\t3.9' changed
expect_count tmux-only '<span>tmux 3.9</span>' 1
expect_count tmux-only 'tmux 3.8' 0
expect_count tmux-only 'NixOS 26.11 (Zokor) x86_64' 1

# A release and codename move: both copies of NixOS change.
check_case os-move \
  '{"release":"26.12","codeName":"Bokor","kernel":"7.3.10","zsh":"5.9.2","tmux":"3.8"}' \
  0 'moved=true' $'os\t26.11 (Zokor)\t26.12 (Bokor)' changed
expect_count os-move 'NixOS 26.12 (Bokor) x86_64' 1
expect_count os-move 'NixOS 26.12, kernel 7.3.10, zsh 5.9.2.' 1
expect_count os-move 'NixOS 26.11' 0
expect_count os-move '26.11' 0

# Only the codename moves: the fact line changes, the aria copy has no
# codename and stays as it is.
check_case codename-only \
  '{"release":"26.11","codeName":"Bokor","kernel":"7.3.10","zsh":"5.9.2","tmux":"3.8"}' \
  0 'moved=true' $'os\t26.11 (Zokor)\t26.11 (Bokor)' changed
expect_count codename-only 'NixOS 26.11 (Bokor) x86_64' 1
expect_count codename-only 'NixOS 26.11, kernel 7.3.10, zsh 5.9.2.' 1
expect_count codename-only 'Zokor' 0

# Every value moves at once: one PR names all four old and new values.
check_case multiple-move \
  '{"release":"26.12","codeName":"Bokor","kernel":"7.4.1","zsh":"5.10.0","tmux":"3.9"}' \
  0 'moved=true' \
  $'os\t26.11 (Zokor)\t26.12 (Bokor)\nkernel\t7.3.10\t7.4.1\nzsh\t5.9.2\t5.10.0\ntmux\t3.8\t3.9' \
  changed
expect_count multiple-move 'NixOS 26.12 (Bokor) x86_64' 1
expect_count multiple-move 'NixOS 26.12, kernel 7.4.1, zsh 5.10.0.' 1
expect_count multiple-move 'Linux 7.4.1' 1
expect_count multiple-move 'kernel 7.4.1, zsh 5.10.0' 1
expect_count multiple-move 'zsh 5.10.0' 2
expect_count multiple-move '<span>tmux 3.9</span>' 1
expect_count multiple-move '7.3.10' 0
expect_count multiple-move '5.9.2' 0
expect_count multiple-move '26.11' 0
expect_count multiple-move 'tmux 3.8' 0

# A broken or missing flake answer is a broken run, not a partial bump.
check_case missing-field \
  '{"release":"26.12","codeName":"Bokor","kernel":"7.4.1","zsh":"5.9.2"}' \
  1 '' 'sentinel 1 2' same
check_case empty-field \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.10","zsh":"","tmux":"3.9"}' \
  1 '' 'sentinel 1 2' same
check_case empty-answer '' 1 '' 'sentinel 1 2' same
check_case bad-json 'not json' 1 '' 'sentinel 1 2' same

# index.html whose copies disagree or carry an extra copy is refused, leaving
# the file byte-identical rather than rewriting one side.
check_case aria-mismatch \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.10","zsh":"5.10.0","tmux":"3.8"}' \
  1 '' 'sentinel 1 2' same mutate_aria_zsh
check_case duplicate-copy \
  '{"release":"26.11","codeName":"Zokor","kernel":"7.3.10","zsh":"5.9.2","tmux":"3.9"}' \
  1 '' 'sentinel 1 2' same mutate_duplicate_tmux

# The title and body name every value that moved, with its old and new value,
# and the body says the PNG still needs a manual regeneration.
title=$(python3 "$helper" message title "$scratch/zsh-only/changes")
want_title='chore(banner): bump zsh 5.9.2 -> 5.10.0'
if [ "$title" = "$want_title" ]; then
  echo "ok   title"
else
  echo "FAIL title: $title"
  fail=1
fi

title=$(python3 "$helper" message title "$scratch/multiple-move/changes")
want_title='chore(banner): bump NixOS 26.11 (Zokor) -> 26.12 (Bokor), kernel 7.3.10 -> 7.4.1, zsh 5.9.2 -> 5.10.0, tmux 3.8 -> 3.9'
if [ "$title" = "$want_title" ]; then
  echo "ok   title with every value"
else
  echo "FAIL title with every value: $title"
  fail=1
fi

body=$(python3 "$helper" message body "$scratch/zsh-only/changes")
if printf '%s\n' "$body" | grep -qxF -- 'The pinned flake moved the version the banner shows:'; then
  echo "ok   body opener with one mover"
else
  echo "FAIL body opener with one mover"
  printf '%s\n' "$body" | awk '{print "    " $0}'
  fail=1
fi

body=$(python3 "$helper" message body "$scratch/multiple-move/changes")
if printf '%s\n' "$body" | grep -qxF -- 'The pinned flake moved the versions the banner shows:'; then
  echo "ok   body opener with all movers"
else
  echo "FAIL body opener with all movers"
  printf '%s\n' "$body" | awk '{print "    " $0}'
  fail=1
fi

for bullet in \
  '- NixOS: 26.11 (Zokor) -> 26.12 (Bokor)' \
  '- kernel: 7.3.10 -> 7.4.1' \
  '- zsh: 5.9.2 -> 5.10.0' \
  '- tmux: 3.8 -> 3.9'; do
  if printf '%s\n' "$body" | grep -qxF -- "$bullet"; then
    echo "ok   body has $bullet"
  else
    echo "FAIL body lacks: $bullet"
    printf '%s\n' "$body" | awk '{print "    " $0}'
    fail=1
  fi
done

for line in \
  'This updates every copy of the moved strings in' \
  '    ./shoot.sh index.html stills/varT-1280x640.png 1280 640' \
  'Nothing lands on main by itself: merging the PR is the manual gate.'; do
  if printf '%s\n' "$body" | grep -qxF -- "$line"; then
    echo "ok   body keeps: $line"
  else
    echo "FAIL body lost: $line"
    fail=1
  fi
done

# The message helper's own refusals: an empty changes file, an unknown mode, a
# line with an unknown key.
empty=$scratch/no-changes
: >"$empty"
badkey=$scratch/bad-key-changes
printf 'bogus\t1\t2\n' >"$badkey"
check_refusal() {
  local name=$1
  shift
  if "$@" >/dev/null 2>&1; then
    echo "FAIL $name: the script accepted it"
    fail=1
  else
    echo "ok   $name"
  fi
}
check_refusal "empty changes are refused" \
  python3 "$helper" message title "$empty"
check_refusal "an unknown mode is refused" \
  python3 "$helper" message subject "$scratch/zsh-only/changes"
check_refusal "a line with an unknown key is refused" \
  python3 "$helper" message body "$badkey"

exit "$fail"
