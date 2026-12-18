# The agent repo's custom-tooling service. This wrapper imports the module
# the agent repo ships through the `agent` tack pin and enables it here. The
# pin fetches the agent repo from github at the locked rev, so every box and
# CI build the same module. Local agent edits take effect only after a push
# there and a tack update. The current module runs one local service; the
# client and the service share its socket, with no role and no ssh tunnel.
{ inputs, ... }:
{
  imports = [ inputs.agent.homeManagerModules.default ];

  services.custom-tooling.enable = true;
}
