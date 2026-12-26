# This laptop's opt-in list; split apps get one import per half. Not a
# template: values here describe one UX581GV (mkHost joins base+apps).
{
  config = [ ./config.nix ];
  system = [
    ../../base/workstation.nix
    ./system.nix
    ./kernel.nix

    ../../apps/auto-cpufreq.nix
    ../../apps/niri/system.nix
    ../../apps/keyd.nix
    ../../apps/tailscale.nix
    ../../apps/minecraft-bedrock/system.nix
    ../../apps/power.nix
    ../../apps/screenpad/system.nix
    ../../apps/daily-update/system.nix
  ];
  home = [
    ../../base/home-workstation.nix

    ../../apps/sh.nix
    ../../apps/zsh.nix
    ../../apps/bash.nix
    ../../apps/home-switch.nix
    ../../apps/daily-update/home.nix
    ../../apps/git.nix
    ../../apps/openssh/home.nix
    ../../apps/tmux.nix
    ../../apps/nvim.nix
    ../../apps/languages.nix
    ../../apps/ffmpeg.nix
    ../../apps/local-llm.nix
    ../../apps/t3code/home.nix
    ../../apps/opencode.nix
    ../../apps/foot.nix
    ../../apps/zen-browser.nix
    ../../apps/obsidian.nix
    ../../apps/chromium.nix
    ../../apps/blender.nix
    ../../apps/idle.nix
    ../../apps/niri/home.nix
    ../../apps/screenpad/home.nix
    ../../apps/wallpaper.nix
    ../../apps/quickshell.nix
    # Dormant: voxtype stays out until the nixpkgs package and upstream
    # carry the latest version; see apps/voxtype.nix.
    # ../../apps/voxtype.nix
    ../../apps/gammarelay.nix
    ../../apps/sunbird.nix
    ../../apps/discord-phoenix/home.nix
    ../../apps/openbot.nix
  ];
}
