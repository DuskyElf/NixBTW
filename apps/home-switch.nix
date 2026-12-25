# Live-links hm-switch.sh from this checkout, so edits need no rebuild; only
# daily-update hosts need it. Generation/activated semantics: ADR 0014.
{
  config,
  hostConfig,
  ...
}:
{
  xdg.configFile."scripts/hm-switch.sh".source =
    config.lib.file.mkOutOfStoreSymlink "${hostConfig.dotsDir}/apps/home-switch/hm-switch.sh";

  # Drop a dangling pre-move symlink at that path, or linkGeneration's
  # mkdir -p fails on it. A real directory is left alone.
  home.activation.dropStaleScriptsLink = config.lib.dag.entryBefore [ "linkGeneration" ] ''
    stale=$(readlink "$HOME/.config/scripts" 2>/dev/null || true)
    if [ -n "$stale" ]; then
      run rm -f "$HOME/.config/scripts"
    fi
  '';
}
