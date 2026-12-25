# Guardian is the only awww-daemon starter: a daemon unit raced it at session
# start and panic-looped on the socket. A crash stays down until the next run.
{
  inputs,
  hostConfig,
  pkgs,
  ...
}:
{
  imports = [ inputs.wallpaper-guardian.homeManagerModules.default ];

  services.wallpaper-guardian = {
    enable = true;
    # Declared for the daily cache at this reference site; the definition
    # lives in the submodule, which this repo does not edit.
    package =
      (pkgs.callPackage (inputs.wallpaper-guardian.outPath + "/nix/package.nix") { }).overrideAttrs
        (old: {
          passthru = (old.passthru or { }) // {
            declaredForCache = true;
          };
        });
    waylandDisplay = hostConfig.waylandDisplay;
    # Guardian waits for its own spawned daemon; no unit to order after.
    startup.after = [ ];
  };

  # Guardian finds awww on PATH in its units.
  home.packages = [ pkgs.awww ];
}
