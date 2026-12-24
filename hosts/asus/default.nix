# Everything specific to this laptop: firmware, kernel tuning, nvidia. The
# screenpad app is shared, so it is imported here like any other app. The
# shared machine config is base/, app modules are in apps/, and lib/mkHost.nix
# is what joins them.
#
# config.nix holds the values modules read (user, panels, battery); system.nix
# holds the driver, kernel, and firmware work that only this machine needs.
#
# This is not a template: the disk devices and labels, the BIOS offsets and
# undervolt values, the screenpad quirk, and the kernel tuning describe one
# UX581GV. A second machine gets its own hosts/<name> and a real hardware
# config, not a copy of this directory.
#
# This is the opt-in: this file imports the desktop base modules and the app
# modules the laptop runs. An app that spans both rebuilds gets one import in
# each list.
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
    ../../apps/gnucash.nix
    ../../apps/idle.nix
    ../../apps/niri/home.nix
    ../../apps/screenpad/home.nix
    ../../apps/wallpaper.nix
    ../../apps/quickshell.nix
    ../../apps/voxtype.nix
    ../../apps/gammarelay.nix
    ../../apps/sunbird.nix
    ../../apps/discord-phoenix/home.nix
    ../../apps/openbot.nix
  ];
}
