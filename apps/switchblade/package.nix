# anomalyco/switchblade v0.1.20, built from source with the pinned Blood compiler.
# The GUI native archive is compiled with Nix's clang; the Blood package links
# the Nix libraries through the wrapped lld so runtime RPATHs are recorded.
{ pkgs }:
let
  inherit (pkgs) lib stdenv;

  blood = import ./blood.nix { inherit pkgs; };

  version = "0.1.20";
  src = pkgs.fetchFromGitHub {
    owner = "anomalyco";
    repo = "switchblade";
    rev = "v${version}";
    hash = "sha256-TOar1837zyGBbk8LiV6v+fcH/xb0xVSx2hZH/SSa7FA=";
  };

  wgpu-native = pkgs.wgpu-native;
in
stdenv.mkDerivation {
  pname = "switchblade";
  inherit version src;

  dontUnpack = true;
  dontFixup = true;

  nativeBuildInputs = [
    blood
    pkgs.pkg-config
    pkgs.wayland-scanner
    pkgs.wayland-protocols
  ];

  buildInputs = [
    pkgs.cairo
    pkgs.libpng
    pkgs.harfbuzz
    pkgs.fontconfig
    pkgs.freetype
    pkgs.wayland
    pkgs.libxkbcommon
    pkgs.libxcb
    wgpu-native
    pkgs.vulkan-loader
    pkgs.libgcc
  ];

  buildPhase = ''
    runHook preBuild

    cp -R --no-preserve=mode ${src} source
    cd source

    export HOME="$TMPDIR/home"
    mkdir -p "$HOME"
    export BLOOD_STD_STORE="${blood.passthru.unwrapped}/libexec/blood/std-store"
    export SWITCHBLADE_BLOOD="${blood}/bin/blood"
    export BLOOD_CPU=x86-64-v2
    export SWITCHBLADE_VERSION="${version}"
    export SWITCHBLADE_BUILD_CHANNEL=local
    export SWITCHBLADE_URL_SCHEME=switchblade

    bash scripts/write-build-info.sh "${version}" local switchblade

    WGPU_NATIVE_PREFIX="${lib.getDev wgpu-native}" \
      CC="${blood.passthru.cc}/bin/clang" \
      bash libs/gui2/linux/build.sh libs/ui/.build/linux

    # wgpu-native dlopens libvulkan.so.1, so link it directly: that gives the
    # binary both the loader dependency and the Nix RUNPATH entry.
    export NIX_LDFLAGS="''${NIX_LDFLAGS:-} --no-as-needed -lvulkan"

    mkdir -p .blood/store
    "${blood}/bin/blood" --db "$PWD/.blood/store" build switchblade.main -o "$PWD/switchblade"

    chmod 0755 switchblade
    test "$(./switchblade --version)" = "switchblade ${version} (local)"
    ./switchblade --help >/dev/null

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    install -Dm0755 switchblade "$out/bin/switchblade"
    install -Dm0644 packaging/aur/switchblade.desktop "$out/share/applications/switchblade.desktop"
    install -Dm0644 assets/AppIcon-1024.png "$out/share/icons/hicolor/1024x1024/apps/switchblade.png"
    install -Dm0644 assets/AppIcon-1024.png "$out/share/icons/hicolor/512x512@2/apps/switchblade.png"
    install -Dm0644 assets/icons/vamp.png "$out/share/icons/hicolor/512x512/apps/switchblade.png"
    install -Dm0644 LICENSE "$out/share/licenses/switchblade/LICENSE"
    install -Dm0644 libs/bwasm/LICENSE "$out/share/licenses/switchblade/LICENSE.bwasm"

    runHook postInstall
  '';

  passthru.declaredForCache = true;

  meta = {
    description = "Fast native keyboard launcher for apps, files, and clipboard history";
    homepage = "https://github.com/anomalyco/switchblade";
    license = lib.licenses.mit;
    mainProgram = "switchblade";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.fromSource ];
  };
}
