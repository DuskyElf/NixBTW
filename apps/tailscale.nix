# Tailscale on every machine, for ssh and the custom-tooling tunnel between
# them. The daemon is the same on both. Who may operate it is host data
# (tailscale.operator in lib/host.nix), because the operator can manage serve
# and funnel targets without sudo.
#
# The node's own login is one-time state in /var/lib/tailscale: it cannot be
# declared here, and a fresh install stays logged out until somebody runs
# `sudo tailscale up`. Which service rides the tailnet is the app's own file,
# not this one.
{
  lib,
  hostConfig,
  ...
}:
{
  services.tailscale = {
    enable = true;
    openFirewall = true;
    extraSetFlags = lib.optionals hostConfig.tailscale.operator [
      "--operator=${hostConfig.user.name}"
    ];
  };
}
