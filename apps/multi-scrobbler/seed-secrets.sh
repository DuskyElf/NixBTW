#!/usr/bin/env bash
# Seed multi-scrobbler's env file from the template: create it with 0600 when
# absent, leave a filled-in file exactly alone.
#
#     apps/multi-scrobbler/seed-secrets.sh SECRETS_FILE TEMPLATE
#
# Used by the home-manager activation (with the real paths) and by
# test-multi-scrobbler.sh (with a fake HOME).
set -euo pipefail

secrets_file=${1:?usage: seed-secrets.sh SECRETS_FILE TEMPLATE}
template=${2:?usage: seed-secrets.sh SECRETS_FILE TEMPLATE}

if [ -e "$secrets_file" ]; then
  exit 0
fi

install -D -m 0600 -- "$template" "$secrets_file"
