# The niri session: compositor config, binds, and the furniture the session
# itself needs (polkit agent). The wallpaper stack, quickshell overlay,
# notification daemon, and colour temperature daemon are their own apps.
{ pkgs, ... }:
{
  imports = [
    ./settings.nix
    ./binds.nix
  ];

  services = {
    polkit-gnome.enable = true;
  };

  # Quickshell owns org.freedesktop.Notifications now (see apps/quickshell).
  # Two daemons cannot share the name, so mako is off, along with the stylix
  # target that only wrote its colours.
  stylix.targets.mako.enable = false;

  # X11 support: niri 25.08+ spawns xwayland-satellite on demand when the
  # binary is in PATH, so no spawn-at-startup or systemd service is needed.
  # brightnessctl is here for the keybinds below and for apps/idle.nix.
  home.packages = with pkgs; [
    wtype
    brightnessctl
    xwayland-satellite
  ];
}
