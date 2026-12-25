# OpenBot from its pin's package (no upstream module). Unjailed (ADR 0009):
# it spawns agent CLIs with full host access by design; a jail breaks them.
{
  config,
  inputs,
  pkgs,
  ...
}:
let
  upstream = inputs.openbot.packages.${pkgs.stdenv.hostPlatform.system}.openbot;

  # Upstream FHS env lacks libnotify, without which Electron reports no
  # desktop notifications; put it on the loader path.
  openbotPkg = pkgs.symlinkJoin {
    name = "openbot";
    paths = [ upstream ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/openbot \
        --prefix LD_LIBRARY_PATH : ${pkgs.libnotify}/lib
    '';
  };
in
{
  home.packages = [ openbotPkg ];

  # The app installs its own entry pointing at the raw AppImage binary,
  # which cannot run on NixOS and shadows this one; force a read-only
  # managed entry with Exec at the wrapper instead.
  xdg.dataFile."applications/openbot.desktop" = {
    force = true;
    text = ''
      [Desktop Entry]
      Type=Application
      Name=OpenBot
      Comment=A local-first multi-agent desktop workspace.
      Exec=${config.home.profileDirectory}/bin/openbot %U
      Icon=openbot
      Terminal=false
      Categories=Development;
      MimeType=x-scheme-handler/openbot;
    '';
  };
  home.file.".local/share/icons/hicolor/256x256/apps/openbot.png".source =
    "${openbotPkg}/share/pixmaps/openbot.png";
}
