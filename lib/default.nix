# The internals both entry points share: nixpkgs instances, the jail wrapper,
# the kernel selection, the host builder, and the host list. flake.nix and
# nix/entry.nix import this and only wire outputs.
{ inputs }:
let
  pkgs = import ./pkgs.nix { inherit inputs; };
  jail =
    (import ./jail.nix {
      pkgs = pkgs.stable;
      jail-nix = inputs.jail-nix;
    }).jail;
  kernel = import ./kernel.nix { pkgs-kernel-update = pkgs.kernel-update; };
  lib = inputs.nixpkgs-stable.lib;

  # Every directory under hosts/ is one machine. The directory name is what is
  # read from the host file, hostConfig.hostName is what the outputs are keyed
  # by. readDir skips the files there (READMEs, patches) and attrNames sorts,
  # so a new host is a hosts/<name>/ directory and nothing else.
  hostNames = builtins.attrNames (
    lib.filterAttrs (name: type: type == "directory" && !(lib.hasPrefix "." name)) (
      builtins.readDir ../hosts
    )
  );
  mkHost = import ./mkHost.nix {
    inherit
      inputs
      pkgs
      jail
      kernel
      ;
  };
in
{
  inherit
    pkgs
    jail
    kernel
    mkHost
    ;

  hosts = map (name: mkHost { host = import (../hosts + "/${name}"); }) hostNames;
}
