# Every keybind. The brightness, volume, screenpad, and temperature readouts
# come from osd.nix, the wallpaper command from the wallpaper-guardian module,
# and the power modes from power.sh through the one sudo path this machine
# trusts.
#
# Binds that need a screenpad are added only when the host declares one, so a
# laptop without that panel does not carry keys that quietly do nothing.
{
  config,
  hostConfig,
  brightness,
  pkgs,
  lib,
  ...
}:
let
  screenpad = hostConfig.hardware.screenpad;

  osd = import ./osd.nix {
    inherit pkgs lib brightness;
    screenpad = hostConfig.hardware.screenpad;
  };

  # Only forced when a host declares a screenpad, so a null never reaches the
  # script's text.
  screenpadToggle = import ./screenpad.nix {
    inherit pkgs;
    screenpad = hostConfig.hardware.screenpad;
    inherit (hostConfig) powerScriptPath;
  };

  wallpaperGuardian = config.services.wallpaper-guardian.package;
in
{
  # The binary Mod+1 runs, also reachable from a terminal so the panel can be
  # blanked when a bind or niri misbehaves.
  home.packages = lib.optional (screenpad != null) screenpadToggle;

  programs.niri.settings.binds =
    with config.lib.niri.actions;
    {
      "Mod+Shift+Slash".action = show-hotkey-overlay;
      "Super+Alt+L".action = spawn "swaylock";

      "Mod+B".action =
        spawn "bash" "-c"
          "systemctl --user stop break-timer.service || true; systemctl --user restart break-timer.timer; id=$(cat /tmp/break_timer_id 2>/dev/null); [ -n \"$id\" ] && quickshell ipc call notifications dismiss \"$id\" 2>/dev/null; rm -f /tmp/break_timer_id /tmp/break-timer-notify-id";

      "Mod+P" = {
        repeat = false;
        action = toggle-overview;
      };
      "Mod+C".action = center-column;
      "Mod+H".action = focus-column-left;
      "Mod+L".action = focus-column-right;
      "Mod+J".action = focus-window-or-workspace-down;
      "Mod+K".action = focus-window-or-workspace-up;
      "Mod+Shift+J".action = focus-monitor-down;
      "Mod+Shift+K".action = focus-monitor-up;
      "Mod+Shift+H".action = move-column-to-monitor-down;
      "Mod+Shift+L".action = move-column-to-monitor-up;

      "Mod+A".action = move-column-left;
      "Mod+D".action = move-column-right;
      "Mod+W".action = move-window-up-or-to-workspace-up;
      "Mod+S".action = move-window-down-or-to-workspace-down;
      "Mod+Comma".action = consume-window-into-column;
      "Mod+Period".action = expel-window-from-column;
      "Mod+BracketLeft".action = consume-or-expel-window-left;
      "Mod+BracketRight".action = consume-or-expel-window-right;

      "Mod+F".action = maximize-column;
      "Mod+R".action = switch-preset-column-width;
      "Mod+Shift+R".action = switch-preset-window-height;
      "Mod+Shift+M".action = expand-column-to-available-width;
      "Mod+Minus".action = set-column-width "-10%";
      "Mod+Equal".action = set-column-width "+10%";
      "Mod+Shift+Minus".action = set-window-height "-10%";
      "Mod+Shift+Equal".action = set-window-height "+10%";

      "Mod+V".action = toggle-window-floating;
      "Mod+Shift+V".action = switch-focus-between-floating-and-tiling;

      "Mod+G".action = toggle-column-tabbed-display;

      "Mod+Q" = {
        repeat = false;
        action = close-window;
      };
      "Mod+T".action = spawn "foot";
      "Mod+O".action = spawn "fuzzel";

      # niri has no key-release event, so one press starts the recording and
      # the next stops it. Without the daemon (powersave, before the first
      # Mod+9) the toggle fails silently through spawn, so say so.
      "Mod+Space" = {
        repeat = false;
        action =
          spawn "bash" "-c"
            "voxtype record toggle || notify-send 'Dictation off' 'Press Mod+9 first'";
      };

      # Edits the Whisper vocabulary list. The Quickshell panel writes
      # ~/.config/voxtype/vocabulary.txt; voxtype-vocabulary.path re-renders
      # the daemon config and restarts it, so no switch is needed.
      "Mod+Shift+Space" = {
        repeat = false;
        action = spawn "quickshell" "ipc" "call" "vocab" "toggle";
      };

      "Mod+M" = {
        repeat = false;
        action = spawn "quickshell" "ipc" "call" "notifications" "toggle";
      };

      # Mod+N is wallpaper cycling again. The notification history moved
      # to its neighbour Mod+M, and expand-column kept Mod+Shift+M.
      "Mod+N" = {
        repeat = false;
        action = spawn "bash" "-c" "${lib.getExe wallpaperGuardian} next";
      };

      # power.sh is the starter only: it writes the starting status record and
      # queues power-mode@<mode>.service with --no-block (apps/power.nix), so
      # the keybind returns at once and the switch runs under systemd with its
      # timeout. Quickshell's power-mode pill reads the status file.
      "Mod+8".action = spawn "bash" "-c" ("sudo ${hostConfig.powerScriptPath} powersave");
      "Mod+9".action = spawn "bash" "-c" ("sudo ${hostConfig.powerScriptPath} performance");
      "Mod+0".action = spawn "bash" "-c" ("sudo ${hostConfig.powerScriptPath} ultra-powersave");

      # Each osd script changes the device and reports it in one run, so a
      # notch costs one process instead of a shell plus a `quickshell ipc`
      # binary (see osd.nix).
      "XF86AudioMute" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.volume) "mute";
      };
      "XF86AudioRaiseVolume" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.volume) "0.1+";
      };
      "XF86AudioLowerVolume" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.volume) "0.1-";
      };

      "XF86MonBrightnessUp" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.panelBrightness) "+10%";
      };
      "XF86MonBrightnessDown" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.panelBrightness) "10%-";
      };

      "Mod+TouchpadScrollDown" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.volume) "0.02+";
      };
      "Mod+TouchpadScrollUp" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.volume) "0.02-";
      };

      "Mod+Alt+TouchpadScrollDown" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.panelBrightness) "+1%";
      };
      "Mod+Alt+TouchpadScrollUp" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.panelBrightness) "1%-";
      };

      # Temperature (gamma LUT only, brightness is hardware backlight)
      "Alt+TouchpadScrollDown" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.temperature) "200";
      };
      "Alt+TouchpadScrollUp" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.temperature) "-200";
      };

      "Print".action.screenshot = [ ];
      "Alt+Print".action.screenshot-screen = [ ];

      "Mod+Escape" = {
        allow-inhibiting = false;
        action = toggle-keyboard-shortcuts-inhibit;
      };

      "Mod+Shift+E".action = quit;
    }
    // lib.optionalAttrs (screenpad != null) {
      "Shift+XF86MonBrightnessUp" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.screenpad) "+10%";
      };
      "Shift+XF86MonBrightnessDown" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.screenpad) "10%-";
      };

      "Mod+Shift+TouchpadScrollDown" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.screenpad) "+1%";
      };
      "Mod+Shift+TouchpadScrollUp" = {
        allow-when-locked = true;
        action = spawn (lib.getExe osd.screenpad) "1%-";
      };

      "Mod+1" = {
        allow-when-locked = true;
        repeat = false;
        action = spawn "${lib.getExe screenpadToggle}";
      };
    };
}
