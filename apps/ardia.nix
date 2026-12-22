{
  config,
  lib,
  ...
}:
let
  home = config.home.homeDirectory;
  # The one Ardia app this profile launches: the derivation apps/custom-tooling.nix
  # passes through the agent home-manager module's ardiaPackage option into the
  # agent whole. The entry interpolates that derivation, so the app is reachable
  # from the profile (through the whole and through this file) and a garbage
  # collection cannot delete it under a launcher that names it by a literal
  # store path, which is how the previous entries pointed at a hand-picked
  # build. Null (no app passed) emits no entry at all.
  app = config.services.custom-tooling.ardiaPackage;
in
lib.mkIf (app != null) {
  # One entry, for the shared instance: the clean-profile browser jailed
  # workers drive through the ardia-browser grant, at the shared data dir the
  # agent host resolves by default. The agent whole starts that same instance
  # host-side on a cold start, so a hand launch from fuzzel and a bot's first
  # tool call converge on one browser instead of two profiles racing. The app
  # rides inside the agent whole shadowed on PATH by the CLI of the same bin
  # name, so no profile bin carries its GUI launcher; this entry is the one
  # place fuzzel gets it.
  xdg.dataFile."applications/ardia.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Ardia
    Exec=${app}/bin/ardia --data-dir ${home}/.local/share/ardia-shared %U
    Icon=${app}/share/icons/hicolor/256x256/apps/ardia.png
    Terminal=false
    Categories=Network;WebBrowser;
    MimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;
    StartupWMClass=ardia
  '';
}
