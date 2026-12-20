# Pi, the coding agent (pi.dev), installed here because Orca runs it. Orca
# spawns `pi --mode rpc` through its ACP setup, so the CLI has to be
# on PATH. ~/.pi/agent is the agent submodule working tree linked below.
# Pi's login and other one-time state in ~/.pi stay app-owned; `pi auth
# login` is where that lives.
#
# nixpkgs-unstable-small-daily rather than stable: pi-acp requires pi 0.81 or newer, and
# stable 26.05 carries 0.75.4. The fast pin moves daily through
# `dailyUpdate.pins`, so the agent CLIs move with the daily run: move the pin
# with `tack update nixpkgs-unstable-small-daily` when Orca's Pi health check or
# `pi --version` shows a pi below the adapter's floor. The assertion is a floor,
# not a live check: Orca fetches the adapter from the ACP registry at runtime,
# so an adapter that moves past this host's frozen pi shows up as a failed Pi
# provider health check, not here.
{
  config,
  hostConfig,
  lib,
  pkgs-unstable-small-daily,
  ...
}:
# The live link below points into the apps/pi/agent submodule. An empty
# checkout would leave a dangling ~/.pi/agent symlink, so fail the switch
# here, at evaluation, instead of creating it.
assert lib.assertMsg (builtins.pathExists ./pi/agent/flake.nix) (
  "Pi agent submodule at apps/pi/agent is not checked out (apps/pi/agent/flake.nix is missing); "
  + "run `git submodule update --init apps/pi/agent`"
);
{
  assertions = [
    {
      assertion = lib.versionAtLeast pkgs-unstable-small-daily.pi-coding-agent.version "0.81";
      message = "pi-acp needs pi 0.81 or newer, and nixpkgs-unstable-small-daily on this host is older; move that pin with `tack update nixpkgs-unstable-small-daily`";
    }
  ];

  # bubblewrap sits beside Pi because the jail-tools extension in the agent
  # submodule finds its bwrap binary in the profile bin dirs. Without this
  # package every jailed session fails startup before any tool can run.
  home.packages = [
    pkgs-unstable-small-daily.pi-coding-agent
    pkgs-unstable-small-daily.bubblewrap
  ];

  # Pi's config dir is the agent submodule working tree, linked live like
  # tmux.conf in apps/tmux.nix, so an edit there needs no home switch.
  home.file.".pi/agent".source =
    config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/pi/agent";
}
