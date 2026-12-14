# The agent repo's custom-tooling client and ssh tunnel, on a compute host.
# The service itself stays on homelab as the single authority. This wrapper
# only imports the module the agent repo ships, through the `agent` tack
# pin, and sets it from hostConfig. The pin is a local path to the agent
# checkout at ~/.pi/agent for now. It swaps to the github repo when the
# workflow goes public, with no change here.
#
# Homelab does not import this module yet. Its host switch and the gcroot
# retirement are a separate step, so nothing here changes that box.
{
  hostConfig,
  inputs,
  lib,
  ...
}:
{
  imports = [ inputs.agent.homeManagerModules.default ];

  services.custom-tooling = {
    enable = true;
    role = hostConfig.role;
    # The tunnel dials the homelab tailnet name, so a compute host works off
    # the LAN too. The ssh alias `homelab` stays on the LAN address on
    # purpose, as the recovery path when the tailnet is the thing that broke.
    remoteHost = lib.mkIf (hostConfig.role == "compute") "homelab.tail5dc115.ts.net";
  };
}
