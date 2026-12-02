#!/usr/bin/env bash
# test-daily-update: deterministic checks for apps/daily-update/daily-update.sh.
#
# The script runs in a fake tree. Its three sibling scripts (T3 Code pin,
# hm-switch, projects) are stubs that check the environment they are handed and
# record their call, and tack, nix-collect-garbage, git, sudo, curl, systemctl,
# notify-send, sleep and readlink are shims first in PATH. The sleep shim does nothing, so the 60-probe
# network loop is free, and the collection shim refuses to run once the marker
# exists, which is what proves the collection comes first. The sudo shim checks
# that only the helper path the unit passes is ever asked for, and never runs a
# real rebuild. Nothing here touches the real wrapper, store, network, sudo, or
# notification daemon.
#
# Cases:
#   1. happy path      pull, submodules, tack update, T3 pin, system switch,
#                      home switch, lock copy and commit, devshell pin,
#                      collection
#   2. network wait    two failed probes, then an answer: the run proceeds
#   3. no network      sixty failed probes: critical notify, no pull, no tack
#                      call, the collection still runs, exit 1
#   4. rebase conflict critical notify, the rebase is aborted, the update and
#                      both switches still run, exit 1
#   5. fetch fails     critical notify, the pull never starts, the settled tree
#                      is still updated and switched, exit 1
#   6. up to date      no pull, no rebase, the rest of the run unchanged
#   7. work in progress a rebase is already running: no pull, no abort, no
#                      switch, the collection still runs, exit 1
#   8. autostash       the pull exits 0 but leaves unmerged paths: no submodule
#                      update, no switch, critical notify, exit 1
#   9. submodules      fail to follow: no update, no switch, exit 1
#  10. no lock written  tack succeeds but leaves no lock: the copy fails, the
#                      run reports it, the collection still runs, exit 1
#  11. pin update fails tack update fails: no T3 pin, no switch, collection
#                      still runs, exit 1
#  12. T3 pin          fails: the run carries on to the system switch
#  13. system switch   fails: critical notify, no home switch, no commit,
#                      collection still runs, exit 1
#  14. home switch     fails: critical notify, no commit, collection still runs,
#                      exit 1
#  15. lock unchanged  the copy still happens, nothing is committed
#  16. collection      fails: critical notify, marker still written, exit 1
#  17. devshell pin    fails: the collection still runs
#  18. commit fails    critical notify, collection still runs, exit 1
#  19. arguments       the marker and helper paths the unit passes are the two
#                      that get used
#  20. no wrapper      no deploy-system/flake.nix: the update half is skipped,
#                      the pin and the collection still run, exit 1
#  21. earlier conflicts unmerged paths survive into a later run: the pre-pull
#                      probe stops the update half, the collection still runs
#  22. killed mid-run  SIGTERM during the pull: the exit trap asks for the root
#                      collection anyway
#  23. flags off       --no-t3/--no-devshells/--no-collect: the pin, the devshell
#                      pin, the collection and the marker are all skipped
#  24. full flags      the unit's whole command line, including a custom home
#                      switch path and a shorter pin list
#  25. bad option      an unknown option exits 2 before touching anything
#  26. empty pins      --pins "" exits 2 instead of updating every pin
#  27. switch collides the system switch fails with the generation already
#                      moved (a hand run won the race): the run switches again
#                      and carries on to home instead of reporting a failure
#  28. switch fails twice the retry runs and fails too: reported, home skipped
#  29. self update     the pull rewrites this script: the run hands over to the
#                      new copy as a child, whose new line runs, and finishes
#                      there. Last, because it rewrites the copy under test.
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
mkdir -p "$tree/apps/daily-update" "$tree/apps/home-switch" "$tree/pkgs/t3code" \
  "$tree/deploy-system" "$bin" "$home"
