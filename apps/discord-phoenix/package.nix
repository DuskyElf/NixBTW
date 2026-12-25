# Discord Phoenix from Discord's tarball (Sunbird ships no packaging for it).
# Version/URL/hash bump together from web/discord.json at the sunbird pin.
# runtimeLibs include what libcef dlopens at runtime, beyond DT_NEEDED.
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

    mkdir -p $out/lib/discord-phoenix $out/bin
    cp -r bin lib share Discord $out/lib/discord-phoenix/

    makeWrapper $out/lib/discord-phoenix/bin/discord-phoenix $out/bin/discord-phoenix \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath runtimeLibs}

    # No desktop entry: a plain one would hit Phoenix's select-users gate.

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
