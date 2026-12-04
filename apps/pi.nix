# Pi, the coding agent (pi.dev), on a host where T3 Code runs it. T3's Pi
# provider does not embed the agent: it installs the pi-acp adapter from the
# ACP registry and that adapter spawns `pi --mode rpc`, so the CLI has to be on
# the server's PATH. Pi's own config and login are one-time state in ~/.pi and
# stay app-owned; `pi auth login` is where that lives.
#
# nixpkgs-unstable-small-daily rather than stable: pi-acp requires pi 0.81 or newer, and
# stable 26.05 carries 0.75.4. Both hosts move the fast pin daily through their
# `dailyUpdate.pins`, so the agent CLIs move with the daily run: move the pin
# with `tack update nixpkgs-unstable-small-daily` when T3's Pi health check or `pi --version` shows a pi
# below the adapter's floor. The assertion is a floor, not a live check:
# T3 fetches the adapter from the ACP registry at runtime, so an adapter that
# moves past this host's frozen pi shows up as a failed Pi provider health
# check, not here.
{
  lib,
  pkgs-unstable-small-daily,
  ...
}:
{
  assertions = [
    {
      assertion = lib.versionAtLeast pkgs-unstable-small-daily.pi-coding-agent.version "0.81";
      message = "pi-acp needs pi 0.81 or newer, and nixpkgs-unstable-small-daily on this host is older; move that pin with `tack update nixpkgs-unstable-small-daily`";
    }
  ];

  home.packages = [ pkgs-unstable-small-daily.pi-coding-agent ];
}
