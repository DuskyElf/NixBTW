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
  pkgs,
  pkgs-unstable-small-daily,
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

  services.custom-tooling = {
    enable = true;

    # The agent whole: the pi wrapper plus every runtime tool the agent
    # project spawns, declared in the agent repo nix/package.nix. Pi comes
    # from the unstable-small-daily pin because stable carries a Pi below
    # the 0.81 floor the package enforces. Orca comes from the llm-agents
    # pin this host already carries for apps/orca. The Ardia app comes
    # through the agent pin's own ardia input (the official flake, rev
    # pinned in the agent repo), so a submodule bump moves app and
    # whole together and no pin here can drift from it. With it set, the
    # profile-installed agent whole carries the app on its PATH behind
    # the CLI, and apps/ardia.nix points its one desktop entry at this
    # same derivation.
    agent.enable = true;
    piPackage = pkgs-unstable-small-daily.pi-coding-agent;
    orcaPackage = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.orca;
    ardiaPackage = inputs.agent.inputs.ardia.packages.${pkgs.stdenv.hostPlatform.system}.ardia;
  };
}
