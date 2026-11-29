# Public recipe for the private deploy wrapper. lib/deploy/bootstrap.sh
# substitutes @ROOT@ with the checkout path and locks it; the generated
# deploy-system/ stays gitignored, along with its lock. It is its own git repo,
# pushed to the private NixBTW-deploy remote. Each machine's daily run commits
# the lock it moved in its own checkout; pushing that repo is the user's.
{
  description = "Local deploy wrapper for @ROOT@";

  inputs = {
    # A git flake, so what it pins is a commit: untracked files do not exist for
    # it, the checkout's own gitignored flake.lock included. Every switch
    # overrides this input with path:<checkout> so the live tree wins, which is
    # what lets an uncommitted edit and the lock the daily run writes be part of
    # the build.
    my-dotfiles.url = "git+file://@ROOT@?shallow=1";

    nixpkgs.url = "nixpkgs/nixos-26.05";
    nixpkgs-unstable.url = "nixpkgs/nixos-unstable";
    nixpkgs-unstable-small.url = "nixpkgs/nixos-unstable-small";
    jail-nix.url = "sourcehut:~alexdavid/jail.nix";
    disko.url = "github:nix-community/disko";
    home-manager.url = "github:nix-community/home-manager/release-26.05";
    stylix.url = "github:nix-community/stylix/release-26.05";
    niri.url = "github:sodiboo/niri-flake";
    neovimBTW.url = "git+file://@ROOT@/apps/nvim/neovimBTW";
    wallpaper-guardian.url = "git+file://@ROOT@/apps/wallpaper/wallpaper-guardian";
    zen-browser.url = "github:0xc000022070/zen-browser-flake/beta";
    voxtype.url = "github:peteonrails/voxtype/v1.1.1";

    # Do not follow-override nixpkgs-fast-release. The kernel cache is built
    # from the rev pinned in the public flake.nix, so overriding it here would
    # make local builds miss the cache.
    my-dotfiles.inputs.nixpkgs.follows = "nixpkgs";
    my-dotfiles.inputs.nixpkgs-unstable.follows = "nixpkgs-unstable";
    my-dotfiles.inputs.nixpkgs-unstable-small.follows = "nixpkgs-unstable-small";
    my-dotfiles.inputs.jail-nix.follows = "jail-nix";
    my-dotfiles.inputs.disko.follows = "disko";
    my-dotfiles.inputs.home-manager.follows = "home-manager";
    my-dotfiles.inputs.stylix.follows = "stylix";
    my-dotfiles.inputs.niri.follows = "niri";
    my-dotfiles.inputs.neovimBTW.follows = "neovimBTW";
    my-dotfiles.inputs.wallpaper-guardian.follows = "wallpaper-guardian";
    my-dotfiles.inputs.zen-browser.follows = "zen-browser";
    my-dotfiles.inputs.voxtype.follows = "voxtype";
    disko.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    stylix.inputs.nixpkgs.follows = "nixpkgs";
    neovimBTW.inputs.nixpkgs.follows = "nixpkgs";
    wallpaper-guardian.inputs.nixpkgs.follows = "nixpkgs";
    niri.inputs.nixpkgs.follows = "nixpkgs-unstable";
    zen-browser.inputs.nixpkgs.follows = "nixpkgs-unstable";
    zen-browser.inputs.home-manager.follows = "home-manager";
    voxtype.inputs.nixpkgs.follows = "nixpkgs-unstable-small";
  };

  outputs =
    { self, my-dotfiles, ... }:
    {
      nixosConfigurations = my-dotfiles.nixosConfigurations;
      homeConfigurations = my-dotfiles.homeConfigurations;
    };
}
