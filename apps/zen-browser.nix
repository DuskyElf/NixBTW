{
  config,
  pkgs,
  jail,
  inputs,
  ...
}:
let
  zen-browser = inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.beta;
  home = config.home.homeDirectory;
in
{
  home.packages = [
    (jail "zen-beta" zen-browser (
      c: with c; [
        gui
        # Bind only Intel: the gpu combinator would expose the RTX, and EGL/
        # WebRender walk /dev/dri themselves, so env pins alone cannot steer
        # them. Render node resolved at launch; fail closed if unresolved.
        (set-env "LIBVA_DRIVER_NAME" "iHD")
        (set-env "VK_ICD_FILENAMES" "/run/opengl-driver/share/vulkan/icd.d/intel_icd.x86_64.json")
        (readonly "/sys/dev/char")
        (try-ro-bind "/sys/devices/pci0000:00/0000:00:02.0" "/sys/devices/pci0000:00/0000:00:02.0")
        (runtime-deep-ro-bind (noescape "/run/opengl-driver"))
        (add-runtime ''
          ZEN_IGPU_RENDER=$(basename "$(readlink /dev/dri/by-path/pci-0000:00:02.0-render 2>/dev/null)")
          if ! [[ "$ZEN_IGPU_RENDER" =~ ^renderD[0-9]+$ ]] || [ ! -e "/dev/dri/$ZEN_IGPU_RENDER" ]; then
            echo "zen jail: Intel render node /dev/dri/by-path/pci-0000:00:02.0-render did not resolve to an existing renderD node; refusing to launch without the Intel GPU" >&2
            exit 1
          fi
          RUNTIME_ARGS+=(--dev-bind "/dev/dri/$ZEN_IGPU_RENDER" "/dev/dri/$ZEN_IGPU_RENDER")
        '')
        network
        notifications
        (xdg-app home "zen")
        (readwrite "${home}/Downloads/")
        (dbus {
          # Without own/talk on org.mozilla.zen.*, a fresh launch cannot reach
          # the running instance and dies on the profile lock.
          talk = [
            "org.freedesktop.portal.Desktop"
            "org.freedesktop.portal.Documents"
            "org.mpris.MediaPlayer2.*"
            "org.mozilla.zen.*"
          ];
          own = [
            "org.mpris.MediaPlayer2.*"
            "org.mozilla.zen.*"
          ];
        })
      ]
    ))
  ];

  # Alphabetical mimeinfo.cache would let chromium win shared types.
  xdg.mimeApps.defaultApplications = {
    "x-scheme-handler/http" = "zen-beta.desktop";
    "x-scheme-handler/https" = "zen-beta.desktop";
    "text/html" = "zen-beta.desktop";
    "text/xml" = "zen-beta.desktop";
    "application/xml" = "zen-beta.desktop";
    "application/xhtml+xml" = "zen-beta.desktop";
  };

  # Chrome CSS only; light/dark comes from the portal dconf key.
  stylix.targets.zen-browser.enable = false;
}
