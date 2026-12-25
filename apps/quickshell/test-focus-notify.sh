#!/usr/bin/env bash
# Fake niri first in PATH with canned window JSON and a no-op sleep; never touches the real compositor.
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
cat > "$work/bin/niri" << 'EOF'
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

write_json() { printf '%s\n' "$1" > "$json"; }

case=urgent-browser
write_json '[{"id":10,"title":"Chat","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}},{"id":20,"title":"Link target","app_id":"zen-beta","workspace_id":3,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":90,"nanos":0}}]'
reset
"$script" "chat" "Chat"
[ "$(cat -- "$focused")" = "20" ] || fail "focused [$(cat -- "$focused")], want 20"
ok "urgent browser focused"

case=urgent-sender
write_json '[{"id":10,"title":"Chat","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":80,"nanos":0}},{"id":20,"title":"Link target","app_id":"zen-beta","workspace_id":3,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":90,"nanos":0}}]'
reset
"$script" "chat" "Chat"
[ "$(cat -- "$focused")" = "10" ] || fail "focused [$(cat -- "$focused")], want 10"
ok "urgent sender preferred"

case=sender-match-newest
write_json '[{"id":10,"title":"Chat old","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":70,"nanos":0}},{"id":11,"title":"Chat new","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}},{"id":20,"title":"Browser","app_id":"zen-beta","workspace_id":3,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":90,"nanos":0}}]'
reset
"$script" "chat" "Chat"
[ "$(cat -- "$focused")" = "11" ] || fail "focused [$(cat -- "$focused")], want 11"
ok "newest sender window focused"

case=entry-normalisation
write_json '[{"id":10,"title":"Chat","app_id":"org.example.chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]'
reset
"$script" "Org.Example.Chat.desktop" "Chat"
[ "$(cat -- "$focused")" = "10" ] || fail "spelling: focused [$(cat -- "$focused")], want 10"
reset
"$script" "/usr/share/applications/org.example.Chat.desktop" "Chat"
[ "$(cat -- "$focused")" = "10" ] || fail "path: focused [$(cat -- "$focused")], want 10"
write_json '[{"id":2,"title":"foot","app_id":"foot","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]'
reset
"$script" "" "Foot"
[ "$(cat -- "$focused")" = "2" ] || fail "appName fallback: focused [$(cat -- "$focused")], want 2"
ok "entry spelling, entry path and appName fallback all normalise to a match"

case=cold-start
write_json '[{"id":10,"title":"Chat","app_id":"chat","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]'
reset
: > "$CALLS"
NIRI_DELAYED=1
"$script" "chat" "Chat"
NIRI_DELAYED=0
[ "$(cat -- "$focused")" = "10" ] || fail "focused [$(cat -- "$focused")], want 10"
ok "late window still focused"

case=no-steal-late-urgent
echo "[]" > "$json"
cat > "$work/late.json" << 'EOF'
[{"id":2,"title":"foot","app_id":"foot","workspace_id":1,"is_focused":false,"is_urgent":true,"focus_timestamp":{"secs":100,"nanos":0}}]
EOF
reset
: > "$CALLS"
NIRI_LATE=1 NIRI_JSON_LATE="$work/late.json"
"$script" "nosuch" "No Such" || fail "exit $?, want 0"
NIRI_LATE=0
[ -s "$focused" ] && fail "stole focus to [$(cat -- "$focused")]"
ok "late unrelated urgent not focused"

case=nothing-to-focus
for variant in no-match no-niri empty garbage; do
  case="nothing-to-focus: $variant"
  reset
  case "$variant" in
    no-match)
      write_json '[{"id":2,"title":"foot","app_id":"foot","workspace_id":1,"is_focused":false,"is_urgent":false,"focus_timestamp":{"secs":100,"nanos":0}}]'
      "$script" "no.such.App" "No Such App" || fail "exit $?, want 0"
      ;;
    no-niri)
      mv "$work/bin/niri" "$work/niri.bak"
      "$script" "chat" "Chat" || fail "exit $?, want 0 without niri"
      mv "$work/niri.bak" "$work/bin/niri"
      ;;
    empty)
      echo "[]" > "$json"
      "$script" "" "" || fail "exit $?, want 0 on empty input"
      ;;
    garbage)
      echo "not json{{{[" > "$json"
      "$script" "chat" "Chat" || fail "exit $?, want 0 on garbage JSON"
      ;;
  esac
  [ -s "$focused" ] && fail "unexpected focus call [$(cat -- "$focused")]"
  ok "nothing focused, exit 0"
done

echo "all focus-notify cases passed"
