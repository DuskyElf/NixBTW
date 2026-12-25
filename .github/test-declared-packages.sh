#!/usr/bin/env bash
# Declaration exposure, by evaluation like dailyPins: the flake's
# declaredPackages output resolves per host and contains the kernel and
# the nvidia driver that host selected. Real nix, no stubs: this is the
# one rehearsal that asks the actual configuration.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
repo=$(cd -- "$here/.." && pwd)
cd "$repo"

command -v nix > /dev/null || {
  echo "test-declared-packages: nix is needed" >&2
  exit 1
}
command -v jq > /dev/null || {
  echo "test-declared-packages: jq is needed" >&2
  exit 1
}

fail=0
for host in $(nix eval --json "path:$PWD#dailyPins" | jq -r 'keys[]'); do
  declared=$(nix eval --json "path:$PWD#declaredPackages")
  kernel=$(nix eval --raw "path:$PWD#nixosConfigurations.$host.config.boot.kernelPackages.kernel.drvPath")
  nvidia=$(nix eval --raw "path:$PWD#nixosConfigurations.$host.config.hardware.nvidia.package.drvPath")
  if jq -e --arg h "$host" --arg k "$kernel" --arg n "$nvidia" '
      .[$h] | type == "array" and length >= 2
      and (index($k) != null) and (index($n) != null)
      and all(.[]; endswith(".drv"))' <<< "$declared" > /dev/null; then
    echo "ok   $host: declaredPackages contains kernel and nvidia driver"
  else
    echo "FAIL $host: declaredPackages=$declared kernel=$kernel nvidia=$nvidia"
    fail=1
  fi
done

exit "$fail"
