#!/usr/bin/env bash
# Fakes first in PATH (git, sudo, curl, stubs); sleep is a no-op, so no real store, network, sudo or notifications.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
script=$here/daily-update.sh
repo=$(cd -- "$here/../.." && pwd)
mkdir -p -- "$repo/.tmp"
work=$(mktemp -d "$repo/.tmp/test-daily-update.XXXXXX")
trap 'rm -rf "$work"' EXIT

case=setup
fail() {
  echo "FAIL ($case): $*" >&2
  exit 1
}

ok() { echo "ok ($case): $*"; }

if [ ! -x "$script" ]; then
  fail "$script is missing or not executable"
fi

tree=$work/dotfiles
bin=$work/bin
home=$work/home
mkdir -p "$tree/apps/daily-update" "$tree/apps/home-switch" "$bin" "$home"
cp -- "$script" "$tree/apps/daily-update/daily-update.sh"
under_test=$tree/apps/daily-update/daily-update.sh
marker=$home/.local/state/daily-update/gc-request
switch_helper=$work/nixos-switch.sh
gitdir=$work/gitdir

# Siblings the script drives. Each checks what the script passes it, records
# the call, then obeys its switch.
cat > "$tree/apps/home-switch/hm-switch.sh" << 'STUB'
#!/usr/bin/env bash
[ "${NIX_CONFIG:-}" = "cores = 2" ] || { echo "bad NIX_CONFIG=${NIX_CONFIG:-}" >&2; exit 4; }
printf 'switch\n' >> "$T_CALLS"
if [ "${T_SWITCH:-0}" = fail-once ]; then
  # Succeeds on the second call: the one-time network drop after the system
  # switch, which the retry exists for.
  if [ -e "$T_CALLS.fail-once-done" ]; then exit 0; fi
  : > "$T_CALLS.fail-once-done"
  exit 1
fi
exit "${T_SWITCH:-0}"
STUB
cat > "$tree/apps/daily-update/projects.sh" << 'STUB'
#!/usr/bin/env bash
printf 'projects %s\n' "$*" >> "$T_CALLS"
exit "${T_PIN:-0}"
STUB
chmod +x "$tree/apps/home-switch/hm-switch.sh" \
  "$tree/apps/daily-update/projects.sh"

cat > "$bin/tack" << 'SHIM'
#!/usr/bin/env bash
# Tripwire: the laptop run is apply-only and must never re-lock a pin.
printf 'tack called: %s\n' "$*" >> "$T_CALLS"
echo "tack must not run in the laptop daily update" >&2
exit 4
SHIM
cat > "$bin/nix-collect-garbage" << 'SHIM'
#!/usr/bin/env bash
set -euo pipefail
[ "$*" = "--delete-older-than 2d" ] || {
  echo "bad collection arguments: $*" >&2
  exit 4
}
[ ! -e "$T_MARKER" ] || {
  echo "marker existed before the collection ran" >&2
  exit 4
}
printf 'nix-collect-garbage\n' >> "$T_CALLS"
exit "${T_GC:-0}"
SHIM
cat > "$bin/sudo" << 'SHIM'
#!/usr/bin/env bash
set -euo pipefail
# Only the helper path the unit passes, always non-interactive, never another
# argument: a prompt in a timer would hang until the unit's timeout.
[ "$#" -eq 2 ] || { echo "sudo with $# arguments: $*" >&2; exit 4; }
[ "$1" = "-n" ] || { echo "sudo without -n: $*" >&2; exit 4; }
[ "$2" = "$T_SWITCH_HELPER" ] || {
  echo "sudo asked for $2, wanted $T_SWITCH_HELPER" >&2
  exit 4
}
printf 'sudo switch\n' >> "$T_CALLS"
case "${T_SYSTEM_SWITCH:-0}" in
  0) exit 0 ;;
  1) exit 1 ;;
  collide)
    # The first attempt loses the race to switch-to-configuration's fixed
    # transient unit name after the activation applied; the second one runs
    # against the generation that is now current.
    if [ -e "$T_CURRENT_SYSTEM.moved" ]; then
      exit 0
    fi
    : >"$T_CURRENT_SYSTEM.moved"
    cp -- "$T_CURRENT_SYSTEM.second" "$T_CURRENT_SYSTEM"
    exit 1
    ;;
  collide-fail)
    # Same collision, but the retry fails too: the run must report a failure.
    if [ -e "$T_CURRENT_SYSTEM.moved" ]; then
      exit 1
    fi
    : >"$T_CURRENT_SYSTEM.moved"
    cp -- "$T_CURRENT_SYSTEM.second" "$T_CURRENT_SYSTEM"
    exit 1
    ;;
  *)
    echo "bad T_SYSTEM_SWITCH=${T_SYSTEM_SWITCH}" >&2
    exit 4
    ;;
