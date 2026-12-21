# Nixpkgs pins are named by channel and purpose, on separate movement tracks

There is not one nixpkgs. Stable 26.11 is the daily-moving base, `nixpkgs-unstable-small-daily` carries pi and floats daily, `nixpkgs-unstable-frozen` moves only by hand for tools missing in stable and the zen-browser build base, `nixpkgs-kernel-update` moves only through kernel CI, and `nixpkgs-voxtype-fork` is a separate hand-moved instance carrying the voxtype daemon package no channel ships. Mixing these channels on purpose is the point, and the 26.11 migration that deleted the small-daily pin and moved its consumers to stable was reverted the same day because only the frozen consumers were supposed to move.

## Consequences

- The daily run re-locks only the pins a host names in `dailyUpdate.pins`. A pin not named keeps its locked rev.
- Moving a frozen or kernel pin by hand silently changes what CI built or what was frozen for a reason, so both moves are deliberate acts.
- Each track is one nixpkgs instance in `lib/pkgs.nix`, and the kernel instance carries no overlays, because a new derivation there would miss the signed cache and cost a two-hour local kernel build.
