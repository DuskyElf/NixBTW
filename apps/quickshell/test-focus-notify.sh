#!/usr/bin/env bash
# test-focus-notify: deterministic checks for apps/quickshell/focus-notify.sh.
#
# The script runs against a fake `niri` first in PATH: `msg -j windows`
# serves a canned window list per case, `msg action focus-window --id`
# records the focused id, and anything else fails. `sleep` is a no-op shim
# so the ~3s poll loop runs instantly; when NIRI_DELAYED=1 the first window
# query returns empty to simulate a cold-starting app. Real python3/tr are
# used; nothing touches the compositor.
#
# Cases:
#   1. urgent browser   link re-targets a browser that is not the sender:
#                       the urgent window is focused
#   2. urgent sender    sender urgent too: the sender wins over other urgents
#   3. sender match     nothing urgent: desktop-entry match is focused
#   4. entry spelling   "Org.Example.Chat.desktop" matches app_id
#                       "org.example.chat"
#   5. app fallback     empty entry: appName "Foot" matches app_id "foot"
#   6. no match         nothing matches: no focus call, exit 0
#   7. no niri          niri missing: exit 0, no crash
#   8. empty            empty args and window list: exit 0, no focus call
#   9. cold start       window appears after the first poll: still focused
#  10. garbage          malformed window JSON: exit 0, no focus call
#  11. no steal         unrelated urgent appears after the first pass:
#                       not focused
#  12. entry path       full "/usr/share/applications/....desktop" path
#                       matches app_id
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
script=$here/focus-notify.sh
repo=$(cd -- "$here/../.." && pwd)
mkdir -p -- "$repo/.tmp"
work=$(mktemp -d "$repo/.tmp/test-focus-notify.XXXXXX")
trap 'rm -rf "$work"' EXIT

case=setup
fail() {
  echo "FAIL ($case): $*" >&2
  exit 1
}
ok() { echo "ok ($case): $*"; }

[ -x "$script" ] || fail "$script is missing or not executable"

mkdir -p "$work/bin"
json=$work/windows.json
focused=$work/focused
: > "$focused"

# Fake niri: serve $NIRI_JSON for window queries, record focus calls.
cat > "$work/bin/niri" <<'EOF'
#!/usr/bin/env bash
if [ "${1:-}" = "msg" ] && [ "${2:-}" = "-j" ] && [ "${3:-}" = "windows" ]; then
  if [ "${NIRI_DELAYED:-0}" = "1" ] || [ "${NIRI_LATE:-0}" = "1" ]; then
    n=$(cat -- "$CALLS" 2>/dev/null || echo 0)
    n=$((n + 1))
    printf '%s' "$n" > "$CALLS"
    if [ "$n" -lt 2 ]; then
      if [ "${NIRI_LATE:-0}" = "1" ]; then
        cat -- "$NIRI_JSON"
      else
        echo "[]"
      fi
      exit 0
    fi
    if [ "${NIRI_LATE:-0}" = "1" ]; then
      cat -- "$NIRI_JSON_LATE"
      exit 0
    fi
  fi
  cat -- "$NIRI_JSON"
  exit 0
fi
if [ "${1:-}" = "msg" ] && [ "${2:-}" = "action" ] && [ "${3:-}" = "focus-window" ] && [ "${4:-}" = "--id" ]; then
  printf '%s\n' "${5:-}" >> "$FOCUSED"
  exit 0
fi
echo "unexpected niri call: $*" >&2
exit 99
EOF
chmod +x "$work/bin/niri"

# No-op sleep so the poll loop runs instantly.
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/bin/sleep"
chmod +x "$work/bin/sleep"

# Hermetic PATH: the fakes plus symlinks to the exact tools used, so the
# test can never reach a real niri (or anything else) elsewhere.
mkdir -p "$work/sysbin"
for t in bash python3 mkdir mktemp rm mv cat chmod; do
  ln -sf -- "$(command -v "$t")" "$work/sysbin/$t"
done

export PATH="$work/bin:$work/sysbin" NIRI_JSON="$json" FOCUSED="$focused" CALLS="$work/calls" NIRI_DELAYED=0 NIRI_LATE=0 NIRI_JSON_LATE=""

reset() { : > "$focused"; }

