#!/usr/bin/env bash
# Exercise apps/multi-scrobbler/seed-secrets.sh against a fake HOME.
#
#     apps/multi-scrobbler/test-multi-scrobbler.sh
#
# The seed only reads its two arguments and writes under the given path, so a
# temporary directory covers each branch: a missing file is created from the
# template with 0600, an existing file is left byte-identical, and a rerun
# changes nothing. A final grep proves the template itself carries no filled
# credentials, so nothing secret can reach the store through the activation.
set -euo pipefail

repo=$(cd -- "$(dirname -- "$0")/../.." && pwd)
seed=$repo/apps/multi-scrobbler/seed-secrets.sh
template=$repo/apps/multi-scrobbler/secrets.env.example
work=$repo/.tmp/multi-scrobbler-test
secrets_file=$work/home/.config/multi-scrobbler/secrets.env

fails=0
check() {
  local name=$1
  shift
  if "$@"; then
    echo "ok   $name"
  else
    echo "FAIL $name"
    fails=$((fails + 1))
  fi
}

cleanup() { rm -rf "$work"; }
trap cleanup EXIT
cleanup
mkdir -p "$work"

check "a missing file is seeded" "$seed" "$secrets_file" "$template"
check "the seed matches the template" cmp "$secrets_file" "$template"
check "the seed is owner-only" test "$(stat -c %a "$secrets_file")" = 600

cp "$secrets_file" "$work/once"
printf 'TEALFM_ID=teal\nTEALFM_IDENTIFIER=me.bsky.social\nTEALFM_APP_PW=xxxx\n' > "$secrets_file"
check "a filled-in file is kept" "$seed" "$secrets_file" "$template"
check "the filled-in file stayed byte-identical" cmp "$secrets_file" <(printf 'TEALFM_ID=teal\nTEALFM_IDENTIFIER=me.bsky.social\nTEALFM_APP_PW=xxxx\n')
check "a rerun changes nothing" "$seed" "$work/once" "$template"
check "the rerun stayed byte-identical" cmp "$work/once" "$template"

check "the template sets the webscrobbler source id" grep -qx 'WS_ID=webscrobbler' "$template"
check "the template sets the teal.fm client id" grep -qx 'TEALFM_ID=teal' "$template"
check "the template leaves native YTM polling off" grep -qx 'YTM_ENABLE=false' "$template"
for var in TEALFM_IDENTIFIER TEALFM_APP_PW YTM_COOKIE WS_WHITELIST; do
  check "the template leaves $var empty" grep -qx "#$var=\|$var=" "$template"
done

if [ "$fails" -ne 0 ]; then
  echo
  echo "$fails failed"
  exit 1
fi
echo
echo "all multi-scrobbler checks passed"
