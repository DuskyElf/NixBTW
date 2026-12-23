# OpenBot, a local-first multi-agent desktop workspace, from its own flake
# (the openbot pin in .tack/pins.toml). Upstream ships no home-manager or
# NixOS module, so the pin's openbot package is the install: it is the
# flake's default and the package upstream documents for `nix profile
# install`. On Linux that package is a buildFHSEnv around the release
# AppImage, with the remote desktop runtime removed.
#
# No jail wrapping, matching the sunbird precedent this follows. The app
# spawns the locally installed agent CLIs (Codex, Claude Code and friends)
# with full host access by design, and writes that access and its own
# state under the home directory, so a sandbox around the launcher would
# only break the agents it exists to run.
{
  config,
  inputs,
  pkgs,
  ...
}:
let
  upstream = inputs.openbot.packages.${pkgs.stdenv.hostPlatform.system}.openbot;

  # Electron only reports desktop notifications as supported when it can
  # dlopen libnotify, which the upstream FHS env does not include. The
  # wrapper puts it on the loader path, and bwrap passes the environment
  # through to the app.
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

  # At launch the app installs its own desktop entry into
  # ~/.local/share/applications, pointing Exec at the extracted AppImage
  # binary in the store. That binary cannot run on NixOS (dynamic linker
  # stub, exit 127), and the local entry shadows the profile one, so
  # launchers that read the local dir first, fuzzel included, fail
  # silently while `openbot` in a terminal still works through the
  # wrapper. The managed entry below lands in the same local dir as a
  # read-only store link the app cannot rewrite, with Exec at the
  # wrapper by absolute profile path.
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
