# Obsidian from the hand-moved frozen pin, since stable does not carry the
# version we want.
{ pkgs-unstable-frozen, ... }:
{
  home.packages = [ pkgs-unstable-frozen.obsidian ];
}
