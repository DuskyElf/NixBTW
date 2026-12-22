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
        # The gpu combinator dev-binds all of /dev/dri and every PCI GPU
        # sysfs dir, so in performance mode (RTX bound) EGL, Vulkan and
        # WebGPU enumeration in Zen can probe or pick the NVIDIA card.
        # Env pins alone cannot fix that: they steer the VA-API and Vulkan
        # loaders, but EGL and dmabuf device selection in WebRender walk
        # /dev/dri and sysfs themselves. Bind only the Intel device:
        # its PCI sysfs dir, /sys/dev/char and the opengl driver tree are
        # the non-device parts of gpu, and its render node is resolved
        # through the by-path link at launch because the kernel assigns
        # the renderD number (see render_node in apps/power/power.sh).
        # Launch fails closed when that link does not resolve to an
        # existing renderD node, rather than falling back to software
        # rendering with no GPU device bound.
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
          # org.mozilla.zen.* is Zen's remoting name: the running instance
          # owns org.mozilla.zen.<profile> and a fresh launch talks to it
          # to open a link in the running window. Without own the server
          # never gets the name, and without talk the client cannot reach
          # it, so the launch falls through to the profile lock and shows
          # "already running but not responding".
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

  # The generated mimeinfo.cache lists the desktop files that claim a type in
  # alphabetical order, and `chromium-browser.desktop` sorts before
  # `zen-beta.desktop`, so chromium wins every shared type (http, html, xml)
  # unless they are stated here. base/home.nix owns the file.
  xdg.mimeApps.defaultApplications = {
    "x-scheme-handler/http" = "zen-beta.desktop";
    "x-scheme-handler/https" = "zen-beta.desktop";
    "text/html" = "zen-beta.desktop";
    "text/xml" = "zen-beta.desktop";
    "application/xml" = "zen-beta.desktop";
    "application/xhtml+xml" = "zen-beta.desktop";
  };

  # CSS only: this gates the browser chrome, not light/dark, which comes from
  # the portal dconf key in base/home-workstation.nix.
  stylix.targets.zen-browser.enable = false;
}