cp -- "$script" "$tree/apps/daily-update/daily-update.sh"
under_test=$tree/apps/daily-update/daily-update.sh
# The wrapper has to look like a flake, or the script treats the update half as
# unavailable; case 20 removes this file.
: >"$tree/deploy-system/flake.nix"
marker=$home/.local/state/daily-update/gc-request
switch_helper=$work/nixos-switch.sh
gitdir=$work/gitdir

# Siblings the script drives. Each checks what the script passes it, records
# the call, then obeys its switch.
cat >"$tree/pkgs/t3code/update.sh" <<'STUB'
#!/usr/bin/env bash
[ "${DOTFILES:-}" = "$T_TREE" ] || { echo "bad DOTFILES=${DOTFILES:-}" >&2; exit 4; }
printf 't3code\n' >> "$T_CALLS"
exit "${T_T3CODE:-0}"
STUB
cat >"$tree/apps/home-switch/hm-switch.sh" <<'STUB'
#!/usr/bin/env bash
[ "${NIX_CONFIG:-}" = "cores = 2" ] || { echo "bad NIX_CONFIG=${NIX_CONFIG:-}" >&2; exit 4; }
printf 'switch\n' >> "$T_CALLS"
exit "${T_SWITCH:-0}"
STUB
cat >"$tree/apps/daily-update/projects.sh" <<'STUB'
#!/usr/bin/env bash
printf 'projects %s\n' "$*" >> "$T_CALLS"
exit "${T_PIN:-0}"
STUB
chmod +x "$tree/pkgs/t3code/update.sh" "$tree/apps/home-switch/hm-switch.sh" \
  "$tree/apps/daily-update/projects.sh"

cat >"$bin/tack" <<'SHIM'
#!/usr/bin/env bash
set -euo pipefail
[ "${1:-}" = update ] || { echo "bad tack arguments: $*" >&2; exit 4; }
shift
[ "$#" -gt 0 ] || { echo "tack update with no pins" >&2; exit 4; }
# The pins are the checkout's, so the update has to run there; the lock it
# writes is what the wrapper copy comes from.
[ "$PWD" = "$T_TREE" ] || {
  echo "tack update ran in $PWD, wanted $T_TREE" >&2
  exit 4
}
[ "$*" = "$T_PINS" ] || {
  echo "tack update $*, wanted $T_PINS" >&2
  exit 4
}
# The script hands tack a gh token when gh has one, and nothing when it does not.
[ "${GH_TOKEN:-}" = "${T_GH_TOKEN:-}" ] || {
  echo "tack saw GH_TOKEN=${GH_TOKEN:-unset}, wanted ${T_GH_TOKEN:-unset}" >&2
  exit 4
}
printf 'tack update %s\n' "$*" >> "$T_CALLS"
if [ "${T_TACK_NO_LOCK:-0}" = 0 ]; then
  mkdir -p -- "$T_TREE/.tack"
  printf '{"rev": "%s"}\n' "${T_TACK_REV:-moving}" >"$T_TREE/.tack/pins.lock.json"
