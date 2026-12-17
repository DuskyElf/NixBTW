# The home half of the homelab box. It is reached over ssh and has no desktop,
# so this is the whole home configuration beyond base/home.nix: a git identity
# for the account, plus the credential helper the agent pushes over https with.
# gh is on this account's profile for tack's token handoff and the helper below;
# apps/git.nix is the laptop's module and drags the jailed gh and worktrunk,
# which this box leaves off.
{
  hostConfig,
  pkgs,
  ...
}:
{
  home.packages = [ pkgs.gh ];

  programs.git = {
    enable = true;
    settings = {
      # This box's agent pushes over https, and `gh auth setup-git` cannot add
      # the helper itself: it writes ~/.config/git/config, which home-manager
      # links into the store read-only. Declared here and not in base/home.nix
      # because the laptop's gh is jailed by apps/git.nix, and pointing a
      # credential helper at the unjailed store gh would walk around that.
      credential."https://github.com".helper = "!${pkgs.gh}/bin/gh auth git-credential";
      # A clone with ssh push URLs (github, codeberg, tangled) cannot push from
      # this box, which has no ssh key and no host keys for any of the three, so
      # `git push` dies at host key verification before auth. Rewrite the github
      # shapes to https, where the helper above answers. Codeberg and tangled are
      # left alone because they would need their own keys; the clone's pushurl is
      # pinned to github so a plain push does not try them and report a
      # half-failure.
      url."https://github.com/".insteadOf = [
        "git@github.com:"
        "ssh://git@github.com/"
      ];
      user = {
        name = hostConfig.user.git.name;
        email = hostConfig.user.git.email;
      };
      init.defaultBranch = "main";
    };
  };
}
