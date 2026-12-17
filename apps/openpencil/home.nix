# OpenPencil desktop app, patched from upstream's official AppImage.
#
# The raw AppImage cannot run on NixOS. It fails with the stub-ld error
# because its interpreter path does not exist here. pkgs/openpencil patches
# the identical official binary so it runs. The CLI stays the npm
# @open-pencil/cli package and is not installed by this module.
{ pkgs, ... }:
let
  openpencil = import ../../pkgs/openpencil { inherit pkgs; };
in
{
  home.packages = [ openpencil ];
}
