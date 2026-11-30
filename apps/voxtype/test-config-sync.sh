#!/usr/bin/env bash
# test-config-sync: deterministic checks for apps/voxtype/config-sync.py.
#
# The script is driven against a real template and a real vocabulary file in a
# temp dir; no daemon, no systemd, no store. TOML output is parsed back with
# tomllib, so escaping is checked by the same parser the daemon uses.
#
# Cases:
#   1. first render        prompt built from terms, other keys untouched
#   2. same input          reports unchanged and leaves the file alone
#   3. list removed        output changes back to the prefix-only prompt
#   4. bad template        fails loudly instead of writing a stale config
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
script=$here/config-sync.py
mkdir -p "$here/../../.tmp"
work=$(mktemp -d "$here/../../.tmp/voxtype-config-sync.XXXXXX")
trap 'rm -rf "$work"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

ok() { echo "ok: $*"; }

[ -f "$script" ] || fail "$script is missing"

template=$work/template.toml
vocabulary=$work/vocabulary.txt
output=$work/config.toml
prefix='System context: '

cat > "$template" <<'TOML'
engine = "whisper"

[whisper]
language = "en"
initial_prompt = "seed"
threads = 16
TOML

# Blank lines, leading/trailing space, internal runs, a case-insensitive
# duplicate, and characters TOML must escape.
cat > "$vocabulary" <<'VOCAB'
NixOS
nixpkgs

  heartbeat.md
a "quoted" term\path
Heartbeat.MD
pi   coding agent
VOCAB

run_sync() {
    python3 "$script" \
        --template "$template" \
        --vocabulary "$vocabulary" \
        --output "$output" \
        --prefix "$prefix" \
        --unit voxtype.service \
        --no-restart
}

# Case 1: terms are deduplicated, whitespace collapsed, prompt escaped.
[ "$(run_sync)" = changed ] || fail "first render did not report changed"
python3 - "$output" "$prefix" <<'PY' || fail "first render content is wrong"
import sys
import tomllib

with open(sys.argv[1], "rb") as handle:
    config = tomllib.load(handle)

expected = sys.argv[2] + (
    'NixOS, nixpkgs, heartbeat.md, a "quoted" term\\path, pi coding agent'
)
actual = config["whisper"]["initial_prompt"]
assert actual == expected, f"prompt: {actual!r} != {expected!r}"
assert config["engine"] == "whisper"
assert config["whisper"]["language"] == "en"
assert config["whisper"]["threads"] == 16
PY
ok "terms rendered, escaped, deduplicated"

# Case 2: identical input rewrites nothing.
before=$(stat -c '%i.%y' "$output")
[ "$(run_sync)" = unchanged ] || fail "second render did not report unchanged"
[ "$(stat -c '%i.%y' "$output")" = "$before" ] || fail "unchanged render rewrote the file"
ok "unchanged list writes nothing"

# Case 3: emptying the list keeps a valid config with the bare prefix.
: > "$vocabulary"
[ "$(run_sync)" = changed ] || fail "empty list did not report changed"
python3 - "$output" "$prefix" <<'PY' || fail "empty list prompt is wrong"
import sys
import tomllib

with open(sys.argv[1], "rb") as handle:
    config = tomllib.load(handle)
assert config["whisper"]["initial_prompt"] == sys.argv[2], config["whisper"]
PY
ok "empty list becomes the prefix alone"

# Case 4: a template without the key is an error, not a silent no-op.
printf 'engine = "whisper"\n[whisper]\nthreads = 16\n' > "$template"
if run_sync > /dev/null 2>&1; then
    fail "template without initial_prompt did not fail"
fi
ok "missing initial_prompt fails loudly"
