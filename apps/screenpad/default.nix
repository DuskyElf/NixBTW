# The one screenpad definition (ADR 0015): a plain function over host data,
# consumed thinly by niri, the OSD, the root power helper and the boot unit.
# bl_power 0 is lit, 4 is blanked (driver inverts ACPI), stated once here.
{
  lib,
  pkgs,
  hostConfig,
}:
let
  pad = hostConfig.hardware.screenpad;

  # Every surface keys off this one guard, so adding a panel cannot forget it.
  enabled = pad != null;
  device = if enabled then pad.device else "";
  output = if enabled then pad.output else "";

  # Geometry is stated once, in the host niri output block, and read back
  # here for the toggle: the generated config carries only `off` for this
  # output, so niri never sees the configured scale/position and would
  # auto-place the panel beside the main screen. The toggle applies these
  # at runtime on power-on instead. Fallbacks are the asus values.
  padOutput = hostConfig.niri.outputs.${output} or { };
  padScale = padOutput.scale or 2.5;
  padPosition = padOutput.position or { };
  padPosX = padPosition.x or 0;
  padPosY = padPosition.y or 864;

  # The mode the toggle applies at runtime: the generated config carries
  # only `off` for this output, so niri would otherwise fall back to the
  # panel's preferred mode. A custom mode is not offered by the panel. A
  # plain mode selects an offered one (an exact non-preferred refresh);
  # it needs the panel's exact rate, so it is stated only when the host
  # states a refresh. Both are empty when there is nothing to apply.
  padMode = padOutput.mode or null;
  padModeStr =
    if padMode != null then
      "${toString padMode.width}x${toString padMode.height}@${toString (padMode.refresh or 60.0)}"
    else
      "";
  padCustomMode = if padMode != null && (padMode.custom or false) then padModeStr else "";
  padPlainMode =
    if padMode != null && !(padMode.custom or false) && padMode ? refresh then padModeStr else "";

  lit = 0;
  blanked = 4;

  blPower = if enabled then "/sys/class/backlight/${device}/bl_power" else "";
  powerScript = hostConfig.powerScriptPath;

  # Run by compositor startup and the boot unit; Mod+I turns it back on.
  blank = [
    "screenpad"
    "off"
  ];
  blankArgv = [
    "sudo"
    "-n"
    powerScript
  ]
  ++ blank;
  blankCommand = "${powerScript} ${lib.concatStringsSep " " blank}";

  # A script, not a one-liner: the DP link needs time to train, so the first
  # map can fail EINVAL while exiting 0; retry until really mapped (ADR 0015).
  toggle =
    if !enabled then
      null
    else
      pkgs.writeShellApplication {
        name = "screenpad-toggle";
        runtimeInputs = [
          pkgs.coreutils
          pkgs.gawk
          pkgs.libnotify
          pkgs.util-linux
        ];
        text = ''
          SCREENPAD_OUTPUT=${lib.escapeShellArg output}
          SCREENPAD_DEVICE=${lib.escapeShellArg device}
          SCREENPAD_BL_POWER=${lib.escapeShellArg blPower}
          SCREENPAD_SCALE=${lib.escapeShellArg (toString padScale)}
          SCREENPAD_CUSTOM_MODE=${lib.escapeShellArg padCustomMode}
          SCREENPAD_MODE=${lib.escapeShellArg padPlainMode}
          SCREENPAD_POS_X=${lib.escapeShellArg (toString padPosX)}
          SCREENPAD_POS_Y=${lib.escapeShellArg (toString padPosY)}
          SCREENPAD_LIT=${toString lit}
          SCREENPAD_BLANKED=${toString blanked}
          POWER_SCRIPT=${lib.escapeShellArg powerScript}
        ''
        + builtins.readFile ./toggle.sh;
      };

  # Shared lock/report mechanics come from apps/niri/osd.nix.
  osd =
    { takeLock, report }:
    pkgs.writeShellScriptBin "osd-screenpad" ''
      ${takeLock}
      ${report "screenpad" " -d ${lib.escapeShellArg device}"}
    '';

  # binds.nix merges these under the guard; constructors/OSD come from it.
  binds =
    { actions, osdCommand }:
    {
      # repeat=false: a held key must not stack toggles.
      "Mod+I" = {
        allow-when-locked = true;
        repeat = false;
        action = actions.spawn (lib.getExe toggle);
      };

      "Shift+XF86MonBrightnessUp" = {
        allow-when-locked = true;
        action = actions.spawn (lib.getExe osdCommand) "+10%";
      };
      "Shift+XF86MonBrightnessDown" = {
        allow-when-locked = true;
        action = actions.spawn (lib.getExe osdCommand) "10%-";
      };

      "Mod+Shift+TouchpadScrollDown" = {
        allow-when-locked = true;
        action = actions.spawn (lib.getExe osdCommand) "+1%";
      };
      "Mod+Shift+TouchpadScrollUp" = {
        allow-when-locked = true;
        action = actions.spawn (lib.getExe osdCommand) "1%-";
      };
    };
in
{
  inherit
    enabled
    device
    output
    blPower
    lit
    blanked
    blankArgv
    blankCommand
    toggle
    osd
    binds
    ;
}
