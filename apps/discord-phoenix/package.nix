# Discord Phoenix, Discord's native Rust client, from Discord's own Linux
# tarball. Upstream Sunbird ships no Nix packaging for Phoenix itself: the
# sunbird flake (the pin in .tack/pins.toml) builds only its patcher and
# plugins, and its Linux installer script downloads this same tarball into
# ~/.local/opt. So this package fetches the tarball declaratively instead.
#
# The pin is upstream's: web/discord.json at the sunbird pin rev names the
# build Sunbird supports, its URL and its SHA-256 (the hash of the .distro
# file). Bump `version`, the URL and `hash` together.
#
# The .distro is a brotli-compressed tar holding one `files` tree, which
# upstream's installer unpacks with `--strip-components=1 files`. The tree
# keeps its layout under lib/ so bin/discord-phoenix's $ORIGIN/../lib
# runpath still finds Discord's own libraries, and the wrapper in bin/
# adds the store libraries below. Those are the DT_NEEDED of the main
# binary and of CEF's libcef.so, plus the libraries libcef dlopens at
# runtime (gtk3, GL/EGL, Vulkan, Wayland) that no DT_NEEDED names.
{
  lib,
  stdenvNoCC,
  fetchurl,
  autoPatchelfHook,
  brotli,
  makeWrapper,
  alsa-lib,
  atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libGL,
  libX11,
  libXcomposite,
  libXdamage,
  libXext,
  libXfixes,
  libXrandr,
  libgcc,
  libxcb,
  libxkbcommon,
  mesa,
  nspr,
  nss,
  pango,
  pulseaudio,
  systemd,
  vulkan-loader,
  wayland,
}:

let
  version = "2.0.101652";
  hash = "sha256-UXd5pUiBUTFOCiiwI3ZQm+iWwF7L/iNf0GJpO/kaZN0=";

  runtimeLibs = [
    alsa-lib
    atk
    at-spi2-core
    cairo
    cups
    dbus.lib
    expat
    glib
    gtk3
    libGL
    libX11
    libXcomposite
    libXdamage
    libXext
    libXfixes
    libXrandr
    libxcb
    libxkbcommon
    mesa
    nspr
    nss
    pango
    pulseaudio
    systemd
    vulkan-loader
    wayland
  ];
in
stdenvNoCC.mkDerivation {
  pname = "discord-phoenix";
  inherit version;

  src = fetchurl {
    url = "https://stable.dl2.discordapp.net/distro/phoenix/stable/linux/x64/${version}/full.distro";
    inherit hash;
  };

  nativeBuildInputs = [
    autoPatchelfHook
    brotli
    makeWrapper
  ];

  buildInputs = runtimeLibs ++ [ libgcc ];

  unpackPhase = ''
    runHook preUnpack

    mkdir unpacked
    set -o pipefail
    brotli -dc "$src" | tar -x -C unpacked --strip-components=1 files
    cd unpacked

    runHook postUnpack
  '';

  installPhase = ''
    runHook preInstall

    mkdir -p $out/lib/discord-phoenix $out/bin $out/share/applications
    cp -r bin lib share Discord $out/lib/discord-phoenix/

    makeWrapper $out/lib/discord-phoenix/bin/discord-phoenix $out/bin/discord-phoenix \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs}

    # The tarball ships no desktop entry or icon, so this one is ours.
    cat > $out/share/applications/discord-phoenix.desktop <<EOF
    [Desktop Entry]
    Name=Discord Phoenix
    Exec=discord-phoenix %U
    Terminal=false
    Type=Application
    Categories=Network;InstantMessaging;
    StartupWMClass=com.discord.libdiscord
    EOF

    runHook postInstall
  '';

  meta = {
    description = "Discord Phoenix, Discord's native client";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "discord-phoenix";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
