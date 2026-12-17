# Orca, the Stably AI desktop agent IDE, from the numtide/llm-agents.nix
# flake (the llm-agents pin in .tack/pins.toml), not from nixpkgs. It is
# installed plain, not jailed: Orca spawns coding agents and the tools they
# call (git, ssh, terminals) across the home directory, so a jail here
# would need broad readwrite binds that defeat the point. First run,
# sign-in and onboarding are app-owned state under ~/.config.
{
  pkgs,
  inputs,
  ...
}:
let
  orca = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.orca;
in
{
  home.packages = [ orca ];
}
