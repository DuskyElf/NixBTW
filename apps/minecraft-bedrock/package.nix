# Mojang's Bedrock server repacked (nixpkgs has only the Java server).
# Bump version+hash together (nix-prefetch-url the zip); the version must
# match the phone game. Packs link from the store by the wrapper; world
# data, server.properties and allowlist stay in the working directory.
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
    # Mojang resets HTTP/2 streams and can stall plain curl at zero bytes;
    # HTTP/1.1 plus a speed limit fails a stall in a minute.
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

  # No single top-level folder for the generic unpacker to pick.
  sourceRoot = ".";

  nativeBuildInputs = [
    autoPatchelfHook
    unzip
    makeWrapper
  ];

  # libgcc_s is the one library stdenvNoCC lacks and autoPatchelfHook needs.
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
