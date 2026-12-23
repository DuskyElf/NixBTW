# The commands that change a device and hand the new value to the Quickshell
# OSD bar. One bar replaces the old per-title notification bubbles, so a held
# key just refreshes the same bar.
#
# Each script takes its argument straight from the bind and changes the device
# itself, so a keypress spawns one process and the bar hears about it once. It
# then writes one line the bar prints as-is: percent for the level devices,
# kelvin for colour temperature. The bar watches that file instead of being
# called over IPC: `quickshell ipc call` starts a whole Qt binary (~55ms) to
# deliver one number, which a scroll notch pays per notch.
#
# The lock keeps the change and the read one step. `wpctl set-volume 0.02+`
# reads the level and writes it back, so a burst of notches without it all read
# the same level and only one of them counts.
#
# The panel and screenpad come from the host config. A host without a screenpad
# gets no screenpad command, and binds.nix adds no screenpad binds. The
# screenpad app's contract owns the device and the guard.
{
  pkgs,
  lib,
  brightness,
  hostConfig,
}:
let
  screenpad = import ../screenpad/default.nix { inherit lib pkgs hostConfig; };
  # The session runtime dir: the state file the bar watches and the lock sit
  # beside each other, and go away with the session. Refused rather than
  # defaulted, so a missing runtime dir can never put the lock in a shared
  # directory.
  runtime = "\${XDG_RUNTIME_DIR:?XDG_RUNTIME_DIR is not set}";
  stateFile = "${runtime}/quickshell-osd";
  lockFile = "${runtime}/quickshell-osd.lock";

  wpctl = "${pkgs.wireplumber}/bin/wpctl";
  busctl = "${pkgs.systemd}/bin/busctl";

  # Held for the whole script, so nothing reads a level that another notch is
  # about to overwrite.
  takeLock = ''
    exec 9> "${lockFile}"
    ${pkgs.util-linux}/bin/flock --exclusive 9
  '';

  # brightnessctl -m prints "device,class,current,percent,max" for the change
  # it just made, so one call both sets and reports.
  reportBrightness = kind: device: ''
    line=$(${brightness.bin}${device} -m set "$1" 2>/dev/null)
    IFS=, read -r _ _ _ pct _ <<< "$line"
    # No device or no argument leaves the field empty; say nothing rather than
    # report a level that is not there.
    [ -n "''${pct:-}" ] || exit 1
    printf '${kind} %s false\n' "''${pct%\%}" > "${stateFile}"
  '';
in
{
  volume = pkgs.writeShellScriptBin "osd-volume" ''
    ${takeLock}

    case "$1" in
      mute) ${wpctl} set-mute @DEFAULT_AUDIO_SINK@ toggle > /dev/null ;;
      *) ${wpctl} set-volume @DEFAULT_AUDIO_SINK@ "$1" > /dev/null ;;
    esac

    state=$(${wpctl} get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)
    level=''${state#*Volume: }
    level=''${level%% *}
    # No sink, or a PipeWire restart mid-press: say nothing rather than report
    # a level the device never had.
    [ -n "$level" ] || exit 1
    muted=false
    [[ $state == *MUTED* ]] && muted=true
    # wpctl reports 0..1; the state file carries what the bar prints, so the
    # bar never has to know one device speaks fractions and the rest speak
    # percent.
    pct=$(${pkgs.gawk}/bin/awk -v v="$level" 'BEGIN { printf "%.0f", v * 100 }')
    printf 'volume %s %s\n' "$pct" "$muted" > "${stateFile}"
  '';

  panelBrightness = pkgs.writeShellScriptBin "osd-brightness" ''
    ${takeLock}
    ${reportBrightness "brightness" brightness.shellArgs}
  '';

  temperature = pkgs.writeShellScriptBin "osd-temperature" ''
    ${takeLock}

    ${busctl} --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n "$1"

    # busctl prints the property as "<signature> <value>".
    reading=$(${busctl} --user get-property rs.wl-gammarelay / rs.wl.gammarelay Temperature 2>/dev/null)
    kelvin=''${reading##* }
    [ -n "$kelvin" ] || exit 1
    printf 'temperature %s false\n' "$kelvin" > "${stateFile}"
  '';
}
// lib.optionalAttrs screenpad.enabled {
  screenpad = screenpad.osd {
    inherit takeLock;
    report = reportBrightness;
  };
}
