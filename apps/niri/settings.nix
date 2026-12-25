# Compositor config (keybinds in binds.nix). Outputs/render nodes are host data.
{
  config,
  hostConfig,
  brightness,
  pkgs,
  lib,
  ...
}:
let
  screenpad = import ../screenpad/default.nix { inherit lib pkgs hostConfig; };

  # Screenpad output forced off here; geometry-only host block (ADR 0014).
  outputs =
    hostConfig.niri.outputs
    // lib.optionalAttrs screenpad.enabled {
      "${screenpad.output}" = (hostConfig.niri.outputs.${screenpad.output} or { }) // {
        enable = false;
      };
    };

  # Empty debug block is invalid KDL.
  debug =
    lib.optionalAttrs (hostConfig.niri.render.primary != null) {
      render-drm-device = hostConfig.niri.render.primary;
    }
    // lib.optionalAttrs (hostConfig.niri.render.ignore != null) {
      ignore-drm-device = hostConfig.niri.render.ignore;
    };
in
{
  programs.niri = {
    # Package from stable; the niri module itself comes from the niri flake.
    package = pkgs.niri;

    settings = {
      input = {
        touchpad = {
          drag = false;
          middle-emulation = true;
        };
        warp-mouse-to-focus.enable = true;
      };

      outputs = outputs;

      cursor = {
        size = 48;
        hide-when-typing = true;
      };

      layout = {
        gaps = 0;
        empty-workspace-above-first = true;
        always-center-single-column = true;
        default-column-width.proportion = 1.0;
        tab-indicator.hide-when-single-tab = true;

        focus-ring.enable = false;
        border.enable = false;
        shadow.enable = false;
      };

      overview = {
        zoom = 0.25;
      };

      prefer-no-csd = true;
      hotkey-overlay.skip-at-startup = true;
      spawn-at-startup = [
        {
          argv = [
            brightness.bin
          ]
          ++ brightness.argv
          ++ [
            "set"
            "10%"
          ];
        }
        { argv = [ "foot" ]; }
      ]
      ++ lib.optionals screenpad.enabled [
        # A niri restart skips screenpad-off.service; blank at startup too.
        { argv = screenpad.blankArgv; }
      ];
    }
    // lib.optionalAttrs (hostConfig.niri.env != { }) {
      environment = hostConfig.niri.env;
    }
    // lib.optionalAttrs (debug != { }) {
      inherit debug;
    };
  };

  # Skips validation's fetchGit for the smithay Cargo dependency.
  xdg.configFile."niri-config".source = lib.mkForce (
    pkgs.writeText "config.kdl" config.programs.niri.finalConfig
  );
}
