# System half of the daily update; see docs/adr/0010 and 0011. The user half
# and run itself are apps/daily-update/{home.nix,daily-update.sh}.
{
  config,
  pkgs,
  hostConfig,
  ...
}:
let
  daily = hostConfig.dailyUpdate;

  # Runs through sudo, so the body is immutable and file/attribute fixed: the
  # account can ask for this rebuild but cannot point it elsewhere. It still
  # evaluates the login user's checkout, same power as a hand rebuild minus the
  # password (ADR 0010). Do not add another password-free root path without the
  # same reasoning beside it. A --target-host run cannot take this lock; ssh in.
  systemSwitch = pkgs.writeShellScript "nixos-switch.sh" ''
    set -euo pipefail
    # Pin PATH (sudo keeps the caller's; no secure_path) and stay out of the
    # checkout being evaluated.
    export PATH=/run/current-system/sw/bin
    cd /root
    # Serialise: overlapping runs share one transient switch unit, and the loser
    # aborts after activation, reporting a failure that did not occur. `>>`
    # never recreates (the lock is the inode) and 0600 stops another account
    # holding it via a read-only descriptor; tmpfiles below re-asserts the mode.
    if [ ! -e /run/nixos-switch.lock ]; then
      (umask 077; : >>/run/nixos-switch.lock)
    fi
    exec 9>>/run/nixos-switch.lock
    if ! ${pkgs.util-linux}/bin/flock -n 9; then
      echo "nixos-switch: another switch is running, waiting for it" >&2
      ${pkgs.util-linux}/bin/flock -w 3600 9 || {
        echo "nixos-switch: another switch has held the lock for an hour" >&2
        exit 1
      }
    fi
    exec /run/current-system/sw/bin/nixos-rebuild switch \
      --no-flake \
      --file ${hostConfig.dotsDir}/nix/entry.nix \
      --attr nixos.${hostConfig.hostName} \
      --cores ${toString daily.cores}
  '';

  # Takes no arguments and decides itself: reboots only when the installed
  # kernel differs from the booted one, which is what keeps the grant narrow.
  rebootIfNewKernel = pkgs.writeShellScript "reboot-if-new-kernel.sh" ''
    set -euo pipefail
    export PATH=/run/current-system/sw/bin
    if ! booted=$(readlink /run/booted-system/kernel); then
      echo "reboot-if-new-kernel: no /run/booted-system/kernel to compare" >&2
      exit 1
    fi
    if ! current=$(readlink /run/current-system/kernel); then
      echo "reboot-if-new-kernel: no /run/current-system/kernel to compare" >&2
      exit 1
    fi
    if [ "$booted" = "$current" ]; then
      echo "reboot-if-new-kernel: the booted kernel is the installed one"
      exit 0
    fi
    echo "reboot-if-new-kernel: rebooting into $current"
    systemctl reboot
  '';
in
{
  # Fires on the gcRequest marker, right after the switch, not on a timer. Two
  # days: daily lock moves turn over large closures, so older than one spare
  # rollback generation is dead weight. Referenced paths (incl. pinned
  # devshells) survive regardless of age.
  systemd.services.nix-gc-root = {
    description = "Nix garbage collector for root's profiles";
    serviceConfig = {
      Type = "oneshot";
      Nice = 19;
      IOSchedulingClass = "idle";
      CPUSchedulingPolicy = "idle";
      # Hang guard for a first run after a long gap, not a work limit.
      TimeoutStartSec = "1h";
    };
    script = ''
      exec ${config.nix.package}/bin/nix-collect-garbage --delete-older-than 2d
    '';
  };

  # No store optimiser: measured saving nothing, and its .tmp-link-* entries
  # wake auto-cpufreq's watcher (ADR 0011). If the marker ever stops, root
  # generations stop being pruned.
  systemd.paths.nix-gc-root = {
    description = "Root store collection after the daily update";
    wantedBy = [ "multi-user.target" ];
    # Same gcRequest the user half writes, so the halves cannot drift. A
    # user-writable trigger is the price of no sudo; worst case it runs today's
    # idempotent collection a few hours early.
    pathConfig.PathChanged = hostConfig.gcRequest;
  };

  # Re-asserts the lock's 0600 at boot (the only time tmpfiles runs).
  systemd.tmpfiles.rules = [ "f /run/nixos-switch.lock 0600 root root -" ];

  system.activationScripts.sbinHelpers = ''
    mkdir -p ${builtins.dirOf hostConfig.systemSwitchPath}
    ln -sfn ${systemSwitch} ${hostConfig.systemSwitchPath}
    ln -sfn ${rebootIfNewKernel} ${hostConfig.rebootIfNewKernelPath}
  '';

  security.sudo.extraRules = [
    {
      users = [ hostConfig.user.name ];
      commands = [
        {
          # "" allows no arguments (a bare path would let any through).
          command = ''${hostConfig.systemSwitchPath} ""'';
          options = [ "NOPASSWD" ];
        }
        {
          # Grants only "finish an update" (pending kernel), not a standing reboot.
          command = ''${hostConfig.rebootIfNewKernelPath} ""'';
          options = [ "NOPASSWD" ];
        }
      ];
    }
  ];
}
