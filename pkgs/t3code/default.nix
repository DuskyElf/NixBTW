# T3 Code from upstream's tag; hashes in ./lock.nix relearned per tag. Two
# nixpkgs meet here on purpose (ADR 0015): recipe from unstable-small-daily,
# packages from stable (electron cache). Never the nixpkgs t3code attribute.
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

  # v0.1.15/16 forgot the lockfile-only install, so undici mismatches the
  # manifest's `catalog:` (ADR 0015). Gated to those tags; self-disables when
  # the recipe already rewrites the manifest specifier.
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
    # Present the pre-0.1.14 line shape the recipe's postPatch expects;
    # guarded on its text so the shim self-disables when nixpkgs catches up.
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

  # Same src, so version and cargoHash track the locked tag.
  resourceMonitor = base.resourceMonitor.overrideAttrs (old: {
    inherit version src;
    cargoHash = lock.cargoHash;
  });
in
# Declared for the daily cache (wrapper itself unpublished). Codex off:
# unused provider, keeps its CLI out of the pin; health check failing is
# the expected state.
(base.override {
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
