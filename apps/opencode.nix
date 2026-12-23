# OpenCode (opencode.ai), installed alongside Pi, not instead of it. The
# home-manager module writes the package and owns the global config dir
# (~/.config/opencode); auth and login state stay app-owned, like Pi's in
# apps/pi.nix, and nothing here logs the owner into anything.
#
# nixpkgs-unstable-small-daily rather than stable, for the same reason as
# Pi in apps/pi.nix: this is a fast-moving agent CLI and stable lags
# (measured at wiring time: stable 2.3.0, unstable-small-daily 2.6.6). The
# fast pin moves daily through `dailyUpdate.pins`, so OpenCode moves with
# the daily run.
{
  config,
  hostConfig,
  lib,
  pkgs-unstable-small-daily,
  ...
}:
# The skills links below point into the apps/pi/agent submodule. An empty
# checkout would leave dangling skill symlinks, so fail the switch here, at
# evaluation, instead of creating them, mirroring apps/pi.nix.
assert lib.assertMsg (builtins.pathExists ./pi/agent/skills) (
  "Pi agent submodule at apps/pi/agent is not checked out (apps/pi/agent/skills is missing); "
  + "run `git submodule update --init apps/pi/agent`"
);
{
  programs.opencode = {
    enable = true;
    package = pkgs-unstable-small-daily.opencode;
  };

  # Global instructions. OpenCode loads ~/.config/opencode/AGENTS.md in every
  # project; apps/opencode/AGENTS.md is derived from Pi's SYSTEM.md (owner,
  # working preferences, standing rules), with Pi-only tool mechanics
  # dropped. Linked live from the checkout, like tmux.conf in apps/tmux.nix,
  # so an edit needs no home switch. Deliberately not
  # programs.opencode.context, which would copy a file into the store.
  xdg.configFile."opencode/AGENTS.md".source =
    config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/opencode/AGENTS.md";

  # Skills. OpenCode searches ~/.config/opencode/skills plus the global
  # compatibility dirs ~/.claude/skills and ~/.agents/skills, so all three
  # link the one Pi skills tree (the apps/pi/agent submodule, already live
  # at ~/.pi/agent/skills through apps/pi.nix). Symlinking the populated
  # directory itself means a Pi skill update is an OpenCode skill update,
  # with no copy step.
  xdg.configFile."opencode/skills" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/pi/agent/skills";
  };

  home.file.".agents/skills" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/pi/agent/skills";
  };

  home.file.".claude/skills" = {
    recursive = true;
    source = config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/pi/agent/skills";
  };
}
