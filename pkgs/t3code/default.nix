# T3 Code built from upstream's latest stable release tag.
#
# pkgs/ holds the packages this repo builds itself; this is the only one, and
# its update script lives beside it.
#
# Two nixpkgs instances meet here on purpose. The recipe is read from the
# nixpkgs tree passed as `recipeSrc`: the 0.1.x tags need the newer layout
# (pnpm, electron_44, the codex and resource monitor split), which the daily
# nixpkgs-unstable-small-daily tree carries. The packages come from the stable
# set: cache.nixos.org carries electron for the stable channel, while a build
# from the unstable set would compile Chromium from source on every daily
# update.
#
# The recipe rides the daily `tack update` of the
# nixpkgs-unstable-small-daily pin, and the packages ride stable's. A recipe
# that grows an argument or a package stable cannot supply breaks the home
# configuration's evaluation rather than the tag's
# hashes, and pkgs/t3code/update.sh reports it as a build failure
# with the pin in place, not as a bad tag. Revert the pin or vendor the
# recipe when that happens. A one-line postPatch shim in `unwrapped` is
# acceptable for a pattern upstream fixed and nixpkgs has not yet followed;
# remove it when the recipe matches upstream again. Do not swap it back to the nixpkgs `t3code`
# attribute, which is the older 0.0.x recipe, and do not edit the hashes by
# hand: only the updater can make them follow a tag.
#
# The source is upstream's tag, so the three fixed-output hashes in ./lock.nix
# (repo tarball, pnpm store, cargo vendor) still move with the tag, and
# pkgs/t3code/update.sh rewrites them during the daily update.
{
  # The package set every dependency is taken from. Callers pass the stable
  # instance, the same one home-manager builds the app with.
  pkgs,
  # The nixpkgs tree carrying the t3code recipe, e.g.
  # `pkgs-unstable-small-daily.path`.
  # Only the recipe files are read from it; nothing it packages is used.
  recipeSrc,
  lockPath ? ./lock.nix,
}:
let
  inherit (pkgs) lib;
  lock = import lockPath;
  inherit (lock) tag rev;
  version = lib.removePrefix "v" tag;

  src = pkgs.fetchFromGitHub {
    owner = "pingdotgg";
    repo = "t3code";
    inherit rev;
    hash = lock.srcHash;
  };

  base = pkgs.callPackage (recipeSrc + "/pkgs/by-name/t3/t3code/package.nix") { };

  unwrapped = base.unwrapped.overrideAttrs (old: {
    inherit version src;
    pnpmDeps = old.pnpmDeps.override {
      inherit src version;
      hash = lock.pnpmDepsHash;
    };
    # Upstream refactored host resolution in v0.1.14 (runnerHost, already
    # 127.0.0.1), so nixpkgs' --replace-fail for the old localhost line no
    # longer matches. Tolerate the missing pattern on this line only; the
    # substitution still applies on older tags and is a no-op where upstream
    # already fixed it. Other --replace-fail guards stay strict. Remove this
    # when the recipe's substitution matches upstream again.
    postPatch =
      lib.replaceStrings
        [ "--replace-fail 'const host = explicitHost" ]
        [ "--replace 'const host = explicitHost" ]
        (old.postPatch or "");
  });

  # Built from the same src, so its version and vendor hash track the locked tag
  # too. The 26.11 recipe takes a plain `cargoHash` (buildRustPackage arg), so
  # the lock's hash overrides directly; the old vendorStaging override below
  # belonged to the recipe shape before 26.11.
  resourceMonitor = base.resourceMonitor.overrideAttrs (old: {
    inherit version src;
    cargoHash = lock.cargoHash;
  });
in
base.override {
  # The Codex provider is not used here: the recipe's `enableCodex` defaults on
  # and wires the codex CLI into T3's PATH, where it only exists for that
  # provider. Turned off, the wrapper carries no second agent, and codex's
  # version stops constraining the pin. The recipe still takes the argument, so
  # it gets null; with codex off T3's PATH, that provider's health check fails
  # on both hosts, which is the expected state.
  enableCodex = false;
  codex = null;
  t3code-unwrapped = unwrapped;
  t3code-resource-monitor = resourceMonitor;
}
