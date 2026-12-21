{
  inputs,
  lib,
  pkgs,
  hostConfig,
  ...
}:
let
  cache = hostConfig.cacheRoot;
in
{
  home.packages = with pkgs; [
    rustc
    cargo
    clippy
    nodejs
    # The jail-tools extension resolves bwrap by absolute path from the
    # Nix profile bin dirs, and the agent package no longer carries it,
    # so the home profile must carry bubblewrap itself.
    bubblewrap
    # Item 58: jailed bots and workers resolve orca, uv and uvx by name,
    # and the jail guest PATH is only the user and system profile bin
    # dirs, so both belong in the user profile beside nodejs and
    # bubblewrap. Orca is the llm-agents pin package apps/custom-tooling.nix
    # passes to the agent whole as its orcaCli, never the nixpkgs namesake.
    uv
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.orca
    python3
    sccache
  ];

  # Caches live under hostConfig.cacheRoot so parallel worktrees stop rebuilding
  # the same dependencies. The default is a directory in the home on disk, so
  # the caches persist across boots and every host shares the same layout.
  home.sessionVariables = {
    # sccache defaults to a 10G cap, more disk than these caches need.
    SCCACHE_CACHE_SIZE = "4G";
    SCCACHE_DIR = "${cache}/sccache";
    # The store path, not the name: this variable is inherited into nix-shell and
    # project devShells where sccache is not on PATH, and a wrapper that cannot
    # be found fails every rustc call instead of falling back.
    RUSTC_WRAPPER = lib.getExe pkgs.sccache;
    # Cargo's incremental mode makes every rustc call non-cacheable, so sccache
    # reports the compile and does nothing. Turning it off is what makes the
    # wrapper do work.
    # The final link of a bin crate is never cached either way.
    CARGO_INCREMENTAL = "0";

    # npm's cache, not pnpm's store: npm is what is installed, and it ignores
    # store-dir. Add the pnpm store dir here when pnpm lands.
    NPM_CONFIG_CACHE = "${cache}/npm";
    UV_CACHE_DIR = "${cache}/uv";
    GOCACHE = "${cache}/go-build";
  };
}
