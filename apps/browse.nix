# OpenCode Browse (github.com/anomalyco/browse): the `browse` MCP server and
# relay that let agents drive a real browser. Numtide's llm-agents package,
# like OpenCode's in apps/opencode.nix: built against their pinned nixpkgs
# and published to their cache, and the pin already moves daily through
# `dailyUpdate.pins`, so Browse moves with it. Their package wraps
# OPENCODE_BROWSER_AUTO_UPDATE=off: the store binary cannot self-update.
#
# Not jailed: OpenCode launches it in-process-domain as a stdio MCP server,
# same trust class as OpenCode itself, and it must bind a localhost relay,
# keep state under ~/.local/share/browse, and launch the browser.
#
# Zen is reached over WebDriver BiDi (Firefox beta), not the Chromium
# extension. Connect it once, when ready for Zen to restart (tabs restore,
# private windows do not). Quit Zen first (Ctrl+Q): --relaunch only waits
# 60 s for a manual quit, it does not kill Zen itself:
#   browse firefox --app ~/.nix-profile/bin/zen-beta \
#     --profile ~/.config/zen/gadb4zrf.'Default Profile' --relaunch
# The explicit --profile is needed: the nix zen-beta wrapper sets
# MOZ_LEGACY_PROFILES=1, so its profile lives in ~/.config/zen, but browse
# only scans ~/.zen (and the Flatpak path) for Zen profiles and otherwise
# reports "Zen has no profile yet". An explicit path is recorded, so later
# plain `browse firefox` runs find it. Refresh the folder name if the
# profile is ever recreated. Then `browse status` should list Zen.
{ llm-agents, ... }:
let
  browse = llm-agents.opencode-browse;
in
{
  home.packages = [ browse ];

  programs.opencode.settings.mcp.browse = {
    type = "local";
    command = [
      "${browse}/bin/browse"
      "mcp"
    ];
    enabled = true;
  };
}