esac
SHIM
cat > "$bin/git" << 'SHIM'
#!/usr/bin/env bash
set -euo pipefail
args=("$@")
[ "${args[0]:-}" = "-C" ] || { echo "git without -C: $*" >&2; exit 4; }
repo=${args[1]:-}
args=("${args[@]:2}")

case "$repo" in
  "$T_TREE")
    case "${args[0]}" in
      rev-parse)
        case "${args[1]:-}" in
          HEAD) printf '%s\n' "$T_HEAD" ;;
          --absolute-git-dir) printf '%s\n' "$T_GITDIR" ;;
          *) echo "odd rev-parse: $*" >&2; exit 4 ;;
        esac
        ;;
      fetch)
        case " ${args[*]} " in
          *" origin "*) ;;
          *) echo "fetch without origin: $*" >&2; exit 4 ;;
        esac
        printf 'git fetch\n' >> "$T_CALLS"
        exit "${T_FETCH:-0}"
        ;;
      merge-base)
        case " ${args[*]} " in
          *" --is-ancestor origin/main HEAD "*) ;;
          *) echo "odd merge-base: $*" >&2; exit 4 ;;
        esac
        printf 'git merge-base\n' >> "$T_CALLS"
        # The first answer after a pull is "already contained", which is what
        # the rerun of a self-updating script sees.
        if [ "${T_PULL:-0}" = 0 ] || [ -e "$T_PULL_APPLIED" ]; then exit 0; fi
        exit 1
        ;;
      pull)
        case " ${args[*]} " in
          *" --rebase "*) ;;
          *) echo "pull without --rebase: $*" >&2; exit 4 ;;
        esac
        case " ${args[*]} " in
          *" --autostash "*) ;;
          *) echo "pull without --autostash: $*" >&2; exit 4 ;;
        esac
        case " ${args[*]} " in
          *" origin main "*) ;;
          *) echo "pull from the wrong branch: $*" >&2; exit 4 ;;
        esac
        printf 'git pull\n' >> "$T_CALLS"
        if [ "${T_PULL:-0}" = term ]; then
          # A switch can kill the run through the unit's cgroup. The marker
          # must survive it.
          : >"$T_PULL_APPLIED"
          kill -TERM "$PPID"
          exit 0
        fi
        if [ "${T_PULL:-0}" = conflict ]; then exit 1; fi
        if [ "${T_PULL:-0}" = stash ]; then : >"$T_UNMERGED"; fi
        : >"$T_PULL_APPLIED"
        if [ "${T_SELF_UPDATE:-0}" = 1 ]; then
          # A line before the script's exit, so the new copy does something a
          # comment after the exit could not.
          sed -i '$i printf "new copy\n" >> "$T_CALLS"' "$T_SCRIPT"
        fi
        exit 0
        ;;
      rev-list)
        case " ${args[*]} " in
          *" --count "*"..origin/main "*) ;;
          *) echo "odd rev-list: $*" >&2; exit 4 ;;
        esac
        printf 'git rev-list\n' >> "$T_CALLS"
        printf '2\n'
        ;;
      diff)
        case " ${args[*]} " in
          *" --name-only "*) ;;
          *) echo "diff without --name-only: $*" >&2; exit 4 ;;
        esac
        case " ${args[*]} " in
          *" --diff-filter=U "*) ;;
          *) echo "diff without --diff-filter=U: $*" >&2; exit 4 ;;
        esac
        # Not recorded: this probe runs after every successful pull, and the
        # cases prove it by what they do next.
        [ ! -e "$T_UNMERGED" ] || echo f
        ;;
      rebase)
        [ "${args[1]:-}" = --abort ] || { echo "odd rebase: $*" >&2; exit 4; }
        printf 'git rebase abort\n' >> "$T_CALLS"
        ;;
      submodule)
        case " ${args[*]} " in
          *" update --init --recursive "*) ;;
          *) echo "odd submodule: $*" >&2; exit 4 ;;
        esac
        printf 'git submodule update\n' >> "$T_CALLS"
        exit "${T_SUBMODULE:-0}"
        ;;
      *) echo "unexpected git call on the tree: $*" >&2; exit 4 ;;
    esac
    ;;
  *) echo "git -C $repo, not the tree" >&2; exit 4 ;;
