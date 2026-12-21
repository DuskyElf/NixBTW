{
  config,
  ...
}:
let
  home = config.home.homeDirectory;
  # The agent package's ardia-app output currently loses its RUNPATH
  # in patchelfing (measured: the Chromium binary then fails to exec
  # at all), so the entries point at the last working app build in
  # the store instead of inputs.agent's ardia-app. Fixing the agent
  # derivation and repointing these Exec lines at it is the follow-up.
  app = "/nix/store/akrhh74w6xqi155i6fq0n84wlxflf2js-ardia-0.2.52";
in
{
  # The Ardia app rides inside the agent whole, shadowed on PATH by
  # the CLI of the same bin name, so no profile bin carries its GUI
  # launcher and fuzzel saw no entry for it. Link only the desktop
  # entries into the profile, pointing at the app wrapper by store
  # path. The plain entry opens the owner instance. The shared entry
  # opens the clean-profile shared instance jailed workers drive
  # through the ardia-browser grant.
  xdg.dataFile."applications/ardia.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Ardia
    Exec=${app}/bin/ardia %U
    Icon=${app}/share/icons/hicolor/256x256/apps/ardia.png
    Terminal=false
    Categories=Network;WebBrowser;
    MimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;
    StartupWMClass=ardia
  '';

  xdg.dataFile."applications/ardia-shared.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Ardia (shared)
    Exec=${app}/bin/ardia --data-dir ${home}/.local/share/ardia-shared %U
    Icon=${app}/share/icons/hicolor/256x256/apps/ardia.png
    Terminal=false
    Categories=Network;WebBrowser;
    StartupWMClass=ardia
  '';
}
