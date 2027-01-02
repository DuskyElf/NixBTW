# Bloodym (YouTube Music without the browser), from our fork's PR branch pin
# in .tack/pins.toml as a workaround until https://github.com/gusquadri/bloodym/pull/20
# lands; change that pin to upstream when it does.
#
# Two player binaries with different needs: bloodym is a TUI, bloodym-gui is
# the launcher's app and spawns the signin/unlock helpers inside its own jail.
{
  config,
  inputs,
  jail,
  pkgs,
  ...
}:
let
  bloodym = inputs.bloodym.packages.${pkgs.stdenv.hostPlatform.system}.bloodym;
  home = config.home.homeDirectory;

  # jail.nix wraps one derivation's meta.mainProgram, so give each binary a
  # single-exe derivation; its runtime closure still carries the full package
  # (assets, fonts, solver, helpers, .desktop, icons) into the jail.
  onlyBin =
    bin:
    (pkgs.runCommand "bloodym-${bin}" { } ''
      mkdir -p "$out/bin"
      ln -s "${bloodym}/bin/${bin}" "$out/bin/${bin}"
    '')
    // {
      meta.mainProgram = bin;
    };

  common =
    c: with c; [
      network # /etc/ssl CA certs for gnutls
      (xdg-app home "bloodym") # rw ~/.config/bloodym and ~/.cache/bloodym
      (dbus { talk = [ "org.freedesktop.RealtimeKit1" ]; })
    ];

  guiExtras =
    c: with c; [
      gui # wayland, pulse, pipewire, /etc/fonts, XDG_DATA_DIRS
      (dbus {
        talk = [
          "org.freedesktop.secrets" # keyring session cookie
          "org.freedesktop.portal.*"
        ];
      })
      # wgpu-native dlopens libvulkan.so.1; pin the Intel ICD so the dGPU
      # stays asleep, and resolve its render node at launch (fail closed).
      (set-env "VK_ICD_FILENAMES" "/run/opengl-driver/share/vulkan/icd.d/intel_icd.x86_64.json")
      (readonly "/sys/dev/char")
      (try-ro-bind "/sys/devices/pci0000:00/0000:00:02.0" "/sys/devices/pci0000:00/0000:00:02.0")
      (runtime-deep-ro-bind (noescape "/run/opengl-driver"))
      (add-runtime ''
        RENDER=$(basename "$(readlink /dev/dri/by-path/pci-0000:00:02.0-render 2>/dev/null)")
        if ! [[ "$RENDER" =~ ^renderD[0-9]+$ ]] || [ ! -e "/dev/dri/$RENDER" ]; then
          echo "bloodym jail: Intel render node /dev/dri/by-path/pci-0000:00:02.0-render did not resolve to an existing renderD node; refusing to launch without the Intel GPU" >&2
          exit 1
        fi
        RUNTIME_ARGS+=(--dev-bind "/dev/dri/$RENDER" "/dev/dri/$RENDER")
      '')
    ];

  # Names avoid shadowing jail.nix's `gui` combinator inside `with c;`.
  tuiJail = jail "bloodym" (onlyBin "bloodym") (c: with c; common c ++ [ pulse ]);
  guiJail = jail "bloodym-gui" (onlyBin "bloodym-gui") (c: common c ++ guiExtras c);

  # First path wins on collisions: both jailed wrappers before the raw package,
  # which supplies assets, fonts, helpers, .desktop, icons and docs.
  joined = pkgs.symlinkJoin {
    name = "bloodym-jailed";
    paths = [
      tuiJail
      guiJail
      bloodym
    ];
  };
in
{
  home.packages = [
    # From-source build (Blood std-store, minimal FFmpeg, 339 tests) with no
    # upstream binary cache: declare it so daily CI builds and pushes it
    # instead of the laptop compiling it on switch.
    (joined.overrideAttrs (old: {
      passthru = (old.passthru or { }) // {
        declaredForCache = true;
      };
    }))
  ];
}
