# OpenCode (opencode.ai). The home-manager module writes the package and
# owns the global config dir (~/.config/opencode); auth and login state
# stay app-owned, and nothing here logs the owner into anything.
#
# nixpkgs-unstable-small-daily rather than stable: this is a fast-moving
# agent CLI and stable lags (measured at wiring time: stable 2.3.0,
# unstable-small-daily 2.6.6). The fast pin moves daily through
# `dailyUpdate.pins`, so OpenCode moves with the daily run.
{
  config,
  hostConfig,
  lib,
  pkgs-unstable-small-daily,
  ...
}:
# OpenCode skills live in ./opencode/skills (this repo). Fail evaluation
# if that tree is missing, instead of creating dangling symlinks at
# switch time.
assert lib.assertMsg (builtins.pathExists ./opencode/skills) (
  "OpenCode skills at apps/opencode/skills are missing"
);
{
  programs.opencode = {
    enable = true;
    package = pkgs-unstable-small-daily.opencode;

    # OpenCode 2 reads cli.json, not tui.json. Stylix's opencode target
    # still sets tui.theme (and generates themes.stylix, which we keep),
    # so clear tui with mkForce and select that same theme through cli.
    cli.theme.name = "stylix";
    tui = lib.mkForce { };
  };

  # Global instructions. OpenCode loads ~/.config/opencode/AGENTS.md in every
  # project. Linked live from the checkout, like tmux.conf in apps/tmux.nix,
  # so an edit needs no home switch. Deliberately not
  # programs.opencode.context, which would copy a file into the store.
  xdg.configFile."opencode/AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/opencode/AGENTS.md";

  # Skills. OpenCode searches ~/.config/opencode/skills plus the global
  # compatibility dirs ~/.claude/skills and ~/.agents/skills.
  # ~/.config/opencode/skills is OpenCode's own tree (apps/opencode/skills).
  # The compatibility dirs link the same tree, since OpenCode also
  # searches them.
  xdg.configFile."opencode/skills" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/opencode/skills";
  };

  home.file.".agents/skills" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/opencode/skills";
  };

  home.file.".claude/skills" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/opencode/skills";
  };
}
