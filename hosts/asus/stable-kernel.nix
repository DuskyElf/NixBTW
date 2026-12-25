# Newest series with a stable patch release (ADR 0005): nixpkgs spells
# mainline with two version components, stable patches with three, and that
# difference is the whole test. Deliberately neither linuxPackages_latest
# (untested mainline) nor linuxPackages (old LTS).
{ lib, kernels }:
let
  # Dropped series stubs throw on attribute access, so version lookups are
  # guarded; attr names are always safe.
  series = builtins.filter (n: builtins.match "linux_[0-9]+_[0-9]+" n != null) (
    builtins.attrNames kernels
  );

  withVersion = name: {
    inherit name;
    version =
      let
        probed = builtins.tryEval kernels.${name}.version;
      in
      if probed.success && builtins.length (lib.splitString "." probed.value) == 3 then
        probed.value
      else
        null;
  };

  stable = builtins.filter (c: c.version != null) (map withVersion series);

  newest = a: b: if lib.versionOlder a.version b.version then b else a;
in
if stable == [ ] then
  throw "stable-kernel.nix: this nixpkgs has no kernel series with a stable patch release"
else
  kernels.${(builtins.foldl' newest (builtins.head stable) (builtins.tail stable)).name}
