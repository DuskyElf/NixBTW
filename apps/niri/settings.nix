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

  # Custom modes: the pinned niri module renders a plain `mode "WxH"`, which
  # niri ignores when the panel does not offer it. Host data may flag
  # mode.custom; strip it before the module sees the record (its mode
  # submodule would reject the key) and patch the generated KDL below.
  stripModeCustom =
    out:
    if (out.mode or null) != null && (out.mode.custom or false) then
      out // { mode = builtins.removeAttrs out.mode [ "custom" ]; }
    else
      out;

  customModes =
    lib.mapAttrsToList
      (name: out: {
        inherit name;
        mode = out.mode;
      })
      (
        lib.filterAttrs (
          _: out: (out.mode or null) != null && (out.mode.custom or false)
        ) hostConfig.niri.outputs
      );

  patchCustomModes =
    text:
    lib.foldl' (
      acc:
      { mode, ... }:
      let
        res = "${toString mode.width}x${toString mode.height}";
      in
      builtins.replaceStrings
        [
          "mode \"${res}@"
          "mode \"${res}\""
        ]
        [
          "mode custom=true \"${res}@"
          "mode custom=true \"${res}\""
        ]
        acc
    ) text customModes;

  patchedFinalConfig = patchCustomModes config.programs.niri.finalConfig;

  # Screenpad output forced off here; geometry-only host block (ADR 0015).
  outputs =
    lib.mapAttrs (_: stripModeCustom) hostConfig.niri.outputs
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
          accel-profile = "adaptive";
          accel-speed = 0.0;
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
        # Start hidden; Mod+O toggles it (upstream's Linux autostart).
        {
          argv = [
            "switchblade"
            "--background"
          ];
        }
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
  xdg.configFile."niri-config".source = lib.mkForce (pkgs.writeText "config.kdl" patchedFinalConfig);
}
