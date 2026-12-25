# The flake-free entry point for the switch helpers.
#
# `import ./.tack` reads the pin lock straight off disk, so this file is
# evaluated impurely against the working tree: uncommitted edits apply and
# nothing is copied to the store. That is why there is no deploy wrapper.
#
#   nixos-rebuild switch --no-flake -f nix/entry.nix -A nixos.asus
#   nix-instantiate nix/entry.nix -A 'home."duskyelf@asus".activationPackage'
#
# flake.nix exposes the same two sets for anything that asks with --flake.
let
  pins = import ../.tack { };
  dotfiles = import ../lib { inputs = pins; };
in
{
  nixos = builtins.listToAttrs (
    map (host: {
      name = host.hostConfig.hostName;
      value = host.nixos;
    }) dotfiles.hosts
  );

  home = builtins.listToAttrs (
    map (host: {
      name = "${host.hostConfig.user.name}@${host.hostConfig.hostName}";
      value = host.home;
    }) dotfiles.hosts
  );
}
