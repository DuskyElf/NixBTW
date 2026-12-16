# Voice-to-text on Mod+Space, transcribed by Parakeet through ONNX on the CPU.
#
# The package is our nixpkgs fork build (DuskyElf/nixpkgs branch
# voxtype-1.3.2-realtime, the voxtype-1.3.2-realtime pin) with
# vulkanSupport. The fork package defaults onnxSupport to vulkanSupport,
# so this build carries parakeet-load-dynamic, the ONNX backend the
# cache-aware streaming pipeline runs on, plus the system onnxruntime it
# loads. That default matters. gpu-vulkan alone carries only the parakeet
# GGUF client, which is batch only and cannot stream. The upstream flake
# pinned to the same v1.3.2 tag supplies the Home Manager module and the
# Quickshell HUD tree.
#
# The unit never starts at login. Mod+9 (power.sh performance) puts the dGPU
# back on the bus and starts it; the powersave modes stop it before removing
# the card. Parakeet itself runs on the CPU and does not need the card. The
# start flow stays as it was in this stage.
#
# Output is native realtime streaming. With parakeet.streaming on, voxtype
# uses the parakeet-rs ParakeetUnified cache-aware pipeline and emits a
# partial per chunk while recording. This replaces the Whisper sliding
# window, which re-transcribed the whole buffer on every tick. The fork
# still carries `streaming-silent-suffix.patch` for the stop path. Post-
# process stays off: streaming cannot run a whole-transcript hook per
# segment.
#
# Model: parakeet-unified-en-0.6b, English only, 2660 MB. It is the only
# entry in the pinned catalog with both english_only and
# streaming_compatible set. The v3 family is multilingual and not
# streaming compatible. Home Manager provisions no parakeet model. Its
# model.name is Whisper only, so the model name lives in
# settings.parakeet.model and resolves to
# ~/.local/share/voxtype/models/parakeet-unified-en-0.6b. The download is a
# stage 2 step (`voxtype setup --download --model parakeet-unified-en-0.6b`).
#
# Vocabulary: dropped under Parakeet. Parakeet takes no initial prompt, so
# the live list in ~/.config/voxtype/vocabulary.txt no longer reaches the
# model. The sync machinery below stays for now, because config-sync.py
# fails without an initial_prompt line and ExecStartPre runs it before
# every start. It now re-renders an inert Whisper prompt. Removing the
# machinery belongs with the niri panel bind that edits the list, which is
# outside this file.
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
  package = pkgs-voxtype-fork.voxtype.override { vulkanSupport = true; };

  # The QML reads the daemon's state file and audio socket, so it has to come
  # from the same release as the binary. The input is pinned to the tag nixpkgs
  # packages; the assert below catches a bump of either side.
  osdQml = inputs.voxtype.outPath + "/quickshell";
  osdVersion =
    (builtins.fromTOML (builtins.readFile "${inputs.voxtype.outPath}/Cargo.toml")).package.version;

  # The seed list lives here and is used only when the live file is absent, so
  # this is what a new install starts with; after that the list in
  # ~/.config/voxtype/vocabulary.txt is the source of truth. Terms now feed
  # only the inert initial_prompt kept for the sync render. Parakeet never
  # reads them. See the header.
  vocabulary = [
    "NixOS"
    "nixpkgs"
    "Nix flakes"
    "home-manager"
    "niri"
    "quickshell"
    "neovim"
    "neovimBTW"
    "opencode"
    "opencodeBTW"
    "T3Code"
    "voxtype"
    "wayland"
    "systemd"
    "DuskyElf"
    "thatmagicalcat"
    "github"
    "homelab"
    "asus"
    "pi coding agent"
    "zk"
    "heartbeat.md"
    "flake.nix"
    "apalaka"
  ];
  promptPrefix = "System context: ";
  seedVocabulary = pkgs.writeText "voxtype-vocabulary.txt" (lib.concatLines vocabulary);

  vocabularyFile = "${config.xdg.configHome}/voxtype/vocabulary.txt";
  runtimeConfig = "${config.xdg.stateHome}/voxtype/config.toml";

  # Home Manager renders settings.voxtype.settings into this store file. The
  # sync script replaces its initial_prompt line with the live list.
  template = toString config.xdg.configFile."voxtype/config.toml".source;

  # Python does the TOML escaping and the atomic replace; systemctl restarts
  # the daemon only when the rendered bytes changed. --no-restart exists for
  # the service's own ExecStartPre, where restarting would recurse.
  syncConfig = pkgs.writeShellApplication {
    name = "voxtype-config-sync";
    runtimeInputs = [
      pkgs.python3
      pkgs.systemd
    ];
    text = ''
      exec python3 ${./voxtype/config-sync.py} \
        --template ${lib.escapeShellArg template} \
        --vocabulary ${lib.escapeShellArg vocabularyFile} \
        --output ${lib.escapeShellArg runtimeConfig} \
        --prefix ${lib.escapeShellArg promptPrefix} \
        --unit voxtype.service \
        "$@"
    '';
  };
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

  # Settings are declarative: edit this file and run the home switch. The store
  # symlink at ~/.config/voxtype/config.toml is only the template; the daemon
  # reads the rendered copy in ~/.local/state, so `voxtype configure` or the
  # OSD's engine picker (both write the template path) cannot change the
  # running daemon. The vocabulary list still re-renders that copy through
  # the sync script, but under Parakeet it changes nothing the model sees.
  programs.voxtype = {
    enable = true;
    inherit package;
    engine = "parakeet";
    # No model.name here. That option is Whisper only, and the module
    # asserts against setting it for an ONNX engine. The Parakeet model is
    # the name in settings.parakeet.model below.
    service.enable = true;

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

      # Inert under Parakeet. Kept only so config-sync.py can render the
      # runtime copy in ExecStartPre. It requires exactly one
      # initial_prompt line and fails loudly without one. The live
      # vocabulary list still feeds this line, and Parakeet ignores it.
      whisper.initial_prompt = promptPrefix + lib.concatStringsSep ", " vocabulary;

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
    # The PCI device exists at login when the dGPU is present. The powersave
    # modes leave the card bound but stop this unit, so the condition only
    # guards missing hardware: a start without the card is a silent no-op
    # instead of a CPU fallback that burns minutes per clip, and power.sh's
    # performance restart polls is-active rather than trusting the exit code.
    Unit =
      lib.optionalAttrs (hostConfig.hardware.gpu.pciPath != null) {
        ConditionPathExists = hostConfig.hardware.gpu.pciPath;
      }
      // {
        # A switch only suggests a restart, and only for an active unit, so a
        # stopped daemon stays stopped. ExecStartPre renders the new template
        # into the live config before the next Mod+9 start.
        X-Restart-Triggers = [ template ];
      };

    # No login autostart: dictation runs only after Mod+9 brings the dGPU back
    # and power.sh starts this unit. The upstream module wants it in the
    # graphical session; that is what put a CPU transcription on all cores.
    Install.WantedBy = lib.mkForce [ ];

    Service.ExecStart = lib.mkForce "${package}/bin/voxtype --config ${runtimeConfig} daemon";
    # Render before every start so the daemon never reads a stale copy after a
    # nixpkgs bump moved the store template. No restart here: the unit is the
    # one starting.
    Service.ExecStartPre = "${lib.getExe syncConfig} --no-restart";

    # The daemon spawns voxtype-osd -> voxtype-osd-quickshell -> qs. qs comes
    # from the quickshell package, and the QML tree is not in the nixpkgs
    # package, so the path and qs on PATH are ours to set. The system profile
    # stays on PATH because wl-copy needs cat and the hook runner needs sh; the
    # wrapper only adds its own runtime deps. WAYLAND_DISPLAY is pinned like
    # the other session units: a niri restart can rename the socket, and
    # without it wtype and the OSD child both fail silently. VK_DRIVER_FILES
    # pins the device index to the NVIDIA ICD, so a reordered Mesa driver list
    # cannot silently move transcription to the iGPU. Parakeet runs on
    # CPU through ONNX Runtime and ignores this. It stays from the
    # Whisper setup until stage 2 decides the start flow.
    Service.Environment = [
      "WAYLAND_DISPLAY=${hostConfig.waylandDisplay}"
      "VOXTYPE_OSD_QML_PATH=${osdQml}"
      "VK_DRIVER_FILES=/run/opengl-driver/share/vulkan/icd.d/nvidia_icd.json"
      "PATH=${
        lib.makeBinPath [
          pkgs.quickshell
          package
        ]
      }:/run/current-system/sw/bin"
    ];
  };

  # One write to the vocabulary list renders the config and restarts the
  # daemon. The panel's write and an editor write both land here, so the list
  # has one path to the daemon.
  systemd.user.paths.voxtype-vocabulary = {
    Unit.Description = "Watch the dictation vocabulary list";
    Path.PathChanged = vocabularyFile;
    Install.WantedBy = [ "default.target" ];
  };

  systemd.user.services.voxtype-vocabulary = {
    Unit.Description = "Rebuild the voxtype config from the vocabulary list";
    Service = {
      Type = "oneshot";
      ExecStart = lib.getExe syncConfig;
    };
  };

  # Seed the live list once, before linkGeneration and the systemd reload,
  # so the template render and the path unit never see a missing file. The
  # panel writes this file, so it cannot be a store symlink.
  home.activation.voxtypeVocabulary =
    config.lib.dag.entryBetween [ "linkGeneration" ] [ "writeBoundary" ]
      ''
        if [ ! -e "${vocabularyFile}" ]; then
          run install -D -m 0644 ${seedVocabulary} "${vocabularyFile}"
        fi
      '';
}
