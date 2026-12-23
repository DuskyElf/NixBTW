# Sunbird, a client mod for Discord Phoenix, from its own flake (the sunbird
# pin in .tack/pins.toml). Upstream ships no home-manager or NixOS module, so
# the pin's patcher package is the install: it is the flake's default and the
# CLI upstream documents for `nix build`.
#
# The desktop mod on Linux is not this package either. Upstream's desktop
# launcher keeps the loader in ~/.local/share/sunbird and updates it from
# there, and it finds Discord by looking for `discord-phoenix` on PATH
# first. apps/discord-phoenix puts the Nix-built Phoenix there, so that is
# the copy the launcher starts.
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
