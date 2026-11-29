# The home half of the homelab box. It is reached over ssh and has no desktop,
# so this is the whole home configuration beyond base/home.nix: a git identity
# for the account, plus the credential helper the agent pushes over https with.
# gh itself is already on the profile through apps/t3code/server.nix, which this
# host imports; apps/git.nix is the laptop's module and drags the jailed gh and
# worktrunk, which this box leaves off.
{
  hostConfig,
  pkgs,
  ...
}:
{
  programs.git = {
    enable = true;
    settings = {
      # This box's agent pushes over https, and `gh auth setup-git` cannot add
      # the helper itself: it writes ~/.config/git/config, which home-manager
      # links into the store read-only. Declared here and not in base/home.nix
      # because the laptop's gh is jailed by apps/git.nix, and pointing a
      # credential helper at the unjailed store gh would walk around that.
      credential."https://github.com".helper = "!${pkgs.gh}/bin/gh auth git-credential";
      user = {
        name = hostConfig.user.git.name;
        email = hostConfig.user.git.email;
      };
      init.defaultBranch = "main";
    };
  };
}
