# Video editing: Kdenlive (GUI timeline editor) and auto-editor (CLI,
# cuts silences/gaps from video). `pkgs` here is the stable pin: mkHost
# passes pkgs.stable to the home-manager configuration.
{ pkgs, ... }:
{
  home.packages = with pkgs; [
    kdePackages.kdenlive
    auto-editor
  ];
}
