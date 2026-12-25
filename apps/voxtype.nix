# Voice-to-text on Mod+Space, transcribed by Parakeet through ONNX on the CPU.
# Postponed 2026-12-21: service.enable is false and no unit carries a
# WantedBy, so a switch starts nothing. Package and settings stay so
# re-enabling is one switch back.
#
# The package is the voxtype-1.3.2-realtime fork pin with vulkanSupport.
# The fork defaults onnxSupport to vulkanSupport, which carries the ONNX
# streaming backend (parakeet-load-dynamic); gpu-vulkan alone is batch
# only and cannot stream. Streaming replaced Whisper's sliding window,
# which re-transcribed the whole buffer per tick.
#
{
  config,
  lib,
  pkgs,
  pkgs-voxtype-fork,
  hostConfig,
  inputs,
  ...
}:
let
  # vulkanSupport only, on purpose. The fork package defaults
  # onnxSupport to vulkanSupport, so this override already builds the
  # ONNX streaming backend. See the header.
  # Declared for the daily cache: CI builds and publishes this fork build.
  package = (pkgs-voxtype-fork.voxtype.override { vulkanSupport = true; }).overrideAttrs (old: {
    passthru = (old.passthru or { }) // {
      declaredForCache = true;
    };
  });

  # The QML reads the daemon's state file and audio socket, so it has to come
  # from the same release as the binary. The input is pinned to the tag nixpkgs
  # packages; the assert below catches a bump of either side.
  osdQml = inputs.voxtype.outPath + "/quickshell";
  osdVersion =
    (builtins.fromTOML (builtins.readFile "${inputs.voxtype.outPath}/Cargo.toml")).package.version;

  promptPrefix = "System context: ";
  template = toString config.xdg.configFile."voxtype/config.toml".source;
in
# The fork package and this input must name the same upstream release, so a
# bump on either side is a real version move. Moving one without the other
# fails the home switch until they match again.
assert lib.assertMsg (osdVersion == package.version) (
  "voxtype: the OSD QML input is ${osdVersion} but the package is ${package.version}; move the voxtype pin with the package"
);
assert lib.assertMsg (builtins.pathExists (osdQml + "/shell.qml")) (
  "voxtype: ${osdQml} has no shell.qml; the upstream flake moved the Quickshell tree"
);
{
  imports = [ inputs.voxtype.homeManagerModules.default ];

  # The daemon reads the store template directly; the postponed live-sync render is gone.
  programs.voxtype = {
    enable = true;
    inherit package;
    engine = "parakeet";
    # No model.name here. That option is Whisper only, and the module
    # asserts against setting it for an ONNX engine. The Parakeet model is
    # the name in settings.parakeet.model below.
    service.enable = false;

    settings = {
      # Mod+Space is the only trigger, through the niri bind. niri has no
      # key-release event, so the bind is a toggle.
      hotkey = {
        enabled = false;
        mode = "toggle";
      };

      # Native streaming, not the Whisper sliding window. The old top-level
      # [streaming] block (type_partials, revision_mode, interval_secs,
      # min_speech_rms) tuned that sliding window only, so it is gone. It
      # gated re-transcription on buffer RMS. Parakeet has no equivalent
      # gate in its config. Stage 2 measures what silent chunks cost.
      parakeet = {
        # Bare name. The daemon resolves it inside
        # ~/.local/share/voxtype/models/. See the header for why this
        # model and not the v3 family.
        model = "parakeet-unified-en-0.6b";
        streaming = true;
        # Nearest valid values to the voxtype defaults (0.5 s chunk,
        # 1.5 s left, 0.5 s right). Those defaults fail load against
        # the pinned parakeet-rs: it converts seconds to mel frames at
        # 100 per second and requires each count divisible by 8.
        # 0.5 and 1.5 give 50 and 150 frames. The values below give
        # 56, 152, and 56 frames. Valid values must be multiples of
        # 0.08 s. The daemon logs a divisible-by-8 config error and
        # loads no model with the old values. See the stage 2 fix
        # commit on top of 26e738b.
        streaming_chunk_secs = 0.56;
        streaming_left_context_secs = 1.52;
        streaming_right_context_secs = 0.56;
        # Keep the model resident. Loading 2660 MB on a press would put
        # the whole latency budget into the first chunk.
        on_demand_loading = false;
      };

      # Inert under Parakeet (no initial prompt); kept as the static prefix only.
      whisper.initial_prompt = promptPrefix;

      osd = {
        enabled = true;
        frontend = "quickshell";
        # No Omarchy theme on this host; say so instead of relying on the
        # fallback.
        palette = "fallback";
        # Parked bottom-right in a pill so dictation feedback stays out of
        # the middle of the screen. Glow off removes the blurred shadow
        # copy (a MultiEffect) from every frame, halo off removes its
        # outline item. Both are upstream v1.3.2 frame keys.
        position = "bottom-right";
        layout = "pill";
        frame = {
          glow = false;
          halo = false;
        };
        # One bars layer replaces the default scrolling waveform plus
        # meter. In v1.3.2 the bars renderer ignores the layer source
        # and draws ring peaks, so no vad or rms key is set here: bars
        # sit near flat in silence because the peaks are near zero, and
        # rise with speech. FrameAnimation still ticks while recording,
        # so this lowers per-frame work, it does not stop the tick.
        visual.layers = [
          {
            type = "bars";
            source = "peak";
          }
        ];
      };

      # The OSD is the feedback; a notification per dictation would stack on
      # top of it. Keep the one that says nothing was heard.
      output.notification = {
        on_recording_start = false;
        on_recording_stop = false;
        on_transcription = false;
      };

    };
  };

  systemd.user.services.voxtype = {
    Unit = {
      # A switch only suggests a restart, and only for an active unit, so a
      # stopped daemon stays stopped.
      X-Restart-Triggers = [ template ];
    };

    # No WantedBy while postponed. The unit stays defined so the
    # ExecStart wiring above survives untouched until it is switched
    # back on; without a WantedBy a switch enables and starts nothing.

    Service.ExecStart = lib.mkForce "${package}/bin/voxtype --config ${template} daemon";

    # The daemon spawns voxtype-osd -> voxtype-osd-quickshell -> qs. qs comes
    # from the quickshell package, and the QML tree is not in the nixpkgs
    # package, so the path and qs on PATH are ours to set. The system profile
    # stays on PATH because wl-copy needs cat and the hook runner needs sh; the
    # wrapper only adds its own runtime deps. WAYLAND_DISPLAY is pinned like
    # the other session units: a niri restart can rename the socket, and
    # without it wtype and the OSD child both fail silently. Parakeet runs
    # on the CPU through ONNX Runtime, so no GPU driver pin is needed here.
    Service.Environment = [
      "WAYLAND_DISPLAY=${hostConfig.waylandDisplay}"
      "VOXTYPE_OSD_QML_PATH=${osdQml}"
      "PATH=${
        lib.makeBinPath [
          pkgs.quickshell
          package
        ]
      }:/run/current-system/sw/bin"
    ];
  };

}
