#!/usr/bin/env bash
# Headless Chromium proof screenshots for varT-varQ-fixedlogo.
# PROOF LABEL: headless Chromium screenshots, DISTINCT from interactive Ardia
# browser access. Throwaway profile under _tmp/, deleted after each run; never
# touches owner browser profiles, cookies or logins.
#
# Usage: ./shoot.sh <page.html> <out.png> <width> <height> [query]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAGE="$1"
OUT="$2"
WIDTH="${3:-1280}"
HEIGHT="${4:-640}"
QUERY="${5:-}"
mkdir -p "$HERE/_tmp" "$(dirname "$OUT")"
if [ -n "$QUERY" ]; then
  URL="file://$HERE/$PAGE?$QUERY"
else
  URL="file://$HERE/$PAGE"
fi
CHROME="${CHROME_PATH:-$(command -v chromium || command -v chromium-browser || command -v google-chrome || true)}"
[ -n "$CHROME" ] || {
  echo "No Chromium found. Set CHROME_PATH." >&2
  exit 1
}
PROFILE="$(mktemp -d "$HERE/_tmp/chromium.XXXXXX")"
LOG="$HERE/_tmp/chromium-log.XXXXXX"
cleanup() { rm -rf "$PROFILE" "$LOG"; }
trap cleanup EXIT
export FONTCONFIG_FILE="$HERE/fonts.conf"
export XDG_CACHE_HOME="$PROFILE/cache"
mkdir -p "$XDG_CACHE_HOME" "$HERE/_tmp/fontcache"
if ! "$CHROME" \
  --headless=new --no-sandbox --disable-gpu --hide-scrollbars \
  --no-first-run --no-default-browser-check --disable-extensions --disable-sync \
  --disable-background-networking --force-device-scale-factor=1 \
  --window-size="${WIDTH},${HEIGHT}" --virtual-time-budget=3000 \
  --user-data-dir="$PROFILE" --screenshot="$OUT" "$URL" 2> "$LOG"; then
  cat "$LOG" >&2
  exit 1
fi
META="${OUT%.png}.proof.txt"
{
  echo "proof: headless Chromium screenshot (NOT interactive Ardia browser access)"
  echo "tool: $CHROME"
  echo "url: $URL"
  echo "viewport: ${WIDTH}x${HEIGHT} at scale 1"
  echo "captured: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "profile: throwaway temp dir under _tmp, deleted after run; no owner profile, cookies or logins touched"
  echo "out: $OUT"
} > "$META"
echo "PROOF (headless Chromium, not Ardia): $OUT (${WIDTH}x${HEIGHT})"
