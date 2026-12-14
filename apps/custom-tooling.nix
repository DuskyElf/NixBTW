# The agent repo's custom-tooling client and ssh tunnel, on a compute host.
# The service itself stays on homelab as the single authority. This wrapper
# only imports the module the agent repo ships, through the `agent` tack
# pin, and sets it from hostConfig. The pin fetches the agent repo from
# github at the locked rev, so every box and CI build the same module.
# Local agent edits take effect only after a push there and a tack update.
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
