# The wallpaper overlay (clock, photo caption, dim timer readout), the
# dictation vocabulary editor, the notification daemon with its popup stack and
# history, the OSD bars for the brightness, volume, screenpad, and temperature
# keys, and the bottom-center power mode pill watching /run/power-mode.state.
# Source lives in apps/quickshell/, linked live by this module.
{
  config,
  hostConfig,
  pkgs,
  ...
}:
{
  systemd.user.services.quickshell = {
    Unit = {
      Description = "Quickshell session shell (wallpaper overlay, notifications, OSD)";
      PartOf = [ "graphical-session.target" ];
      # Keep the pre-systemd ordering: awww up before the overlay renders.
      After = [ "awww-daemon.service" ];
    };
    Service = {
      Environment = "WAYLAND_DISPLAY=${hostConfig.waylandDisplay}";
      ExecStart = "${pkgs.quickshell}/bin/quickshell";
      Restart = "on-failure";
      RestartSec = "1s";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };

  # The shell, the status scripts and focus-notify.sh it runs, and
  # timers.mjs. Linked live so an edit reaches the running shell without
  # a rebuild.
  xdg.configFile."quickshell" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/quickshell";
  };

  home.packages = [ pkgs.quickshell ];
}
