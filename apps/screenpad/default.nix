# One definition of the screenpad: what it is (a backlight device and the niri
# output that shows on it), what on and off mean, and the commands and bind
# fragments every surface builds from them. The niri config, the OSD, the root
# power helper, and the boot unit are thin consumers; none of them reads
# hostConfig.hardware.screenpad itself.
#
# This is a plain function, not a module. The system and home halves evaluate
# it with the same inputs, and neither NixOS nor Home Manager owns the values.
# The host supplies data only: a device and an output, plus panel geometry in
# its niri outputs.
#
# bl_power follows the backlight class: 0 unblanks (the panel is lit), 4 blanks
# it (dark). The driver inverts the ACPI argument, so 4 is dark, not 0. That
# encoding is stated once, here, and injected into both scripts.
{
  lib,
  pkgs,
  hostConfig,
}:
let
  pad = hostConfig.hardware.screenpad;

  # A host without a panel opts out with null; every surface keys off this one
  # value, so adding one cannot forget the guard.
  enabled = pad != null;
  device = if enabled then pad.device else "";
  output = if enabled then pad.output else "";

  lit = 0;
  blanked = 4;

  blPower = if enabled then "/sys/class/backlight/${device}/bl_power" else "";
  powerScript = hostConfig.powerScriptPath;

  # The operation both the compositor startup and the boot unit run. Mod+1
  # turns the panel back on.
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

  # The user-side switch, also reachable from a terminal. Not a module: the
  # home half puts it on PATH and the binds spawn it.
  #
  # Why a script instead of a keybind one-liner: the panel powers on over ACPI
  # and its DP link needs a moment to train, so niri's first attempt to build
  # the output can fail with EINVAL. Retry until the output is really mapped
  # instead of trusting one `niri msg output on`, which exits 0 even when
  # nothing appears.
  #
  # The transient on lives in niri's memory. Reloading a config whose outputs
  # section changed drops it, leaving the panel lit and unmapped until the next
  # press; the same is true after a niri restart, except startup blanks it.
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
          SCREENPAD_LIT=${toString lit}
          SCREENPAD_BLANKED=${toString blanked}
          POWER_SCRIPT=${lib.escapeShellArg powerScript}
        ''
        + builtins.readFile ./toggle.sh;
      };

  # The panel's OSD command. The shared OSD mechanics (the lock and the
  # brightness reporter) belong to apps/niri/osd.nix, which serves every
  # device, so it passes them in; the device and the kind are named here.
  osd =
    { takeLock, report }:
    pkgs.writeShellScriptBin "osd-screenpad" ''
      ${takeLock}
      ${report "screenpad" " -d ${lib.escapeShellArg device}"}
    '';

  # The bind fragments. binds.nix stays the one place that lists every keybind
  # and merges these under the contract's guard; the niri action constructors
  # and the OSD package come from it.
  binds =
    { actions, osdCommand }:
    {
      # A second press is dropped, not queued: a held key would otherwise stack
      # toggles and leave the panel in a random state. The script takes the
      # same lock.
      "Mod+1" = {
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