esac
SHIM
cat > "$bin/curl" << 'SHIM'
#!/usr/bin/env bash
set -euo pipefail
n=$(cat "$T_CURL_COUNT" 2>/dev/null || echo 0)
n=$((n + 1))
printf '%s\n' "$n" > "$T_CURL_COUNT"
if [ "$n" -le "${T_CURL_FAILS:-0}" ]; then exit 7; fi
exit 0
SHIM
cat > "$bin/sleep" << 'SHIM'
#!/bin/sh
exit 0
SHIM
cat > "$bin/systemctl" << 'SHIM'
#!/usr/bin/env bash
set -euo pipefail
# The script waits for a foreign activation to leave before it compares
# generations, and reads the state one call at a time from T_ACTIVE_STATES,
# defaulting to inactive. Every call is recorded, so a case can prove the wait
# was consulted.
[ "$1" = "show" ] && [ "$2" = "-p" ] && [ "$3" = "ActiveState" ] && [ "$4" = "--value" ] ||
  { echo "bad systemctl arguments: $*" >&2; exit 4; }
if [ -s "$T_ACTIVE_STATES" ]; then
  state=$(head -n1 "$T_ACTIVE_STATES")
  sed -i 1d "$T_ACTIVE_STATES"
else
  state=inactive
fi
printf '%s\n' "$state"
printf '%s\n' "$state" >> "$T_ACTIVE_CALLS"
exit 0
SHIM
cat > "$bin/notify-send" << 'SHIM'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$T_NOTIFY"
SHIM
# The switch cases fake the system generation the script compares across a
# failed switch. The match is deliberately literal: any other call, including
# the readlink that finds the script, goes to the real tool.
T_REAL_READLINK=$(command -v readlink)
export T_REAL_READLINK
cat > "$bin/readlink" << 'SHIM'
#!/usr/bin/env bash
set -euo pipefail
if [ -n "${T_CURRENT_SYSTEM:-}" ] && [ "$*" = "-f /run/current-system" ]; then
  cat -- "$T_CURRENT_SYSTEM"
  exit 0
