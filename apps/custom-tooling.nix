# The agent repo's custom-tooling client and ssh tunnel, on a compute host.
# The service itself stays on homelab as the single authority. This wrapper
# only imports the module the agent repo ships, through the `agent` tack
# pin, and sets it from hostConfig. The pin is a local path to the agent
# checkout at ~/.pi/agent for now. It swaps to the github repo when the
# workflow goes public, with no change here.
#
# Homelab does not import this module yet. Its host switch and the gcroot
# retirement are a separate step, so nothing here changes that box.
#
# CI excludes the agent pin, because the local path exists only on
# DuskyElf's boxes. Without the pin or the checkout this module is a no-op,
# so pure flake evals that never need custom-tooling still answer.
{
  hostConfig,
  inputs,
  lib,
  ...
}:
let
  localAgent = inputs ? agent && builtins.pathExists "/home/duskyelf/.pi/agent";
in
lib.optionalAttrs localAgent {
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
