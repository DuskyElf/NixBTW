# OpenPencil from upstream's official AppImage.
#
# The raw AppImage cannot run on NixOS. Its interpreter is the stub ld-linux
# path, which does not exist here. This packages the identical upstream
# binary and patches that interpreter to the nixpkgs glibc. The bundled
# usr/lib carries webkit2gtk-4.1, gtk3, soup3 and gstreamer, so those stay
# first in LD_LIBRARY_PATH and the nixpkgs list below fills the rest.
{ pkgs }:
let
  inherit (pkgs) lib;
  lock = import ./lock.nix;
  inherit (lock) version tag appImageHash;

  runtimeLibs = with pkgs; [
    fontconfig
    freetype
    libGL
    libdrm
    mesa
    libgbm
    wayland
    libx11
    libxcb
    expat
    harfbuzz
    fribidi
    libgpg-error
    e2fsprogs
    zlib
    stdenv.cc.cc.lib
    libxkbcommon
    libxdamage
    libxext
    libxfixes
    libxrandr
    libxcursor
    libxi
    libxtst
  ];
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "openpencil";
  inherit version;

  src = pkgs.fetchurl {
    url = "https://github.com/open-pencil/open-pencil/releases/download/${tag}/OpenPencil_${version}_amd64.AppImage";
    hash = appImageHash;
  };

  nativeBuildInputs = [
    pkgs.patchelf
    pkgs.makeWrapper
  ];

  dontUnpack = true;

  installPhase = ''
    runHook preInstall

    cp "$src" "$TMPDIR/OpenPencil.AppImage"
    chmod +x "$TMPDIR/OpenPencil.AppImage"
    cd "$TMPDIR"
    ./OpenPencil.AppImage --appimage-extract >/dev/null

    mkdir -p "$out/lib/openpencil" "$out/bin" \
      "$out/share/applications" "$out/share/icons/hicolor/512x512/apps"
    cp -R squashfs-root/usr "$out/lib/openpencil/usr"

    if [ -f squashfs-root/OpenPencil.png ]; then
      cp squashfs-root/OpenPencil.png "$out/share/icons/hicolor/512x512/apps/openpencil.png"
    else
      cp squashfs-root/usr/share/icons/hicolor/256x256@2/apps/OpenPencil.png \
        "$out/share/icons/hicolor/512x512/apps/openpencil.png"
    fi

    chmod -R u+w "$out/lib/openpencil"
    # The WebKit helper processes are executables too and need the same patch.
    for exe in "$out/lib/openpencil/usr/bin/OpenPencil" \
      "$out/lib/openpencil/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/WebKitNetworkProcess" \
      "$out/lib/openpencil/usr/lib/x86_64-linux-gnu/webkit2gtk-4.1/WebKitWebProcess"; do
      patchelf --set-interpreter "${lib.getLib pkgs.stdenv.cc.libc}/lib/ld-linux-x86-64.so.2" "$exe"
    done

    # The helpers are spawned by a path relative to the bundled usr tree, so
    # the wrapper changes there first. GIO_EXTRA_MODULES points at the bundled
    # modules because the session's nixpkgs dconf module needs a newer glib
    # than the bundled one. XKB_CONFIG_ROOT replaces the hardcoded
    # /usr/share/X11/xkb default, which does not exist here.
    #
    # APPDIR names this tree the way the AppImage runtime names its mount.
    # The app strips APPDIR entries from the environment of the host programs
    # it spawns, which keeps the bundled libraries out of them. Without it a
    # spawned node process loads the bundled libnghttp2 and dies.
    #
    # The app finds its MCP companion, openpencil-mcp-http, by searching PATH
    # and ~/.local/bin. Nothing here installs that companion. The npm CLI
    # install already on this machine carries the matching-version companion
    # in its nested .bin directory, so the wrapper puts that directory and
    # node's bin on PATH. Without the CLI the extra entry is inert and the
    # app reports MCP as not installed, as upstream does.
    makeWrapper "$out/lib/openpencil/usr/bin/OpenPencil" "$out/bin/openpencil-app" \
      --chdir "$out/lib/openpencil/usr" \
      --set APPDIR "$out/lib/openpencil" \
      --set LD_LIBRARY_PATH "$out/lib/openpencil/usr/lib:${lib.makeLibraryPath runtimeLibs}" \
      --set WEBKIT_DISABLE_SANDBOX_THIS_IS_DANGEROUS 1 \
      --set GIO_EXTRA_MODULES "$out/lib/openpencil/usr/lib/gio/modules" \
      --set XKB_CONFIG_ROOT "${pkgs.xkeyboard-config}/share/X11/xkb" \
      --set GDK_PIXBUF_MODULEDIR "${pkgs.gdk-pixbuf.out}/lib/gdk-pixbuf-2.0/2.10.0/loaders" \
      --prefix XDG_DATA_DIRS : "$out/lib/openpencil/usr/share" \
      --prefix PATH : "${pkgs.nodejs}/bin" \
      --run 'export PATH="$HOME/.local/lib/node_modules/@open-pencil/cli/node_modules/.bin:$PATH"'

    cat > "$out/share/applications/openpencil.desktop" <<DESKTOP
    [Desktop Entry]
    Categories=Graphics;
    Comment=OpenPencil desktop app
    Exec=openpencil-app %U
    StartupWMClass=OpenPencil
    Icon=openpencil
    Name=OpenPencil
    Terminal=false
    Type=Application
    MimeType=application/x-pencil-pen;application/x-sketch;application/x-figma;application/x-figjam;application/x-figma-slides;application/vnd.jgraph.mxfile;text/vnd.mermaid;x-scheme-handler/openpencil;
    DESKTOP

    runHook postInstall
  '';

  meta = {
    description = "OpenPencil desktop app";
    homepage = "https://github.com/open-pencil/open-pencil";
    mainProgram = "openpencil-app";
  };
}
