# The commands that read a device after a keybind changed it and push the value
# to the Quickshell OSD bar. One bar replaces the old per-title notification
# bubbles, so a held key just refreshes the same bar.
#
# The panel and screenpad come from the host config. A host without a screenpad
# gets no screenpad command, and binds.nix adds no screenpad binds.
{
  pkgs,
  lib,
  brightness,
  screenpad,
}:
let
  # Every command ends with this, so a missing or restarted Quickshell never
  # turns a brightness key into a key that leaves the device changed and the
  # bar absent.
  show = args: "${pkgs.quickshell}/bin/quickshell ipc call osd ${args} > /dev/null 2>&1 || true";
in
{
  volume = pkgs.writeShellScriptBin "osd-volume" ''
    STATE=$(${pkgs.wireplumber}/bin/wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)
    PCT=$(${pkgs.gawk}/bin/awk -v s="$STATE" 'BEGIN {
      sub(/.*Volume: /, "", s)
      sub(/ .*/, "", s)
      if (s == "") s = 0
      printf "%.0f", s * 100
    }')
    case "$STATE" in
      *MUTED*) MUTED=true ;;
      *) MUTED=false ;;
    esac
    ${show "volume \"$PCT\" \"$MUTED\""}
  '';

  panelBrightness = pkgs.writeShellScriptBin "osd-brightness" ''
    VAL=$(${brightness.bin}${brightness.shellArgs} get 2>/dev/null || echo 0)
    MAX=$(${brightness.bin}${brightness.shellArgs} max 2>/dev/null || echo 1)
    PCT=$(${pkgs.gawk}/bin/awk "BEGIN {printf \"%.0f\", $VAL / $MAX * 100}")
    ${show "brightness \"$PCT\""}
  '';

  temperature = pkgs.writeShellScriptBin "osd-temperature" ''
    VAL=$(${pkgs.systemd}/bin/busctl --user get-property rs.wl-gammarelay / rs.wl.gammarelay Temperature 2>/dev/null | ${pkgs.gawk}/bin/awk '{print $2}')
    VAL=''${VAL:-6500}
    ${show "temperature \"$VAL\""}
  '';
}
// lib.optionalAttrs (screenpad != null) {
  screenpad = pkgs.writeShellScriptBin "osd-screenpad" ''
    VAL=$(${brightness.bin} -d ${screenpad.device} get 2>/dev/null || echo 0)
    MAX=$(cat /sys/class/backlight/${screenpad.device}/max_brightness 2>/dev/null || echo 1)
    PCT=$(${pkgs.gawk}/bin/awk "BEGIN {printf \"%.0f\", $VAL / $MAX * 100}")
    ${show "screenpad \"$PCT\""}
  '';
}
