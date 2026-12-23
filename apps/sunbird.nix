# Sunbird, a client mod for Discord Phoenix, from its own flake (the sunbird
# pin in .tack/pins.toml). Upstream ships no home-manager or NixOS module, so
# the pin's patcher package is the install: it is the flake's default and the
# CLI upstream documents for `nix build`.
#
# The desktop mod on Linux is not this package. Upstream's installer script
# downloads Discord Phoenix and the loader into ~/.local/share/sunbird and
# updates them from there, so nothing here starts Discord with the mod loaded.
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
