# Voice-to-text on Mod+Space, transcribed on the CPU.
#
# The binary is nixpkgs-unstable-small's build: cached, and compiled without a
# GPU feature, so whisper.cpp runs its CPU backend and never touches the
# NVIDIA card. The upstream flake supplies what that package does not carry:
# the Home Manager module that writes config.toml and the unit, the model
# hashes, and the Quickshell OSD tree the HUD renders from.
#
# Model: base.en. On this laptop at the powersave governor a 4 s streaming
# window takes roughly 2 s per pass with context_window_optimization, so
# partials land about four seconds behind speech. Without that flag every pass
# pads to the full 1500-frame encoder and takes 5-7 s, which both breaks the
# ticker and lets the sliding trim drop speech. A performance power profile
# cuts the pass time. small.en is more accurate but slower than speech;
# tiny.en is faster and rougher. Change model.name, nothing else, to move.
{
  lib,
  pkgs,
  pkgs-unstable-small,
  hostConfig,
  inputs,
  ...
}:
let
  package = pkgs-unstable-small.voxtype;

  # The QML reads the daemon's state file and audio socket, so it has to come
  # from the same release as the binary. The input is pinned to the tag nixpkgs
  # packages; the assert below catches a bump of either side.
  osdQml = inputs.voxtype.outPath + "/quickshell";
  osdVersion =
    (builtins.fromTOML (builtins.readFile "${inputs.voxtype.outPath}/Cargo.toml")).package.version;
in
# The package hash in nixpkgs and this input's narHash are the same, so a bump
# on either side is a real version move. nixpkgs-unstable-small updates daily;
# when it carries a new voxtype, this fails the home switch until the input is
# bumped to the matching tag.
assert lib.assertMsg (osdVersion == package.version) (
  "voxtype: the OSD QML input is ${osdVersion} but the package is ${package.version}; bump the voxtype flake input with the package"
);
assert lib.assertMsg (builtins.pathExists (osdQml + "/shell.qml")) (
  "voxtype: ${osdQml} has no shell.qml; the upstream flake moved the Quickshell tree"
);
{
  imports = [ inputs.voxtype.homeManagerModules.default ];

  programs.voxtype = {
    enable = true;
    inherit package;
    engine = "whisper";
    model.name = "base.en";
    service.enable = true;

    settings = {
      # Mod+Space is the only trigger, through the niri bind.
      hotkey = {
        enabled = false;
        # Streaming already forces toggle; say it so the daemon does not warn
        # about promoting push-to-talk on every start.
        mode = "toggle";
      };

      whisper = {
        language = "en";
        # Without this the engine uses min(num_cpus, 4). At 4 threads the
        # benchmark takes twice as long, too slow to stream.
        threads = 16;
        # Defaults to false here even though the field's doc says true. Without
        # it every pass runs the full 1500-frame encoder: a 4 s window costs
        # 5-7 s instead of about 2 s.
        context_window_optimization = true;
        # Text at the cursor while speaking. This forces toggle activation,
        # which is also the only shape niri can express: niri has no
        # key-release event.
        streaming = true;
        # Keep the model resident. A cold load before the first partial would
        # add the process start to the lag.
        on_demand_loading = false;
      };

      streaming = {
        # At least one pass. Shorter makes the ticker perpetually overdue and
        # the audio channel start dropping samples.
        interval_secs = 2.0;
        # The whole buffer is re-transcribed each tick. 4 s bounds the pass to
        # about 2 s; a longer window costs more per pass and pushes the
        # committed text further behind, while the 29 s default is unusable.
        max_buffer_secs = 4.0;
        partial_min_words = 1;
        type_partials = true;
      };

      osd = {
        enabled = true;
        frontend = "quickshell";
        # No Omarchy theme on this host; say so instead of relying on the
        # fallback.
        palette = "fallback";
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

  # The daemon spawns voxtype-osd -> voxtype-osd-quickshell -> qs. qs comes
  # from the quickshell package, and the QML tree is not in the nixpkgs
  # package, so the path and qs on PATH are ours to set. WAYLAND_DISPLAY is
  # pinned like the other session units: a niri restart can rename the socket,
  # and without it wtype and the OSD child both fail silently.
  systemd.user.services.voxtype.Service.Environment = [
    "WAYLAND_DISPLAY=${hostConfig.waylandDisplay}"
    "VOXTYPE_OSD_QML_PATH=${osdQml}"
    "PATH=${
      lib.makeBinPath [
        pkgs.quickshell
        package
      ]
    }"
  ];
}