fi
exit "${T_TACK:-0}"
SHIM
# A gh that answers like a logged-out account unless the case sets a token, so
# both branches of the script's token handoff are exercised.
cat >"$bin/gh" <<'SHIM'
#!/usr/bin/env bash
[ "${1:-}" = "auth" ] && [ "${2:-}" = "token" ] || exit 4
[ -n "${T_GH_TOKEN:-}" ] || exit 1
printf '%s\n' "$T_GH_TOKEN"
SHIM
cat >"$bin/nix-collect-garbage" <<'SHIM'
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
cat >"$bin/sudo" <<'SHIM'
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
cat >"$bin/git" <<'SHIM'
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
  "$T_DEPLOY")
    case "${args[0]}" in
      add)
        [ "${args[1]:-}" = pins.lock.json ] || { echo "bad add: $*" >&2; exit 4; }
        printf 'git add\n' >> "$T_CALLS"
        ;;
      diff)
        case " ${args[*]} " in
          *" --cached "*" pins.lock.json "*) ;;
          *) echo "bad diff: $*" >&2; exit 4 ;;
        esac
        printf 'git diff\n' >> "$T_CALLS"
        if [ "${T_LOCK_CHANGED:-0}" = 1 ]; then exit 1; else exit 0; fi
        ;;
      commit)
        case " ${args[*]} " in
          *" --no-gpg-sign "*) ;;
          *) echo "commit without --no-gpg-sign: $*" >&2; exit 4 ;;
        esac
        case " ${args[*]} " in
          *" -- pins.lock.json "*) ;;
          *) echo "commit without the pins.lock.json pathspec: $*" >&2; exit 4 ;;
        esac
        msg=
        for ((i = 0; i < ${#args[@]}; i++)); do
          [ "${args[i]}" = "-m" ] && msg=${args[i + 1]}
        done
        [ "$msg" = "chore: private auto-update" ] || {
          echo "bad commit message: ${msg:-none}" >&2
          exit 4
        }
        printf 'git commit\n' >> "$T_CALLS"
        exit "${T_COMMIT:-0}"
        ;;
      *) echo "unexpected git call on the wrapper: $*" >&2; exit 4 ;;
    esac
    ;;
  *) echo "git -C $repo, neither tree nor wrapper" >&2; exit 4 ;;
esac
SHIM
cat >"$bin/curl" <<'SHIM'
#!/usr/bin/env bash
set -euo pipefail
n=$(cat "$T_CURL_COUNT" 2>/dev/null || echo 0)
n=$((n + 1))
printf '%s\n' "$n" > "$T_CURL_COUNT"
if [ "$n" -le "${T_CURL_FAILS:-0}" ]; then exit 7; fi
exit 0
SHIM
cat >"$bin/sleep" <<'SHIM'
#!/bin/sh
exit 0
SHIM
cat >"$bin/systemctl" <<'SHIM'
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
cat >"$bin/notify-send" <<'SHIM'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$T_NOTIFY"
SHIM
# The switch cases fake the system generation the script compares across a
# failed switch. The match is deliberately literal: any other call, including
# the readlink that finds the script, goes to the real tool.
T_REAL_READLINK=$(command -v readlink)
export T_REAL_READLINK
cat >"$bin/readlink" <<'SHIM'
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
export T_TREE="$tree" T_DEPLOY="$tree/deploy-system" T_MARKER="$marker"
export T_SCRIPT="$under_test" T_PULL_APPLIED="$work/pull-applied"
export T_UNMERGED="$work/unmerged" T_GITDIR="$gitdir" T_HEAD=$'abc1234\n'
export T_SWITCH_HELPER="$switch_helper" T_CALLS="$work/calls" T_NOTIFY="$work/notify"
export T_ACTIVE_STATES="$work/active-states" T_ACTIVE_CALLS="$work/active-calls"
export T_CURL_COUNT="$work/curl-count"
# The laptop's dailyUpdate.pins, which is what a hand run's default has to be.
laptop_pins="nixpkgs nixpkgs-unstable-small zen-browser nixpkgs-fast-release"
export T_PINS="$laptop_pins"

reset() {
  : >"$T_CALLS"
  : >"$T_NOTIFY"
  rm -f "$T_CURL_COUNT" "$T_PULL_APPLIED" "$T_UNMERGED"
  rm -rf "$home/.local/state" "$gitdir" "$tree/.tack"
  rm -f "$tree/deploy-system/pins.lock.json"
  mkdir -p "$home" "$gitdir"
  export T_TACK=0 T_T3CODE=0 T_SWITCH=0 T_SYSTEM_SWITCH=0 T_PIN=0 T_GC=0
  export T_COMMIT=0 T_FETCH=0 T_SUBMODULE=0 T_TACK_NO_LOCK=0 T_PULL=1 T_SELF_UPDATE=0
  export T_CURL_FAILS=0 T_LOCK_CHANGED=1 T_CURRENT_SYSTEM="$work/current-system"
  # A fake generation, so a case never reads the real one and a real switch
  # happening next to a test run cannot make a failure case take the retry.
  printf 'gen-current\n' >"$T_CURRENT_SYSTEM"
  rm -f "$T_CURRENT_SYSTEM.second" "$T_CURRENT_SYSTEM.moved"
  : >"$T_ACTIVE_STATES"
  : >"$T_ACTIVE_CALLS"
  export T_PINS="$laptop_pins"
}

run() {
  rc=0
  "$under_test" "${1:-$marker}" "${2:-$switch_helper}" >"$work/out" 2>&1 || rc=$?
}

# The raw argument list, for the cases that exercise the script's own parsing.
run_with() {
  rc=0
  "$under_test" "$@" >"$work/out" 2>&1 || rc=$?
}

calls() { cat -- "$T_CALLS" 2>/dev/null || true; }
probes() { cat -- "$T_CURL_COUNT" 2>/dev/null || echo 0; }

expect_calls() {
  [ "$(calls)" = "$1" ] ||
    fail "calls were
$(calls)
wanted
$1"
}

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

# The lines a run produces around the two switches. Cases that fail earlier or
# later take a prefix or a subset.
pull_full="git fetch
git merge-base
git pull
git rev-list"
settled="$pull_full
git submodule update"
up_to_system="$settled
tack update $laptop_pins
t3code
sudo switch"
home_calls="switch
git add
git diff
git commit"
tail_calls="projects pin
nix-collect-garbage"

case="1 happy path"
reset
run
expect_status 0
expect_calls "$up_to_system
$home_calls
$tail_calls"
expect_notified "Update successful"
expect_marker
cmp -s -- "$tree/.tack/pins.lock.json" "$tree/deploy-system/pins.lock.json" ||
  fail "the wrapper copy does not match the checkout lock"
ok "pull, submodules, tack update, pin, both switches, lock copy and commit, collection, marker"

case="2 network wait"
reset
export T_CURL_FAILS=2
run
expect_status 0
[ "$(probes)" = 3 ] || fail "probed $(probes) times, wanted 3"
expect_calls "$up_to_system
$home_calls
$tail_calls"
ok "waited through two failed probes"

case="3 no network"
reset
export T_CURL_FAILS=100
run
expect_status 1
expect_calls "$tail_calls"
expect_notified "No network after 10 minutes"
expect_marker
[ "$(probes)" = 60 ] || fail "probed $(probes) times, wanted 60"
ok "gave up after 60 probes, skipped the update, still collected"

case="4 rebase conflict"
reset
export T_PULL=conflict
run
expect_status 1
expect_calls "git fetch
git merge-base
git pull
git rebase abort
git submodule update
tack update $laptop_pins
t3code
sudo switch
$home_calls
$tail_calls"
expect_notified "Could not pull the merged changes"
expect_marker
ok "aborted its own rebase, notified, and carried on with the tree it had"

case="5 fetch fails"
reset
export T_FETCH=1
run
expect_status 1
expect_calls "git fetch
git submodule update
tack update $laptop_pins
t3code
sudo switch
$home_calls
$tail_calls"
expect_notified "Could not pull the merged changes"
ok "skipped the pull and still updated and switched the tree it had"

case="6 up to date"
reset
export T_PULL=0
run
expect_status 0
expect_calls "git fetch
git merge-base
git submodule update
tack update $laptop_pins
t3code
sudo switch
$home_calls
$tail_calls"
expect_notified "Update successful"
ok "no pull, no rebase, the rest of the run unchanged"

case="7 work in progress"
reset
: >"$gitdir/rebase-merge"
run
expect_status 1
expect_calls "$tail_calls"
expect_notified "A rebase or merge is in progress"
expect_marker
ok "left the human's rebase alone and skipped the switches"

case="8 autostash conflict"
reset
export T_PULL=stash
run
expect_status 1
expect_calls "git fetch
git merge-base
git pull
$tail_calls"
expect_notified "autostash conflicts with local edits"
expect_marker
ok "stopped after the pull, kept the stash, switched nothing"

case="9 submodules fail"
reset
export T_SUBMODULE=1
run
expect_status 1
expect_calls "$pull_full
git submodule update
$tail_calls"
expect_notified "Could not update the submodule checkouts"
expect_marker
ok "no update, no switch"

case="10 no lock written"
reset
export T_TACK_NO_LOCK=1
run
expect_status 1
expect_calls "$up_to_system
switch
$tail_calls"
expect_output "no .tack/pins.lock.json to copy into the wrapper"
expect_notified "did not commit"
[ ! -e "$tree/deploy-system/pins.lock.json" ] || fail "copied a lock that was not there"
expect_marker
ok "failed the copy instead of copying garbage, still collected"

case="11 pin update fails"
reset
export T_TACK=1
run
expect_status 1
expect_calls "$settled
tack update $laptop_pins
$tail_calls"
expect_notified "Failed to update pins"
expect_not_notified "Update successful"
expect_marker
ok "skipped the T3 pin and both switches, still collected"

case="12 T3 pin fails"
reset
export T_T3CODE=1
run
expect_status 0
expect_calls "$up_to_system
$home_calls
$tail_calls"
expect_notified "Update successful"
ok "carried on to the system switch with the previous pin"

case="13 system switch fails"
reset
export T_SYSTEM_SWITCH=1
run
expect_status 1
expect_calls "$up_to_system
$tail_calls"
expect_notified "Failed to switch the system"
expect_not_notified "Update successful"
expect_marker
ok "skipped home-manager and the commit, still pinned and collected"

case="14 home switch fails"
reset
export T_SWITCH=1
run
expect_status 1
expect_calls "$up_to_system
switch
$tail_calls"
expect_notified "Failed to switch configuration"
expect_not_notified "Update successful"
expect_marker
ok "skipped the commit but still pinned and collected"

case="15 lock unchanged"
reset
export T_LOCK_CHANGED=0
run
expect_status 0
expect_calls "$up_to_system
switch
git add
git diff
$tail_calls"
expect_notified "Update successful"
cmp -s -- "$tree/.tack/pins.lock.json" "$tree/deploy-system/pins.lock.json" ||
  fail "an unchanged lock was not copied into the wrapper"
ok "copied the lock but left the commit out"

case="16 collection fails"
reset
export T_GC=1
run
expect_status 1
expect_calls "$up_to_system
$home_calls
$tail_calls"
expect_notified "Store collection failed"
expect_marker
ok "reported the failure and still asked for the root half"

case="17 devshell pin fails"
reset
export T_PIN=1
run
expect_status 0
expect_calls "$up_to_system
$home_calls
$tail_calls"
expect_notified "Update successful"
ok "collected anyway"

case="18 commit fails"
reset
export T_COMMIT=1
run
expect_status 1
expect_calls "$up_to_system
$home_calls
$tail_calls"
expect_notified "did not commit"
expect_not_notified "Update successful"
expect_marker
ok "reported the lock and still collected"

case="19 marker argument"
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

case="20 no deploy wrapper flake"
reset
mv "$tree/deploy-system/flake.nix" "$work/flake.nix.gone"
run
mv "$work/flake.nix.gone" "$tree/deploy-system/flake.nix"
expect_status 1
expect_calls "$tail_calls"
expect_notified "No deploy wrapper"
expect_not_notified "Failed to update pins"
expect_marker
ok "skipped the update half, still pinned and collected"

case="21 earlier conflicts"
reset
export T_PULL=0
: >"$T_UNMERGED"
run
expect_status 1
expect_calls "$tail_calls"
expect_notified "Unmerged paths from an earlier pull"
expect_marker
ok "stopped before the pull and the switches, still collected"

case="22 killed mid-run"
reset
export T_PULL=term
run
expect_status 143
expect_calls "git fetch
git merge-base
git pull"
expect_marker
ok "the exit trap asked for the root collection anyway"

case="23 flags off"
reset
run_with "$marker" "$switch_helper" --no-t3 --no-devshells --no-collect
expect_status 0
expect_calls "$settled
tack update $laptop_pins
sudo switch
$home_calls"
expect_notified "Update successful"
expect_no_marker
ok "skipped the T3 pin, the devshell pin, the collection and the marker"

case="24 full flags"
reset
other_switch=$work/other-switch.sh
cat >"$other_switch" <<'STUB'
#!/usr/bin/env bash
[ "${NIX_CONFIG:-}" = "cores = 2" ] || { echo "bad NIX_CONFIG=${NIX_CONFIG:-}" >&2; exit 4; }
printf 'other switch\n' >> "$T_CALLS"
STUB
chmod +x "$other_switch"
export T_PINS="nixpkgs neovimBTW"
run_with "$marker" "$switch_helper" \
  --home-switch "$other_switch" \
  --t3 --devshells --collect \
  --pins "nixpkgs neovimBTW"
export T_PINS="$laptop_pins"
expect_status 0
expect_calls "$settled
tack update nixpkgs neovimBTW
t3code
sudo switch
other switch
git add
git diff
git commit
projects pin
nix-collect-garbage"
expect_notified "Update successful"
expect_marker
ok "ran the unit's whole command line, with its own switch and pin list"

case="25 bad option"
reset
run_with --bogus
expect_status 2
expect_calls ""
expect_no_marker
expect_output "unknown option"
ok "refused the option before touching anything"

case="26 empty pins"
reset
run_with "$marker" "$switch_helper" --pins ""
expect_status 2
expect_calls ""
expect_no_marker
expect_output "at least one pin"
ok "refused an empty pin list instead of updating every pin"

# Last on purpose: the pull rewrites the copy of the script under test, so every
# case after this one would run the modified file.
case="27 system switch collides"
reset
export T_SYSTEM_SWITCH=collide
printf 'gen-before\n' >"$work/current-system"
printf 'gen-after\n' >"$work/current-system.second"
# A foreign activation that is still running: the wait has to sample it until it
# leaves before the generation is read.
printf 'activating\nactivating\n' >"$T_ACTIVE_STATES"
run
expect_status 0
expect_calls "$up_to_system
sudo switch
$home_calls
$tail_calls"
expect_output "the system generation moved during a failed switch"
expect_notified "Update successful"
expect_not_notified "Failed to switch the system"
expect_marker
[ "$(wc -l <"$T_ACTIVE_CALLS")" -eq 3 ] || fail "waited on $(
  wc -l <"$T_ACTIVE_CALLS"
) unit states, wanted 3"
ok "waited out the foreign activation, then switched again and switched home"

case="28 system switch collides and fails again"
reset
export T_SYSTEM_SWITCH=collide-fail
printf 'gen-before\n' >"$work/current-system"
printf 'gen-after\n' >"$work/current-system.second"
run
expect_status 1
expect_calls "$up_to_system
sudo switch
$tail_calls"
expect_output "the system generation moved during a failed switch"
expect_notified "Failed to switch the system"
expect_not_notified "Update successful"
expect_marker
ok "reported the second failure and skipped home, still pinned and collected"

case="29 self update"
reset
export T_SELF_UPDATE=1
run
expect_status 0
expect_calls "$pull_full
git fetch
git merge-base
git submodule update
tack update $laptop_pins
t3code
sudo switch
$home_calls
$tail_calls
new copy"
expect_output "handing over to the new copy"
expect_marker
ok "reran the copy the pull wrote, whose new line ran, and finished there"

case="30 gh token"
reset
export T_GH_TOKEN=ghs_testtoken
run
expect_status 0
grep -qx 'tack update '"$laptop_pins" "$T_CALLS" ||
  fail "the token case never reached tack"
unset T_GH_TOKEN
ok "handed the gh token to tack, and nothing when gh was logged out"

echo "all cases passed"
