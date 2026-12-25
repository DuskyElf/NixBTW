# Desktop policy, opted into per host; headless boxes skip it. Root helpers
# live with their apps (apps/power.nix, apps/daily-update/system.nix).
{
  lib,
  pkgs,
  jail,
  hostConfig,
  ...
}:
{
  config = {
    # Servers use systemd-networkd instead, declared in their own system.nix.
    networking.networkmanager.enable = true;

    users.users.${hostConfig.user.name}.extraGroups = [
      "networkmanager"
    ];

    console.useXkbConfig = true;

    # Core six are in base/core.nix; do not repeat them here.
    programs.zsh.enable = true;
    programs.gpu-screen-recorder.enable = true;
    programs.thunderbird.enable = true;

    environment.systemPackages = [
      pkgs.gcc
      (jail "wget" pkgs.wget (
        c: with c; [
          network
          mount-cwd
        ]
      ))
      (jail "curl" pkgs.curl (
        c: with c; [
          network
          mount-cwd
        ]
      ))
      pkgs.brightnessctl

      pkgs.fzf
      pkgs.bat
      pkgs.dust
      pkgs.tealdeer

      pkgs.gpu-screen-recorder-gtk
      pkgs.wl-clipboard
      pkgs.libnotify
    ];

    environment.sessionVariables = {
      NIXOS_OZONE_WL = "1"; # wayland support for some chromium applications
    };

    # For greeter/tty, not the stylix terminal config.
    fonts.packages = with pkgs; [
      nerd-fonts.jetbrains-mono
    ];

    services.blueman.enable = true;
    hardware.bluetooth.enable = true;

    # Battery hosts only.
    systemd.services.battery-threshold-control = lib.mkIf (hostConfig.hardware.battery != null) {
      script = ''
        echo "${toString hostConfig.hardware.battery.chargeLimit}" > /sys/class/power_supply/${hostConfig.hardware.battery.device}/charge_control_end_threshold
      '';
      wantedBy = [ "multi-user.target" ];
    };
  };
}
