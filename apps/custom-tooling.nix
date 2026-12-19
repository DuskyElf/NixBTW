# The agent repo's custom-tooling service. This wrapper imports the module
# the agent repo ships through the `agent` tack pin and enables it here. The
# pin is a path pin into the apps/pi/agent submodule, so a switch reads that
# working tree directly and an agent change reaches a machine through a
# reviewed submodule bump in this repo. The current module runs one local
# service; the client and the service share its socket, with no role and no
# ssh tunnel.
{
  inputs,
  lib,
  ...
}:
# An empty submodule has no flake.nix, and tack would then hand back an
# input with no homeManagerModules. Check the checkout first so the failure
# names the fix instead of a missing attribute.
assert lib.assertMsg
  (
    builtins.pathExists ./pi/agent/flake.nix
    && inputs.agent ? homeManagerModules
    && inputs.agent.homeManagerModules ? default
  )
  (
    "custom-tooling needs the Pi agent submodule at apps/pi/agent with a flake.nix "
    + "that exports homeManagerModules.default, and it is not checked out; "
    + "run `git submodule update --init apps/pi/agent`"
  );
{
  imports = [ inputs.agent.homeManagerModules.default ];

  services.custom-tooling.enable = true;
}
