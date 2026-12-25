# T3 Code built from upstream's latest stable release tag.
#
# pkgs/ holds the packages this repo builds itself; this is the only one.
#
# Two nixpkgs instances meet here on purpose. The recipe is read from the
# nixpkgs tree passed as `recipeSrc`: the 0.1.x tags need the newer layout
# (pnpm, electron_44, the codex and resource monitor split), which the daily
# nixpkgs-unstable-small-daily tree carries. The packages come from the stable
# set: cache.nixos.org carries electron for the stable channel, while a build
# from the unstable set would compile Chromium from source on every pin
# move.
#
# The recipe rides the daily `tack update` of the
# nixpkgs-unstable-small-daily pin, and the packages ride stable's. A recipe
# that grows an argument or a package stable cannot supply breaks the home
# configuration's evaluation rather than the tag's
# hashes. Revert the pin or vendor the recipe when that happens. Do not
# swap it back to the nixpkgs `t3code` attribute, which is the older 0.0.x
# recipe, and do not edit the hashes by hand.
#
# The source is upstream's tag, so the three fixed-output hashes in ./lock.nix
# (repo tarball, pnpm store, cargo vendor) are relearned when the pin moves
# to a new tag.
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

  # Upstream v0.1.15 and v0.1.16 forgot `pnpm install --lockfile-only`:
  # their lockfiles pin undici at 8.12.4 where apps/server/package.json says
  # `catalog:`, so --frozen-lockfile fails. This patch restores the locked
  # catalog entry until upstream relocks, and applies to both tags.
  # Version-gated: every other tag builds from the pristine upstream tree.
  # If the next tag still ships a stale lockfile, add it to this gate.
  # Self-disabling when the recipe already rewrites the manifest's undici
  # specifier in prePnpmInstall: applying both fixes reintroduces the
  # mismatch from the other side (lockfile `catalog:`, manifest 8.12.4).
  recipeHandlesUndici = lib.hasInfix "undici" (base.unwrapped.prePnpmInstall or "");
  lockfilePatches =
    lib.optionals
      (
        lib.elem tag [
          "v0.1.15"
          "v0.1.16"
        ]
        && !recipeHandlesUndici
      )
      [
        ./v0.1.15-undici-lockfile.patch
      ];

  unwrapped = base.unwrapped.overrideAttrs (old: {
    inherit version src;
    patches = (old.patches or [ ]) ++ lockfilePatches;
    # The recipe's postPatch still rewrites the pre-0.1.14 dev-host line
    # (`explicitHost || "localhost"`). 0.1.14 moved it behind runnerHost and
    # already defaults to numeric 127.0.0.1, so present the shape the recipe
    # expects and let its --replace-fail keep guarding the line. Guarded on
    # the recipe text so the shim self-disables when nixpkgs catches up.
    # Dev-server binding only; nothing shipped reads it (shim collapses
    # runnerHost precedence to explicitHost).
    prePatch =
      (old.prePatch or "")
      + lib.optionalString (lib.hasInfix ''explicitHost || "localhost"'' (old.postPatch or "")) ''
        if grep -q 'const host = runnerHost || explicitHost || "127.0.0.1";' apps/web/vite.config.ts; then
          substituteInPlace apps/web/vite.config.ts \
            --replace-fail 'const host = runnerHost || explicitHost || "127.0.0.1";' \
                            'const host = explicitHost || "localhost";'
        fi
      '';
    pnpmDeps = old.pnpmDeps.override {
      inherit src version;
      hash = lock.pnpmDepsHash;
      patches = (old.pnpmDeps.patches or [ ]) ++ lockfilePatches;
    };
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
# Declared for the daily cache: CI builds and publishes this package's
# closure (the wrapper itself stays unpublished; see collect-heavy.sh).
(base.override {
  # The Codex provider is not used here: the recipe's `enableCodex` defaults on
  # and wires the codex CLI into T3's PATH, where it only exists for that
  # provider. Turned off, the wrapper carries no second agent, and codex's
  # version stops constraining the pin. The recipe still takes the argument, so
  # it gets null; with codex off T3's PATH, that provider's health check fails
  # here, which is the expected state.
  enableCodex = false;
  codex = null;
  t3code-unwrapped = unwrapped;
  t3code-resource-monitor = resourceMonitor;
}).overrideAttrs
  (old: {
    passthru = (old.passthru or { }) // {
      declaredForCache = true;
    };
  })
