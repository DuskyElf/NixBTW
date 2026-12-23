# The system half of the screenpad app: the boot blank.
#
# The asus_screenpad backlight device probes late in boot, so waiting for it in
# a unit beats racing it from niri. The unit drives power.sh instead of writing
# sysfs itself, so the root write and the device stay in one place. It stays
# active after the first run and ignores unit changes, so a switch does not
# restart it; an inactive unit (the first run or a failed run) still starts
# once and blanks the panel. After the first run `systemctl start` is a no-op
# and `systemctl restart` re-runs it.
{
  lib,
  pkgs,
  hostConfig,
  ...
}:
let
  screenpad = import ./default.nix { inherit lib pkgs hostConfig; };
in
lib.mkIf screenpad.enabled {
  systemd.services.screenpad-off = {
    description = "Turn off the screenpad panel after boot";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-udevd.service" ];
    restartIfChanged = false;
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      # The pre-start wait is 30 s, longer than this panel has ever taken to
      # appear.
      ExecStartPre = "${pkgs.bash}/bin/bash -c 'for i in {1..150}; do [ -e ${screenpad.blPower} ] && exit 0; sleep 0.2; done; exit 1'";
      ExecStart = screenpad.blankCommand;
    };
  };
}
