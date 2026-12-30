# Hex local voice dictation (anomalyco/hex). Upstream's Home Manager module
# installs the package and owns the user service; niri has no GlobalShortcuts
# portal, so dictation is bound in apps/niri/binds.nix to the hex commands.
{
  inputs,
  pkgs,
  ...
}:
{
  imports = [ inputs.hex.homeManagerModules.default ];

  programs.hex = {
    enable = true;
    autostart = true;
    # The speech model downloads outside the store, on login.
    installModel = true;
    # Declared for the daily cache at this reference site, like wallpaper:
    # upstream ships no binary cache for its Nix package, so the daily CI
    # builds this from source and publishes it to the signed cache instead
    # of every switch compiling the Rust workspace on the laptop. The
    # definition lives in the hex pin, which this repo does not edit.
    package = (pkgs.callPackage (inputs.hex.outPath + "/nix/package.nix") { }).overrideAttrs (old: {
      passthru = (old.passthru or { }) // {
        declaredForCache = true;
      };
    });
  };
}
