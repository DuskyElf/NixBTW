# The keybind power helper. apps/power/power.sh runs as root through NOPASSWD
# sudo, so the invariant is two parts: an immutable body and pinned command
# lookups. The activation script links this store copy into /usr/local/sbin,
# which is the only path sudo matches, and runtimeInputs means sudo's inherited
# caller PATH cannot shadow a tool. writeShellApplication emits a directory, so
# link its /bin/power.sh, not it. Edits to apps/power/power.sh only reach root on
# the next nixos-rebuild; the file is store-pinned and not linked live anywhere,
# because sudo matches only the /usr/local/sbin path.
#
# A mode press does not run the long switch in the keybind shell. power.sh
# writes the starting record to the status file and starts
# power-mode@<mode>.service with --no-block, a root oneshot whose ExecStart is
# this same store script with --apply. Systemd owns the single instance (the
# three template instances conflict with each other) and the timeout kill of
# the whole control group at TimeoutStartSec. The reconciler in the script
# never removes, rescans, or unloads the dGPU: powersave unbinds it from the
# nvidia driver and verifies nvidia-smi sees no device, and performance
# reconciles it to bound plus loaded modules plus runtime PM on. The
# Quickshell power-mode pill watches the status file, so notify-send is not a
# runtime input. No mode touches voxtype. Screenpad stays a short direct write
# in the script and never goes through the service.
#
# This is a system app, so a host that has no keybinds and no battery does not
# list it and never installs the helper, the rule, or the service.
{
  lib,
  pkgs,
  hostConfig,
  ...
}:
let
  screenpad = import ./screenpad/default.nix { inherit lib pkgs hostConfig; };

  powerScript = pkgs.writeShellApplication {
    name = "power.sh";
    inheritPath = false;
    # The script owns its own nounset/pipefail, so the wrapper must not add a
    # second copy of them.
    bashOptions = [ ];
    runtimeInputs = [
      pkgs.auto-cpufreq
      pkgs.coreutils
      pkgs.findutils
      pkgs.gnugrep
      pkgs.kmod
      pkgs.systemd
      pkgs.util-linux
    ];
    # The screenpad contract owns the device, the backlight path, and the lit
    # and blanked values, so this root-only copy receives them instead of
    # spelling any of them itself. The NOPASSWD rule allows power.sh with any
    # arguments, and a device argument would let that rule blank any backlight
    # or poke any PCI device. The writable checkout copy has no baked values
    # and stays inert for both. No session user is baked here: root writes the
    # status file 0644 and the Quickshell pill reads it, so nothing in the
    # apply path runs a user-manager command.
    text = ''
      GPU_PCI_PATH=${
        lib.escapeShellArg (
          if hostConfig.hardware.gpu.pciPath == null then "" else hostConfig.hardware.gpu.pciPath
        )
      }
      SCREENPAD_DEVICE=${lib.escapeShellArg screenpad.device}
      SCREENPAD_BL_POWER=${lib.escapeShellArg screenpad.blPower}
      SCREENPAD_LIT=${toString screenpad.lit}
      SCREENPAD_BLANKED=${toString screenpad.blanked}
    ''
    + lib.removePrefix "#!/usr/bin/env bash\n" (builtins.readFile ./power/power.sh);
  };

  # One definition for the three modes. The instances conflict with each
  # other by name, so pressing a second mode stops the first unit instead of
  # running two switches at once. TimeoutStartSec is the outer bound: every
  # step inside the script carries its own shorter timeout, and on expiry
  # systemd kills the whole control group.
  powerModeService = {
    description = "Power mode switch (%i)";
    unitConfig.Conflicts = [
      "power-mode@powersave.service"
      "power-mode@performance.service"
      "power-mode@ultra-powersave.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${hostConfig.powerScriptPath} --apply %i";
      TimeoutStartSec = 90;
      KillMode = "control-group";
      Restart = "no";
      SyslogIdentifier = "power-mode";
    };
  };
in
{
  system.activationScripts.powerHelper = ''
    mkdir -p ${builtins.dirOf hostConfig.powerScriptPath}
    ln -sfn ${lib.getExe powerScript} ${hostConfig.powerScriptPath}
  '';

  # The template the starter path starts. No WantedBy: nothing starts it at
  # boot, only the keybind entry point does, through power.sh.
  systemd.services."power-mode@" = powerModeService;

  security.sudo.extraRules = [
    {
      users = [ hostConfig.user.name ];
      commands = [
        {
          command = hostConfig.powerScriptPath;
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];

  # Disable the credential cache: a fresh sudo timestamp (e.g. from a rebuild)
  # would otherwise let anything running as the login user `sudo -n <anything>`
  # within the window. The NOPASSWD keybind rule above is unaffected, but every
  # other sudo invocation still prompts (timestamp_timeout=0 in base/core.nix).
}
