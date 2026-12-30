# Every keybind; screenpad binds only when the host declares a panel (ADR 0015).
{
  config,
  hostConfig,
  brightness,
  pkgs,
  lib,
  ...
}:
let
  screenpad = import ../screenpad/default.nix { inherit lib pkgs hostConfig; };

  osd = import ./osd.nix {
    inherit
      pkgs
      lib
      brightness
      hostConfig
      ;
  };

  wallpaperGuardian = config.services.wallpaper-guardian.package;
in
{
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

      # Numbered workspaces 1-5 (upstream default). 6+ stay unbound/power.
      "Mod+1".action = focus-workspace 1;
      "Mod+2".action = focus-workspace 2;
      "Mod+3".action = focus-workspace 3;
      "Mod+4".action = focus-workspace 4;
      "Mod+5".action = focus-workspace 5;
      # Raw form: the pinned module's action namespace lacks this one.
      "Mod+Ctrl+1".action.move-column-to-workspace = 1;
      "Mod+Ctrl+2".action.move-column-to-workspace = 2;
      "Mod+Ctrl+3".action.move-column-to-workspace = 3;
      "Mod+Ctrl+4".action.move-column-to-workspace = 4;
      "Mod+Ctrl+5".action.move-column-to-workspace = 5;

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

      # Niri has no GlobalShortcuts portal, so use upstream's `--toggle`
      # hotkey for the Switchblade launcher instead of the portal action.
      "Mod+O" = {
        repeat = false;
        action = spawn "switchblade" "--toggle";
      };

      # Niri has no GlobalShortcuts portal, so Hex dictation runs as a
      # command; one press toggles. Without the listener it fails silently
      # through spawn, so say so. Mod+Space matches Hex's dictation_hotkey
      # setting, which is what its onboarding shows.
      "Mod+Space" = {
        repeat = false;
        action = spawn "bash" "-c" "hex dictation toggle || notify-send 'Dictation off' 'Start Hex first'";
      };

      "Mod+M" = {
        repeat = false;
        action = spawn "quickshell" "ipc" "call" "notifications" "toggle";
      };

      "Mod+N" = {
        repeat = false;
        action = spawn "bash" "-c" "${lib.getExe wallpaperGuardian} next";
      };

      # Starter only: the switch runs under systemd, keybind returns at once.
      "Mod+8".action = spawn "bash" "-c" ("sudo ${hostConfig.powerScriptPath} powersave");
      "Mod+9".action = spawn "bash" "-c" ("sudo ${hostConfig.powerScriptPath} performance");
      "Mod+0".action = spawn "bash" "-c" ("sudo ${hostConfig.powerScriptPath} ultra-powersave");

      # One process per notch (see osd.nix).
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
    // lib.optionalAttrs screenpad.enabled (
      screenpad.binds {
        actions = config.lib.niri.actions;
        osdCommand = osd.screenpad;
      }
    );
}
