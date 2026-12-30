# Obsidian from the hand-moved frozen pin, since stable does not carry the
# version we want. Community plugins come from the obsidian-extensions overlay
# and are managed declaratively in the laptop's vault.
{ pkgs, pkgs-unstable-frozen, ... }:
{
  programs.obsidian = {
    enable = true;
    package = pkgs-unstable-frozen.obsidian;

    vaults."second-brain".target = "Projects/second-brain";

    defaultSettings = {
      # Carried over from the manually created vault's appearance.json.
      appearance.showRibbon = false;

      communityPlugins = [
        pkgs.obsidianPlugins.obsidian-local-rest-api
      ];
    };
  };
}
