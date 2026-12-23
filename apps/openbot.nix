# OpenBot, a local-first multi-agent desktop workspace, from its own flake
# (the openbot pin in .tack/pins.toml). Upstream ships no home-manager or
# NixOS module, so the pin's openbot package is the install: it is the
# flake's default and the package upstream documents for `nix profile
# install`. On Linux that package is a buildFHSEnv around the release
# AppImage, with the remote desktop runtime removed.
#
# No jail wrapping, matching the sunbird precedent this follows. The app
# spawns the locally installed agent CLIs (Codex, Claude Code and friends)
# with full host access by design, and writes that access and its own
# state under the home directory, so a sandbox around the launcher would
# only break the agents it exists to run.
{
  inputs,
  pkgs,
  ...
}:
{
  home.packages = [
    inputs.openbot.packages.${pkgs.stdenv.hostPlatform.system}.openbot
  ];
}
