#!/usr/bin/env bash
# focus-notify.sh: focus the window a notification click refers to.
#
# Called from NotificationCenter.qml after the default action is invoked.
# Quickshell's Action.invoke() only emits ActionInvoked on D-Bus with no
# xdg-activation token (mako mints one from the click), so an app that
# re-targets an existing window (a link opening in the browser, a chat client
# activating itself) ends up urgent-or-background under niri instead of
# focused. This restores the mako behaviour: the click jumps to the app.
#
# Order: an urgent window matching the sender first, then any urgent window
# (covers a link opening in a window that is not the sender, e.g. the
# browser on another workspace), then a window whose app_id matches the
# desktop-entry hint, then appName matched against app_id. Anything else:
# do nothing rather than steal focus. Always exits 0.
#
# The window list is polled for ~3s because a cold app takes seconds to
# show its window. The any-urgent fallback runs only on the first pass so
# an unrelated urgent that appears later cannot steal the click.
set -u

entry="${1:-}"
app="${2:-}"

command -v niri >/dev/null 2>&1 || exit 0
command -v python3 >/dev/null 2>&1 || exit 0

first=1
for _ in 1 2 3 4 5 6 7 8 9 10; do
  windows="$(niri msg -j windows 2>/dev/null)" || exit 0

  id="$(printf '%s' "$windows" | python3 -c '
import json, sys
entry, app, allow_any = sys.argv[1], sys.argv[2], sys.argv[3] == "1"
try:
    wins = json.load(sys.stdin)
except Exception:
    sys.exit(0)
if not isinstance(wins, list):
    sys.exit(0)

def ts(w):
    try:
        return int(((w.get("focus_timestamp") or {}).get("secs")) or 0)
    except Exception:
        return 0

def norm(s):
    return "".join(c for c in s.lower() if c.isalnum())

cands = set()
if entry:
    base = entry.rsplit("/", 1)[-1]
    if base.lower().endswith(".desktop"):
        base = base[:-len(".desktop")]
    for c in (entry, base):
        if c:
            cands.add(c.lower())

def pick(pred):
    best = None
    for w in wins:
        if not isinstance(w, dict):
            continue
        if pred(w) and (best is None or ts(w) >= ts(best)):
            best = w
    return best

m = pick(lambda w: bool(w.get("is_urgent")) and str(w.get("app_id") or "").lower() in cands) if cands else None
if m is None and allow_any:
    m = pick(lambda w: bool(w.get("is_urgent")))
if m is None and cands:
    m = pick(lambda w: str(w.get("app_id") or "").lower() in cands)
if m is None and app:
    n = norm(app)
    if n:
        m = pick(lambda w: norm(str(w.get("app_id") or "")) == n)
if m is not None and m.get("id") is not None:
    print(m["id"])
' "$entry" "$app" "$first" 2>/dev/null)" || exit 0

  if [ -n "$id" ]; then
    niri msg action focus-window --id "$id" >/dev/null 2>&1 || true
    exit 0
  fi
  first=0
  sleep 0.3
done
exit 0
