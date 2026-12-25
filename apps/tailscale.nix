# Operator comes from host data (can manage serve/funnel without sudo).
# Login is one-time state in /var/lib/tailscale: `sudo tailscale up` once.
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
