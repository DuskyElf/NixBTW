# The official Minecraft Bedrock Dedicated Server from Mojang, repacked.
# nixpkgs carries no Bedrock server (only the Java server and launchers),
# so this package downloads Mojang's Linux zip and patches the binary.
#
# Bump the server: change `version` and `hash` below, together. The hash
# is the sha256 of the zip. Prefetch it with:
#
#   nix-prefetch-url --type sha256 \
#     https://www.minecraft.net/bedrockdedicatedserver/bin-linux/bedrock-server-<version>.zip
#
# The server version must match the phone game version or clients cannot
# join, so check the version on the phone before bumping. The version
# pinned here at build time is 1.26.71.1, the current stable Linux server
# from Mojang (listed at Bedrock-OSS/BDS-Versions, fetched 2026-12-19).
#
# The binary finds its behaviour packs, resource packs and definitions
# beside the working directory it runs in, and it refuses to start
# without a server.properties there. The wrapper below links the packs
# from the store into the working directory when they are absent. World
# data (worlds/), server.properties and allowlist.json stay in the
# working directory, never in the store. The NixOS module in system.nix
# seeds the properties file from its options.
{
  lib,
  stdenvNoCC,
  fetchurl,
  libgcc,
  autoPatchelfHook,
  unzip,
  makeWrapper,
}:

let
  version = "1.26.71.1";
  hash = "sha256-38Kj/zM9SGRCt3SvrBbqHvRb229SvdiUrdiVc/u6K7Y=";
in
stdenvNoCC.mkDerivation {
  pname = "bedrock-server";
  inherit version;

  src = fetchurl {
    url = "https://www.minecraft.net/bedrockdedicatedserver/bin-linux/bedrock-server-${version}.zip";
    inherit hash;
    # Mojang's server resets HTTP/2 streams (curl error 92 in the build
    # log) and can stall a plain curl at zero bytes. HTTP/1.1 with a
    # browser user agent downloads the zip cleanly, and the speed limit
    # makes a stall fail in a minute instead of hanging the build.
    curlOptsList = [
      "--http1.1"
      "--user-agent"
      "Mozilla/5.0"
      "--speed-limit"
      "10240"
      "--speed-time"
      "60"
    ];
  };

  # The zip holds the binary and data directories at its root, with no
  # single top level folder for the generic unpacker to pick.
  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    unzip
    makeWrapper
  ];

  # The binary needs only glibc plus libgcc_s (libdl, libm, libgcc_s,
  # libpthread, libc, librt, per readelf -d on 1.26.71.1). stdenvNoCC
  # supplies the glibc libraries, libgcc supplies libgcc_s.so.1, which
  # autoPatchelfHook otherwise reports as not found. autoPatchelfHook
  # patches the interpreter and rpath to these store paths.
  buildInputs = [ libgcc ];
  installPhase = ''
    runHook preInstall

    mkdir -p $out/share/bedrock-server $out/bin

    cp -r bedrock_server behavior_packs resource_packs definitions \
      data config packetlimitconfig.json permissions.json \
      profanity_filter.wlist allowlist.json $out/share/bedrock-server/
    chmod +x $out/share/bedrock-server/bedrock_server

    makeWrapper $out/share/bedrock-server/bedrock_server $out/bin/bedrock_server \
      --set BEDROCK_SHARE $out/share/bedrock-server \
      --run 'for dir in behavior_packs resource_packs definitions; do if [ ! -e "$dir" ]; then ln -s "$BEDROCK_SHARE/$dir" "$dir"; fi; done'

    runHook postInstall
  '';

  meta = {
    description = "Official Minecraft Bedrock Dedicated Server";
    license = lib.licenses.unfree;
    platforms = [ "x86_64-linux" ];
    mainProgram = "bedrock_server";
  };
}