fi
exec "$T_REAL_READLINK" "$@"
SHIM
chmod +x "$bin"/*

export PATH="$bin:$PATH"
# The unit passes the marker path; a hand run falls back to $HOME, so the fake
# home keeps the real state dir and the real marker untouched.
export HOME="$home"
export T_TREE="$tree" T_MARKER="$marker"
export T_SCRIPT="$under_test" T_PULL_APPLIED="$work/pull-applied"
export T_UNMERGED="$work/unmerged" T_GITDIR="$gitdir" T_HEAD=$'abc1234\n'
export T_SWITCH_HELPER="$switch_helper" T_CALLS="$work/calls" T_NOTIFY="$work/notify"
export T_ACTIVE_STATES="$work/active-states" T_ACTIVE_CALLS="$work/active-calls"
export T_CURL_COUNT="$work/curl-count"
# Apply-only: no pin list reaches the script any more. CI moves the pins.

reset() {
  : > "$T_CALLS"
  : > "$T_NOTIFY"
  rm -f "$T_CURL_COUNT" "$T_PULL_APPLIED" "$T_UNMERGED" "$T_CALLS.fail-once-done"
  rm -rf "$home/.local/state" "$gitdir"
  mkdir -p "$home" "$gitdir"
  export T_SWITCH=0 T_SYSTEM_SWITCH=0 T_PIN=0 T_GC=0
  export T_FETCH=0 T_SUBMODULE=0 T_PULL=1 T_SELF_UPDATE=0
  export T_CURL_FAILS=0 T_CURRENT_SYSTEM="$work/current-system"
  # A fake generation, so a case never reads the real one and a real switch
  # happening next to a test run cannot make a failure case take the retry.
  printf 'gen-current\n' > "$T_CURRENT_SYSTEM"
  rm -f "$T_CURRENT_SYSTEM.second" "$T_CURRENT_SYSTEM.moved"
  : > "$T_ACTIVE_STATES"
  : > "$T_ACTIVE_CALLS"
}

run() {
  rc=0
  "$under_test" "${1:-$marker}" "${2:-$switch_helper}" > "$work/out" 2>&1 || rc=$?
}

# The raw argument list, for the cases that exercise the script's own parsing.
run_with() {
  rc=0
  "$under_test" "$@" > "$work/out" 2>&1 || rc=$?
}

calls() { cat -- "$T_CALLS" 2> /dev/null || true; }
expect_status() {
  [ "$rc" -eq "$1" ] || fail "exit $rc, wanted $1; output:
$(cat -- "$work/out")"
}

expect_notified() {
  grep -qF -- "$1" "$T_NOTIFY" ||
    fail "no notification matching '$1'; got:
$(cat -- "$T_NOTIFY")"
}

expect_not_notified() {
  ! grep -qF -- "$1" "$T_NOTIFY" ||
    fail "unexpected notification matching '$1'; got:
$(cat -- "$T_NOTIFY")"
}

expect_output() {
  grep -qF -- "$1" "$work/out" || fail "no output matching '$1'; got:
$(cat -- "$work/out")"
}

expect_marker() {
  [ -s "$marker" ] || fail "marker not written"
  grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T' "$marker" ||
    fail "marker does not hold a date: $(cat -- "$marker")"
}

expect_no_marker() { [ ! -e "$marker" ] || fail "marker written"; }

case="happy path"
reset
run
expect_status 0
expect_notified "Update successful"
expect_marker
grep -qx 'sudo switch' "$T_CALLS" || fail "system switch never ran"
grep -qx 'switch' "$T_CALLS" || fail "home switch never ran"
ok "both switches ran, notified success, marker written; tack tripwire never fired"

case="no network"
reset
export T_CURL_FAILS=100
run
expect_status 1
expect_notified "No network after 10 minutes"
expect_marker
! grep -qx 'git pull' "$T_CALLS" || fail "pulled despite no network"
ok "critical notify, no pull, collection still asked (marker written)"

case="work in progress"
reset
: > "$gitdir/rebase-merge"
run
expect_status 1
expect_notified "A rebase or merge is in progress"
expect_marker
! grep -qx 'sudo switch' "$T_CALLS" || fail "switched during a human rebase"
ok "left the human's rebase alone and skipped the switches"

case="pull outcomes"
for variant in conflict fetch up-to-date; do
  case="pull outcomes: $variant"
  reset
  case "$variant" in
    conflict) export T_PULL=conflict ;;
    fetch) export T_FETCH=1 ;;
    up-to-date) export T_PULL=0 ;;
  esac
  run
  case "$variant" in
    conflict)
      expect_status 1
      expect_notified "Could not pull the merged changes"
      grep -qx 'git rebase abort' "$T_CALLS" || fail "own rebase was not aborted"
      ;;
    fetch)
      expect_status 1
      expect_notified "Could not pull the merged changes"
      ! grep -qx 'git pull' "$T_CALLS" || fail "pull started after a failed fetch"
      ;;
    up-to-date)
      expect_status 0
      expect_notified "Update successful"
      ! grep -qx 'git pull' "$T_CALLS" || fail "pulled when already up to date"
      ;;
  esac
  expect_marker
  ok "settled tree still switched and collected"
done

case="unmerged paths"
for variant in autostash earlier; do
  case="unmerged paths: $variant"
  reset
  if [ "$variant" = autostash ]; then
    export T_PULL=stash
    note="autostash conflicts with local edits"
  else
    export T_PULL=0
    : > "$T_UNMERGED"
    note="Unmerged paths from an earlier pull"
  fi
  run
  expect_status 1
  expect_notified "$note"
  expect_marker
  ! grep -qx 'sudo switch' "$T_CALLS" || fail "switched with unmerged paths"
  ok "stopped before the switches, collection still asked"
done

case="failure propagation"
for variant in system home collection pin; do
  case="failure propagation: $variant"
  reset
  case "$variant" in
    system) export T_SYSTEM_SWITCH=1 ;;
    home) export T_SWITCH=1 ;;
    collection) export T_GC=1 ;;
    pin) export T_PIN=1 ;;
  esac
  run
  expect_marker
  case "$variant" in
    system)
      expect_status 1
      expect_notified "Failed to switch the system"
      expect_not_notified "Update successful"
      ! grep -qx 'switch' "$T_CALLS" || fail "home switch ran after the system switch failed"
      ;;
    home)
      expect_status 1
      expect_notified "Failed to switch configuration"
      expect_not_notified "Update successful"
      ;;
    collection)
      expect_status 1
      expect_notified "Store collection failed"
      ;;
    pin)
      expect_status 0
      expect_notified "Update successful"
      ;;
  esac
  ok "failure reported, marker still written"
done

case="home switch retries once"
reset
export T_SWITCH=fail-once
run
expect_status 0
expect_notified "Update successful"
expect_output "waiting for the network and trying once more"
expect_marker
[ "$(grep -cx 'switch' "$T_CALLS")" -eq 2 ] || fail "home switch did not run exactly twice"
ok "a drop during the first home attempt is retried"

case="system switch collides"
for variant in collide collide-fail; do
  case="system switch collides: $variant"
  reset
  export T_SYSTEM_SWITCH=$variant
  printf 'gen-before\n' > "$work/current-system"
  printf 'gen-after\n' > "$work/current-system.second"
  if [ "$variant" = collide ]; then
    printf 'activating\nactivating\n' > "$T_ACTIVE_STATES"
  fi
  run
  expect_output "the system generation moved during a failed switch"
  expect_marker
  if [ "$variant" = collide ]; then
    expect_status 0
    expect_notified "Update successful"
    expect_not_notified "Failed to switch the system"
    grep -qx 'switch' "$T_CALLS" || fail "home switch skipped after the retry"
    [ "$(wc -l < "$T_ACTIVE_CALLS")" -eq 3 ] || fail "did not wait out the foreign activation"
  else
    expect_status 1
    expect_notified "Failed to switch the system"
    expect_not_notified "Update successful"
  fi
  ok "retry outcome reported correctly"
done

case="killed mid-run"
reset
export T_PULL=term
run
expect_status 143
expect_marker
ok "SIGTERM during the pull still wrote the collection marker"

case="argument parsing"
case="argument parsing: flags off"
reset
run_with "$marker" "$switch_helper" --no-devshells --no-collect
expect_status 0
expect_notified "Update successful"
expect_no_marker
! grep -qx 'nix-collect-garbage' "$T_CALLS" || fail "collection ran despite --no-collect"
! grep -q '^projects' "$T_CALLS" || fail "devshell pin ran despite --no-devshells"
ok "skipped the devshell pin, the collection and the marker"

case="argument parsing: full flags"
reset
other_switch=$work/other-switch.sh
cat > "$other_switch" << 'STUB'
#!/usr/bin/env bash
[ "${NIX_CONFIG:-}" = "cores = 2" ] || { echo "bad NIX_CONFIG=${NIX_CONFIG:-}" >&2; exit 4; }
printf 'other switch\n' >> "$T_CALLS"
STUB
chmod +x "$other_switch"
run_with "$marker" "$switch_helper" \
  --home-switch "$other_switch" \
  --devshells --collect
expect_status 0
expect_notified "Update successful"
expect_marker
grep -qx 'other switch' "$T_CALLS" || fail "the custom home switch never ran"
ok "ran the unit's whole command line, with its own switch"

case="argument parsing: bad option"
reset
run_with --bogus
expect_status 2
expect_no_marker
expect_output "unknown option"
[ ! -s "$T_CALLS" ] || fail "touched something before refusing the option"
ok "refused the option before touching anything"

case="argument parsing: marker argument"
reset
alt=$work/alt-marker
alt_switch=$work/alt-switch.sh
export T_SWITCH_HELPER="$alt_switch"
run "$alt" "$alt_switch"
export T_SWITCH_HELPER="$switch_helper"
expect_status 0
[ -s "$alt" ] || fail "the argument was not used as the marker"
[ ! -e "$marker" ] || fail "the fallback was used despite the argument"
ok "honoured the marker and helper paths the unit passes"

echo "all cases passed"
