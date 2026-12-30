# Blood 0.0.28 for personal use in this repo: pinned release compiler, its
# sealed std-store resealed against the store paths of this build, and an
# lld wrapper that records Nix RPATHs.
{ pkgs }:
let
  inherit (pkgs) lib stdenvNoCC;

  version = "0.0.28";
  archive = pkgs.fetchurl {
    url = "https://github.com/anomalyco/blood/releases/download/v${version}/blood-${version}-linux-x86_64.tar.gz";
    hash = "sha256-ZyL0jsBAcBdZXAU5aCB3EyOFYHcQ8WV+N2aISmSDNls=";
  };
  source = pkgs.fetchFromGitHub {
    owner = "anomalyco";
    repo = "blood";
    rev = "c3b7430d145ebedb7248e0b92a86780d14c8c211";
    hash = "sha256-zrrGGLIhVESmj6Yd/4zyQJtJrrpoHn4gO2+DwNsaMEE=";
  };

  # Blood asks clang for its resource directory and libc headers relative to
  # the wrapper prefix. Put clang's resource dir beside the wrapper and mirror
  # the libc headers where Blood expects them.
  libcHeaders = "${lib.getDev pkgs.clang.libc}/include";
  dropFortifyWithoutOptimization = ''
    optimization=
    for param in "''${params[@]}"; do
      case "$param" in
        -O*) optimization="$param" ;;
      esac
    done
    if [[ "$optimization" == -O0 ]]; then
      extraAfter+=(-U_FORTIFY_SOURCE)
    fi
  '';
  cc = pkgs.clang.override (previous: {
    extraBuildCommands = previous.extraBuildCommands + ''
      mkdir -p "$out/lib"
      ln -sfn ${lib.getLib pkgs.clang.cc}/lib/clang "$out/lib/clang"
      cp -rL --no-preserve=mode ${libcHeaders} "$out/include"
      substituteInPlace "$out/nix-support/libc-cflags" \
        --replace-fail ${libcHeaders} "$out/include"
      printf '\n%s\n' ${lib.escapeShellArg dropFortifyWithoutOptimization} \
        >>"$out/nix-support/add-local-cc-cflags-before.sh"
    '';
  });

  lld = pkgs.symlinkJoin {
    name = "blood-lld-${pkgs.lld.version}";
    paths = [ pkgs.lld ];
    postBuild = ''
      ln -sfn ${pkgs.wrapBintoolsWith { bintools = pkgs.lld; }}/bin/ld.lld "$out/bin/ld.lld"
    '';
    meta = {
      inherit (pkgs.lld.meta) license platforms;
      priority = (pkgs.lld.meta.priority or lib.meta.defaultPriority) + 1;
      description = "LLD that records a runtime search path for each Nix library it links";
    };
  };

  git = "${pkgs.git}/bin/git";
  fallbackPath = lib.makeBinPath [
    pkgs.git
    lld
    cc
  ];

  unwrapped = stdenvNoCC.mkDerivation {
    pname = "blood-unwrapped";
    inherit version;

    src = archive;

    dontUnpack = true;
    dontBuild = true;
    dontStrip = true;
    dontFixup = true;
    dontPatchELF = true;
    dontAutoPatchelf = true;

    nativeBuildInputs = [ pkgs.autoPatchelfHook ];

    installPhase = ''
      runHook preInstall

      libexec="$out/libexec/blood"
      mkdir -p "$libexec"
      tar -xzf "$src" -C "$libexec" --no-same-owner \
        --exclude='std-store' --exclude='./std-store' --exclude='std-store/*' --exclude='./std-store/*'
      chmod 0755 "$libexec/blood" "$libexec/blood-dev"
      autoPatchelf "$libexec/blood" "$libexec/blood-dev"
      chmod 0555 "$libexec/blood" "$libexec/blood-dev"

      seal="$TMPDIR/seal"
      mkdir -p "$seal/home" "$seal/tmp"
      cp -R --no-preserve=mode ${source} "$seal/source"
      (
        cd "$seal/source"
        env -i \
          PATH="$PATH:${fallbackPath}" \
          HOME="$seal/home" \
          TMPDIR="$seal/tmp" \
          BLOOD_TOOLCHAIN=local \
          BLOOD_STD_STORE=0 \
          BLOOD_OBJ_CACHE=0 \
          "$libexec/blood" build --std-store "$libexec/std-store"
      )

      test -s "$libexec/std-store/sysroot.k2"
      test -d "$libexec/std-store/k2-std"

      runHook postInstall
    '';
  };

  wrapperFor =
    program:
    pkgs.writeShellScript "blood-${program}-wrapper" ''
      set -euo pipefail

      args=("$@")
      position=0

      skip_global_flags() {
        while (( position < ''${#args[@]} )); do
          case "''${args[position]}" in
            --db|--store-branch|--color|--format|--self-profile-trace)
              position=$((position + 2))
              ;;
            --db=*|--store-branch=*|--color=*|--format=*|--self-profile-trace=*|--json|--no-color|--frozen|--self-profile|--self-profile-json|--all-errors)
              position=$((position + 1))
              ;;
            *)
              return
              ;;
          esac
        done
      }

      refuse() {
        printf '%s %s is disabled in this Nix-managed install.\n' "${program}" "$1" >&2
        exit 2
      }

      skip_global_flags
      case "''${args[position]:-}" in
        update)
          refuse update
          ;;
        toolchain)
          position=$((position + 1))
          skip_global_flags
          if [[ "''${args[position]:-}" == -- ]]; then
            position=$((position + 1))
          fi
          case "''${args[position]:-}" in
            install|default)
              refuse "toolchain ''${args[position]}"
              ;;
          esac
          ;;
      esac

      export BLOOD_CC="''${BLOOD_CC:-${cc}/bin/clang}"
      export PATH="''${PATH:+$PATH:}${fallbackPath}"
      export BLOOD_GIT="''${BLOOD_GIT:-${git}}"
      export BLOOD_TOOLCHAIN="''${BLOOD_TOOLCHAIN:-local}"
      exec ${lib.escapeShellArg "${unwrapped}/libexec/blood/${program}"} "$@"
    '';
in
stdenvNoCC.mkDerivation {
  pname = "blood";
  inherit version;

  dontUnpack = true;
  dontBuild = true;
  dontFixup = true;

  installPhase = ''
    runHook preInstall
    mkdir -p "$out/bin"
    ln -s ${unwrapped}/libexec "$out/libexec"
    install -Dm0555 ${wrapperFor "blood"} "$out/bin/blood"
    install -Dm0555 ${wrapperFor "blood-dev"} "$out/bin/blood-dev"
    runHook postInstall
  '';

  passthru = {
    inherit cc lld unwrapped;
  };

  meta = {
    description = "Compiler and tools for the Blood programming language";
    homepage = "https://github.com/anomalyco/blood";
    license = lib.licenses.mit;
    mainProgram = "blood";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
