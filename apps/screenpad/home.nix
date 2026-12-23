# The home half of the screenpad app: the user-facing switch on PATH, so
# `screenpad-toggle off` works from a terminal as well as from Mod+1. The niri
# binds, OSD command, and startup blank are wired by apps/niri, which imports
# the shared contract directly.
{
  lib,
  pkgs,
  hostConfig,
  ...
}:
let
  screenpad = import ./default.nix { inherit lib pkgs hostConfig; };
in
lib.mkIf screenpad.enabled {
  home.packages = [ screenpad.toggle ];
}
