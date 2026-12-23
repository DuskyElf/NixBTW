# Discord Phoenix from this repo's own package (package.nix beside this
# file), built from the build upstream Sunbird pins. Sunbird's desktop
# launcher looks for `discord-phoenix` on PATH first and starts what it
# finds there, so the store binary is the one it launches.
{ pkgs, ... }:
{
  home.packages = [
    (pkgs.callPackage ./package.nix { })
  ];
}
