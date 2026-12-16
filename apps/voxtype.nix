# Voice-to-text on Mod+Space, transcribed on the NVIDIA card through Vulkan.
#
# The package is our nixpkgs fork build (DuskyElf/nixpkgs branch
# voxtype-1.3.2-realtime, the voxtype-1.3.2-realtime pin) with vulkanSupport;
# the upstream flake pinned to the same v1.3.2 tag supplies the Home Manager
# module, model hash and Quickshell HUD tree.
#
# The unit never starts at login. Mod+9 (power.sh performance) puts the dGPU
# back on the bus and starts it; the powersave modes stop it before removing
# the card. Without the card Whisper falls back to the CPU, where a short
# clip takes minutes and cooks the package, so there is no autostart that can
# go stale.
#
# Output is realtime streaming (whisper.streaming, a sliding window that
# types stable partials live). Stock upstream drops the tail here: its stop
# path disowns the typing surface before the backend drains, and
# end_streaming only delivered the buffered text when nothing was typed
# yet, so the last unconfirmed words from the end-of-stream flush never
# reached the cursor. The fork carries `streaming-silent-suffix.patch`,
# which tracks the text buffered silently after the disown (a silent
# Replace correction against typed text is owed real backspaces) and
# delivers just that suffix through the batch path at stop. Post-process
# stays off: streaming cannot run a whole-transcript hook per segment.
#
# Model: large-v3-turbo. At 1.6 GB it fits beside the desktop on the 6 GB card,
# and its 4-layer decoder runs about eight times large-v3's speed at the same
# accuracy. small.en is the fallback if VRAM gets tight, and it wants
# context_window_optimization back on.
#
# Vocabulary: the prompt is a live file, not a setting here. The niri bind on
# Mod+Shift+Space opens the Quickshell panel that edits
# ~/.config/voxtype/vocabulary.txt, and voxtype-vocabulary.path re-renders the
# daemon's config and restarts it, so a new term reaches the next recording
# without a switch. Home Manager owns the template and the seed only; the list
# is the user's file. The daemon runs with --config pointing at the rendered
# copy so the store symlink stays declarative and `voxtype config set` cannot
# overwrite the template.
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
  package = pkgs-voxtype-fork.voxtype.override { vulkanSupport = true; };

  # The QML reads the daemon's state file and audio socket, so it has to come
  # from the same release as the binary. The input is pinned to the tag nixpkgs
  # packages; the assert below catches a bump of either side.
  osdQml = inputs.voxtype.outPath + "/quickshell";
  osdVersion =
    (builtins.fromTOML (builtins.readFile "${inputs.voxtype.outPath}/Cargo.toml")).package.version;

  # The seed list lives here and is used only when the live file is absent, so
  # this is what a new install starts with; after that the list in
  # ~/.config/voxtype/vocabulary.txt is the source of truth. Terms are what
  # Whisper sees after the prefix, in this order.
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
  # running daemon. The vocabulary list is the exception: it is live.
  programs.voxtype = {
    enable = true;
    inherit package;
    engine = "whisper";
    model.name = "large-v3-turbo";
    service.enable = true;

    settings = {
      # Mod+Space is the only trigger, through the niri bind. niri has no
      # key-release event, so the bind is a toggle.
      hotkey = {
        enabled = false;
        mode = "toggle";
      };

      # Realtime: stable partials type live at the cursor while recording.
      # type_partials keeps the sliding window's committed deltas typing as
      # they confirm; revision_mode stays off, so nothing already typed
      # gets revised mid-sentence. The silent suffix left by the final
      # flush at stop is delivered by the fork patch (see the header).
      streaming = {
        type_partials = true;
        revision_mode = false;
        # Silence gate: the sliding window re-transcribes the whole buffer
        # every interval while its whole-buffer RMS is at or above
        # min_speech_rms, so a silent room over the upstream 0.005 default
        # burns a GPU pass per tick for nothing. 0.01 doubles that
        # threshold amplitude (about -40 dBFS) and 1.5 s caps the waste
        # when noise still crosses it, at the cost of slower partials.
        # No clean idle-mic probe was available for stage 1, so stage 2
        # re-measures RMS and GPU use during a silent dictation.
        interval_secs = 1.5;
        min_speech_rms = 0.01;
      };

      whisper = {
        streaming = true;
        language = "en";
        # The unit exposes only the NVIDIA ICD, so device 0 is the card. With
        # the card absent there are no Vulkan devices and whisper falls back to
        # the CPU instead of picking the Intel iGPU.
        gpu_device = 0;
        # CPU threads are still used for the non-matmul parts.
        threads = 16;
        # Off: with the shortened context large-v3-turbo repeats phrases, and the
        # full 1500-frame pass costs about 0.2s on the card. Turn it back on
        # with a small model.
        context_window_optimization = false;
        # Keep the model resident; a reload on every press is the whole latency
        # budget on this card.
        on_demand_loading = false;
        # Whisper treats this as preceding context, so it biases spelling and
        # vocabulary toward the terms below. The config deliberately keeps no
        # text.replacements table; a word that still comes out wrong needs a
        # better prompt term or a larger model. The live list replaces this
        # line in the rendered config; this value keeps the template valid and
        # documents the seed.
        initial_prompt = promptPrefix + lib.concatStringsSep ", " vocabulary;
      };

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
    # cannot silently move transcription to the iGPU.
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
