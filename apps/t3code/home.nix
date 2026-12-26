# T3 Code on a desktop: Numtide's package, its URL scheme, and the repair
# for its headless browser download.
{
  config,
  llm-agents,
  ...
}:
let
  # Numtide's llm-agents t3code, built against their pinned nixpkgs and
  # published to their binary cache: a pin move downloads the 1.2 GB app
  # instead of compiling it here. The wrapper puts codex, claude-code,
  # grok, and opencode on its PATH and disables its telemetry by default.
  # The llm-agents pin moves daily through `dailyUpdate.pins`. This
  # replaces the local pkgs/t3code recipe (nixpkgs recipe on the stable
  # set, hand-locked hashes), which is deleted with this switch.
  #
  # Two packages: `t3code` is the CLI/server wrapper (bin/t3) and carries
  # no desktop entry; `t3code-desktop` is the wrapper's desktop output
  # (the electron app and its t3code.desktop entry). Installing only the
  # first leaves the scheme handler below pointing at a missing entry.
  t3code = llm-agents.t3code;
  t3code-desktop = llm-agents.t3code-desktop;
in
{
  home.packages = [
    t3code
    t3code-desktop
  ];

  # T3 Code calls `xdg-mime default` for its own scheme at launch, which does
  # nothing while mimeapps.list is a read-only store link (base/home.nix owns
  # it), so the scheme is declared here, against the packaged desktop entry.
  xdg.mimeApps.defaultApplications."x-scheme-handler/t3code" = "t3code.desktop";

  # T3's downloads are already on disk by the time a switch runs, so this
  # repairs them without a watcher. Anchored to the package install so the
  # Chromium the shim points at exists on a first switch.
  home.activation.t3HeadlessChromeShim = config.lib.dag.entryAfter [
    "installPackages"
  ] "run ${./chrome-shim.sh}";
}
