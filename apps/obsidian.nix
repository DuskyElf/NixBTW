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
      appearance.showRibbon = true;

      communityPlugins = [
        pkgs.obsidianPlugins.obsidian-local-rest-api
        pkgs.obsidianPlugins.obsidian-kanban
      ];
    };
  };

  # Stylix otherwise injects a "Stylix Config" CSS snippet into every vault's
  # appearance.json, overriding Obsidian's built-in theme colors.
  stylix.targets.obsidian.enable = false;
}
