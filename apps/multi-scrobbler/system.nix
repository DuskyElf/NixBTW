# The tailnet half of multi-scrobbler: the dashboard and the WebScrobbler
# webhook listen on 9078 (apps/multi-scrobbler/home.nix), and only the
# tailnet may reach them. The laptop's browser posts to
# http://homelab:9078/api/webscrobbler over MagicDNS, so the LAN stays closed
# the way the laptop's own sshd policy keeps it.
{
  config,
  lib,
  ...
}:
{
  # interfaceName has a value whether or not tailscale runs, so the rule is
  # gated on the service: a host without it has no tailnet interface at all.
  networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts =
    lib.mkIf config.services.tailscale.enable
      [ 9078 ];
}
