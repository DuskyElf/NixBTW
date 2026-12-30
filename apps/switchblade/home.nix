# Switchblade desktop launcher (apps/switchblade/package.nix), its URL scheme,
# and the runtime tools it execs by name. Started hidden from the niri session
# and toggled from Mod+O (apps/niri/binds.nix).
{
  pkgs,
  ...
}:
let
  switchblade = import ./package.nix { inherit pkgs; };
in
{
  home.packages = [
    switchblade

    # Switchblade resolves helpers through profile PATH instead of wrapping
    # its own binary, which keeps its executable path intact. This is a desktop
    # launcher that spawns arbitrary user apps, reads the clipboard, processes,
    # and files, and talks to Wayland/DBus/DRM, so a narrow jail would break it;
    # the helpers stay plain packages on PATH. The system jailed curl is enough:
    # switchblade feeds it config on fd 3 and reads the response from stdout.
    pkgs.playerctl
    pkgs.glib # gio, gsettings
    pkgs.gtk3 # gtk-launch
    pkgs.pulseaudio # pactl
    pkgs.xclip
    pkgs.xsel
  ];

  # base/home.nix owns the read-only mimeapps.list, so declare the scheme here.
  xdg.mimeApps.defaultApplications."x-scheme-handler/switchblade" = "switchblade.desktop";
}
