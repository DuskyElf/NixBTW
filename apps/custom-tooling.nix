# The agent repo's custom-tooling service. This wrapper imports the module
# the agent repo ships through the `agent` tack pin and enables it here. The
# pin names the agent rev in github, so every box and CI build the same module.
# Agent edits reach a machine only after a push, a reviewed rev edit in
# .tack/pins.toml, and `tack update agent`. The current module runs one local
# service; the client and the service share its socket, with no role and no
# ssh tunnel.
{ inputs, ... }:
{
  imports = [ inputs.agent.homeManagerModules.default ];

  services.custom-tooling.enable = true;
}
