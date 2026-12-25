#!/usr/bin/env bash
# Forward-only kernel pin decision, from two kernelVersions answers.
#
#   kernel-hold.sh <pinned.json> <candidate.json>
#
# Prints one `host old new` line per host that moved forward. Exit 0 when no
# host goes backwards (the candidate may stand, with or without moves). Exit
# 3 when any host would move backwards: the caller holds the kernel pin at
# its locked rev and lets the other pins move. Exit 1 when either side cannot
# answer for a host, which is a broken run, not a hold.
#
# Pinned and candidate are the {"host":"version"} objects the flake's
# kernelVersions output answers. One pin moves every host's kernel, so a
# candidate that is forward for one host and backward for another cannot
# stand for either.
set -euo pipefail

pinned=${1:?usage: kernel-hold.sh <pinned.json> <candidate.json>}
candidate=${2:?usage: kernel-hold.sh <pinned.json> <candidate.json>}
[ -f "$pinned" ] && [ -f "$candidate" ] || {
  echo "kernel version file missing" >&2
  exit 1
}

hosts=$(jq -r 'keys | join(" ")' "$pinned")
[ -n "$hosts" ] || {
  echo "pinned kernelVersions returned no hosts" >&2
  exit 1
}

version() { jq -r --arg h "$2" '.[$h] // empty' "$1"; }

# Every host answerable on both sides before any move is printed: a partial
# answer is a broken run, not a partial bump.
for host in $hosts; do
  [ -n "$(version "$pinned" "$host")" ] ||
    {
      echo "the pinned side has no kernel version for $host" >&2
      exit 1
    }
  [ -n "$(version "$candidate" "$host")" ] ||
    {
      echo "the candidate side has no kernel version for $host" >&2
      exit 1
    }
done

held=0
for host in $hosts; do
  old=$(version "$pinned" "$host")
  new=$(version "$candidate" "$host")
  if [ "$old" = "$new" ]; then
    continue
  fi
  if [ "$(printf '%s\n%s\n' "$old" "$new" | sort -V | head -n1)" = "$new" ]; then
    echo "$host: pinned $old ahead of candidate $new, holding" >&2
    held=1
    continue
  fi
  printf '%s %s %s\n' "$host" "$old" "$new"
done

[ "$held" -eq 0 ] || exit 3
