# OpenCode (opencode.ai). The home-manager module writes the package and
# owns the global config dir (~/.config/opencode); auth and login state
# stay app-owned, and nothing here logs the owner into anything.
#
# Numtide's llm-agents package rather than nixpkgs: theirs is upstream's
# own binary, published to the Numtide binary cache, so a daily pin move
# downloads instead of fetching every npm dependency and compiling here
# (the nixpkgs source build took about 20 minutes on a cache miss).
# The llm-agents pin moves daily through `dailyUpdate.pins`, so OpenCode
# moves with the daily run. Trade: binaryNativeCode provenance instead of
# a local source build.
{
  config,
  hostConfig,
  lib,
  pkgs,
  llm-agents,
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
    package = llm-agents.opencode;

    # OpenCode 2 reads cli.json, not tui.json. Stylix's opencode target
    # still sets tui.theme (and generates themes.stylix, which we keep),
    # so clear tui with mkForce and select that same theme through cli.
    cli.theme.name = "stylix";
    tui = lib.mkForce { };
  };

  # zsh starts too slowly for one-shot agent commands, so OpenCode's shell
  # tool uses brush (Rust, Bash/POSIX-compatible) from opencode.jsonc;
  # the interactive login shell stays zsh (hosts/asus/config.nix).
  home.packages = [ pkgs.brush ];

  # Global config, linked live from the checkout so an edit needs no switch.
  # Keep this out of programs.opencode.settings: Home Manager would generate
  # opencode.json, and OpenCode edits to that file would not survive a switch.
  xdg.configFile."opencode/opencode.jsonc".source =
    config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/opencode/opencode.jsonc";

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
