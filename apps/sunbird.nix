# Sunbird from its pin's patcher package (no upstream module). Its launcher
# finds Discord via `discord-phoenix` on PATH, fed by apps/discord-phoenix.
{
  inputs,
  pkgs,
  ...
}:
{
  home.packages = [
    inputs.sunbird.packages.${pkgs.stdenv.hostPlatform.system}.patcher
  ];
}
