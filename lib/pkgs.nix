# The nixpkgs instances this flake needs, one per role.
{ inputs }:
let
  system = "x86_64-linux";

  # `overlays` is a top level argument to `import`, not a config key: inside
  # `config` it is ignored without a warning.
  overlays = [
    (import ./overlays/perl-cpants.nix)
    inputs.obsidian-extensions.overlays.default
  ];

  # What this machine's own packages get.
  config = {
    allowUnfree = true;
  };

  # The kernel toolchain's config on purpose: no overlays. A new perl5
  # derivation here would change the kernel derivation, the signed cache would
  # miss, and the laptop would compile a kernel for two hours.
  kernelConfig = {
    allowUnfree = true;
  };
in
{
  inherit system;

  # Stable base for machine packages, moves daily.
  stable = import inputs.nixpkgs-stable {
    inherit system overlays config;
  };

  # Kernel source only, moves by kernel CI.
  kernel-update = import inputs.nixpkgs-kernel-update {
    inherit system;
    config = kernelConfig;
  };

  # Frozen newer tools missing in stable, moves by hand.
  unstable-frozen = import inputs.nixpkgs-unstable-frozen {
    inherit system;
    config.allowUnfree = true;
  };
  # Fast daily tools, moves daily on the laptop.
  unstable-small-daily = inputs.nixpkgs-unstable-small-daily.legacyPackages.${system};

  # Our nixpkgs fork, only for the packages no channel carries yet
  # (currently voxtype with the realtime patch). Locked rev, moved by hand.
  voxtype-fork = inputs.nixpkgs-voxtype-fork.legacyPackages.${system};
}
