# Flake-free entry for the switch helpers (ADR 0003): evaluates the working
# tree impurely, no store copy. flake.nix exposes the same sets for --flake.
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
