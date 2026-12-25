# One daily CI workflow moves the pins, builds, publishes the cache, and commits last

Superseded in part by [0014](0014-publish-by-declaration.md): the run no longer builds both full closures or scopes publishing by build log, only declared packages build and publish. Commit-last and retention below still stand.

One GitHub Actions workflow (`.github/workflows/daily.yml`) owns the whole daily rotation. It re-locks exactly the pins named in the hosts' `dailyUpdate.pins` (read through the flake's `dailyPins` output) plus the kernel pin, named explicitly so frozen pins cannot float. The kernel pin's intent URL names its release branch and the tracked lock records the exact rev; a forward-only guard holds the kernel pin at its locked rev when any host would go backwards, while the other pins still move. The run builds the full system and home closures against the candidate lock, checks the kernel config, applies any banner version edits, publishes heavy compilations to the signed cache as one daily release, deploys and verifies the cache site through the reusable `publish-cache` workflow, and only then commits the lock and banner edit directly to main. Any failure commits nothing. Publishing is scoped by build log: only paths whose builder ran a compiler and that no public cache serves are published, signed, with the PACKAGED manifest uploaded last. Retention keeps the newest two daily releases and the site serves their union, so reverting the last daily commit stays substitutable. The pin lock is tracked, superseding [0002](0002-tack-pins-public-intent-private-lock.md), and the build replaces the merge gate of [0005](0005-kernel-built-in-ci-behind-a-merge-gate.md) and the kernel-only publishing of [0006](0006-publish-the-kernel-and-nvidia-module-to-the-signed-cache.md). The laptop's daily run is apply-only and never re-locks a pin, superseding the re-lock half of [0011](0011-one-daily-run-system-before-home.md), whose ordering and collection guarantees stand.

## Consequences

- A fresh clone evaluates immediately; CI and the laptop read the same tracked lock.
- A broken pin set fails red in CI and never lands on main; yesterday's lock keeps running the machine.
- Downloads, wraps and generated config stay unpublished and may build locally; only real compilations are published.
- Rolling back further than one daily commit falls back to local building for heavy paths.
- No branch protection is added: main accepts direct pushes from the workflow token, verified before enabling the schedule. No new secrets beyond the existing cache signing key.
