# The wallpaper stack: Guardian fetches the pool, rotates it from its timers,
# moves to a new photo when the session starts, and owns the awww daemon. Its
# applier probes with `awww query`, spawns `awww-daemon` when no daemon
# answers, and polls until one does, so every `next` and `apply` run revives
# a missing daemon. The startup and rotate units let that spawned daemon
# outlive the oneshot (KillMode=process in the Guardian module).
#
# There is no awww-daemon.service any more. The unit and the Guardian spawn
# raced at session start, the Guardian copy won the socket, and the unit
# panic-looped on it. Guardian is the only starter now. A daemon that crashes
# between Guardian runs stays down until the next run (startup, the rotate
# timer, or a manual next), because nothing restarts it in between.
# The quickshell overlay sits on top of it and is a separate app.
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
    # No daemon unit left to order the startup apply after. Guardian waits
    # for its own spawned daemon instead.
    startup.after = [ ];
  };

  # Guardian finds `awww` and `awww-daemon` on PATH in its units. The module
  # puts the home profile bin on that PATH.
  home.packages = [ pkgs.awww ];
}
