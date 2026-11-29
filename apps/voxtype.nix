# Voice-to-text on Mod+Space, transcribed on the NVIDIA card through Vulkan.
#
# The package is the nixpkgs-unstable-small build with vulkanSupport, which the
# cache carries; the upstream flake pinned to the same 1.1.1 tag supplies the
# Home Manager module, model hash and Quickshell HUD tree.
#
# The unit starts at login only when the dGPU is present. The powersave modes
# in power.sh stop it before removing the dGPU and performance restarts it once
# the modules are back, so the card is never unloaded under a live Vulkan
# context.
#
# Output is the batch path, not streaming: 1.1.1's streaming path folds a
# leftover partial into the typed text only for file output, so a phrase that
# never becomes a Final is dropped at the stop press. A GPU batch pass is fast
# enough that the text lands right after the second press, and the OSD still
# shows the level meter while recording.
#
# Model: base.en. It is the fastest Whisper and the card leaves room to move up
# to small.en or large-v3-turbo if accuracy matters more. Change model.name,
# nothing else, to move.
{
  lib,
  pkgs,
  pkgs-unstable-small,
  hostConfig,
  inputs,
  ...
}:
let
  package = pkgs-unstable-small.voxtype.override { vulkanSupport = true; };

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

  # The live config.toml is a store symlink, so edit this file and run the
  # home switch rather than `voxtype configure`; a runtime edit would not
  # survive.
  programs.voxtype = {
    enable = true;
    inherit package;
    engine = "whisper";
    model.name = "base.en";
    service.enable = true;

    settings = {
      # Mod+Space is the only trigger, through the niri bind. niri has no
      # key-release event, so the bind is a toggle.
      hotkey = {
        enabled = false;
        mode = "toggle";
      };

      whisper = {
        language = "en";
        # The unit exposes only the NVIDIA ICD, so device 0 is the card. With
        # the card absent there are no Vulkan devices and whisper falls back to
        # the CPU instead of picking the Intel iGPU.
        gpu_device = 0;
        # CPU threads are still used for the non-matmul parts.
        threads = 16;
        # Short clips otherwise pad to the full 1500-frame encoder.
        context_window_optimization = true;
        # Keep the model resident; a reload on every press is the whole latency
        # budget on this card.
        on_demand_loading = false;
        # Whisper treats this as preceding context, so it biases spelling and
        # vocabulary toward the terms below. The config deliberately keeps no
        # text.replacements table; a word that still comes out wrong needs a
        # better prompt term or a larger model.
        initial_prompt = "Technical dictation about NixOS, nixpkgs, Nix flakes, Home Manager, niri, Quickshell, neovim, opencode, T3 Code, voxtype, Wayland, systemd, and DuskyElf.";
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

  systemd.user.services.voxtype = {
    # The PCI device exists at login when the dGPU is bound, and the powersave
    # modes remove it. Gating on it means a login or niri restart after a
    # powersave leaves dictation off, and power.sh's performance restart starts
    # it once the device is back.
    Unit = lib.optionalAttrs (hostConfig.hardware.gpu.pciPath != null) {
      ConditionPathExists = hostConfig.hardware.gpu.pciPath;
    };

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
}