case=1-urgent-browser
cat > "$json" <<'EOF'
[{"id":10,"title":"Chat","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}},{"id":20,"title":"Link target","app_id":"zen-beta","workspace_id":3,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":90,"nanos":0}}]
EOF
reset
"$script" "chat" "Chat"
[ "$(cat -- "$focused")" = "20" ] || fail "focused [$(cat -- "$focused")], want 20"
ok "urgent browser focused"

case=2-urgent-sender
cat > "$json" <<'EOF'
[{"id":10,"title":"Chat","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":80,"nanos":0}},{"id":20,"title":"Link target","app_id":"zen-beta","workspace_id":3,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":90,"nanos":0}}]
EOF
reset
"$script" "chat" "Chat"
[ "$(cat -- "$focused")" = "10" ] || fail "focused [$(cat -- "$focused")], want 10"
ok "urgent sender preferred"

case=3-sender-match
cat > "$json" <<'EOF'
[{"id":10,"title":"Chat old","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":70,"nanos":0}},{"id":11,"title":"Chat new","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}},{"id":20,"title":"Browser","app_id":"zen-beta","workspace_id":3,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":90,"nanos":0}}]
EOF
reset
"$script" "chat" "Chat"
[ "$(cat -- "$focused")" = "11" ] || fail "focused [$(cat -- "$focused")], want 11"
ok "newest sender window focused"

case=4-entry-spelling
cat > "$json" <<'EOF'
[{"id":10,"title":"Chat","app_id":"org.example.chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
"$script" "Org.Example.Chat.desktop" "Chat"
[ "$(cat -- "$focused")" = "10" ] || fail "focused [$(cat -- "$focused")], want 10"
ok "desktop-entry spelling normalized"

case=5-app-fallback
cat > "$json" <<'EOF'
[{"id":2,"title":"foot","app_id":"foot","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
"$script" "" "Foot"
[ "$(cat -- "$focused")" = "2" ] || fail "focused [$(cat -- "$focused")], want 2"
ok "appName fallback matched"

case=6-no-match
cat > "$json" <<'EOF'
[{"id":2,"title":"foot","app_id":"foot","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
"$script" "no.such.App" "No Such App"
[ -s "$focused" ] && fail "unexpected focus call [$(cat -- "$focused")]"
ok "no match focuses nothing"

case=7-no-niri
mv "$work/bin/niri" "$work/niri.bak"
"$script" "chat" "Chat" || fail "exit $?, want 0 without niri"
mv "$work/niri.bak" "$work/bin/niri"
ok "missing niri exits 0"

case=8-empty
echo "[]" > "$json"
reset
"$script" "" "" || fail "exit $?, want 0 on empty input"
[ -s "$focused" ] && fail "unexpected focus call [$(cat -- "$focused")]"
ok "empty input focuses nothing"

case=9-cold-start
cat > "$json" <<'EOF'
[{"id":10,"title":"Chat","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
: > "$CALLS"
NIRI_DELAYED=1
"$script" "chat" "Chat"
NIRI_DELAYED=0
[ "$(cat -- "$focused")" = "10" ] || fail "focused [$(cat -- "$focused")], want 10"
ok "late window still focused"

case=10-garbage
echo "not json{{{[" > "$json"
reset
"$script" "chat" "Chat" || fail "exit $?, want 0 on garbage JSON"
[ -s "$focused" ] && fail "unexpected focus call [$(cat -- "$focused")]"
ok "garbage JSON focuses nothing"

case=11-no-steal
echo "[]" > "$json"
cat > "$work/late.json" <<'EOF'
[{"id":2,"title":"foot","app_id":"foot","workspace_id":1,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
: > "$CALLS"
NIRI_LATE=1 NIRI_JSON_LATE="$work/late.json"
"$script" "nosuch" "No Such" || fail "exit $?, want 0"
NIRI_LATE=0
[ -s "$focused" ] && fail "stole focus to [$(cat -- "$focused")]"
ok "late unrelated urgent not focused"

case=12-entry-path
cat > "$json" <<'EOF'
[{"id":10,"title":"Chat","app_id":"org.example.chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
"$script" "/usr/share/applications/org.example.Chat.desktop" "Chat"
[ "$(cat -- "$focused")" = "10" ] || fail "focused [$(cat -- "$focused")], want 10"
ok "full desktop-entry path normalized"

echo "all focus-notify cases passed"
