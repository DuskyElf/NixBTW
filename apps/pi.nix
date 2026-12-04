# Pi, the coding agent (pi.dev), on a host where T3 Code runs it. T3's Pi
# provider does not embed the agent: it installs the pi-acp adapter from the
# ACP registry and that adapter spawns `pi --mode rpc`, so the CLI has to be on
# the server's PATH. Pi's own config and login are one-time state in ~/.pi and
# stay app-owned; `pi auth login` is where that lives.
#
# The package comes from stable 26.11, which carries 1.6.0. The assertion is a
# floor, not a live check: T3 fetches the adapter from the ACP registry at
# runtime, so an adapter that moves past this host's pi shows up as a failed Pi
# provider health check, not here.
{
  lib,
  pkgs,
  ...
}:
{
  assertions = [
    {
      assertion = lib.versionAtLeast pkgs.pi-coding-agent.version "0.81";
      message = "pi-acp needs pi 0.81 or newer, and this host's stable is older; run `tack update nixpkgs-stable`";
    }
  ];

  home.packages = [ pkgs.pi-coding-agent ];
}
