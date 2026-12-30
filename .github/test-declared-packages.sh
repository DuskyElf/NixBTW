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
# One evaluator call answers every host's declaration and selected kernel and
# driver, so the rehearsal does not re-enter the flake four times per host.
info=$(nix eval --json --impure --expr '
let
  flake = builtins.getFlake ("path:" + builtins.getEnv "PWD");
  hosts = builtins.attrNames flake.dailyPins;
in
builtins.listToAttrs (map (host: {
  name = host;
  value = {
    declared = flake.declaredPackages.${host};
    kernel = flake.nixosConfigurations.${host}.config.boot.kernelPackages.kernel.drvPath;
    nvidia = flake.nixosConfigurations.${host}.config.hardware.nvidia.package.drvPath;
  };
}) hosts)
')
for host in $(jq -r 'keys[]' <<< "$info"); do
  declared=$(jq -c --arg h "$host" '.[$h].declared' <<< "$info")
  kernel=$(jq -r --arg h "$host" '.[$h].kernel' <<< "$info")
  nvidia=$(jq -r --arg h "$host" '.[$h].nvidia' <<< "$info")
  if jq -e --arg k "$kernel" --arg n "$nvidia" '
      type == "array" and length >= 2
      and .[0] == $k and .[1] == $n
      and all(.[]; endswith(".drv"))' <<< "$declared" > /dev/null; then
    echo "ok   $host: declaredPackages starts with kernel and nvidia driver"
  else
    echo "FAIL $host: declaredPackages=$declared kernel=$kernel nvidia=$nvidia"
    fail=1
  fi
done

exit "$fail"
