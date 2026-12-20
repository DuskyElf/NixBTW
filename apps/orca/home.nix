# Orca, the Stably AI desktop agent IDE, from the numtide/llm-agents.nix
# flake (the llm-agents pin in .tack/pins.toml), not from nixpkgs. It is
# installed plain, not jailed: Orca spawns coding agents and the tools they
# call (git, ssh, terminals) across the home directory, so a jail here
# would need broad readwrite binds that defeat the point. First run,
# sign-in and onboarding are app-owned state under ~/.config.
#
# The orca-ide binary no longer sits in home.packages here. The agent
# whole in the agent repo nix/package.nix carries it as the orcaCli input,
# and apps/custom-tooling.nix passes this host's llm-agents orca package
# into services.custom-tooling.orcaPackage, so one pin feeds both.
{
  ...
}:
{
}
