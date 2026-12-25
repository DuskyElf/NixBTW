# Root keybind helper, store-pinned into the only path sudo matches (ADR 0010);
# edits to apps/power/power.sh reach root only on the next rebuild. Screenpad is
# a short direct write here, never through the service (ADR 0015).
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
    # Screenpad device/values baked in (ADR 0015): the NOPASSWD rule allows any
    # arguments, so a device argument could blank any backlight or poke any PCI
    # device. Root writes the status file 0644 for the Quickshell pill to read.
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

  # Instances conflict by name (one switch at a time); TimeoutStartSec kills
  # the whole control group when the script's inner timeouts are exceeded.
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

  # No WantedBy: only the keybind starter path starts this.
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

  # timestamp_timeout=0 lives in base/core.nix; this rule is unaffected by it.
}
