# The tuned kernel is built in GitHub Actions and applied by merging a bump PR

Superseded by [0013](0013-one-daily-ci-workflow-commit-last.md): the gate is now the daily build, not a PR merge.

The asus kernel is selected by one rule, in `hosts/asus/stable-kernel.nix`: the newest series that already has a stable patch release at the pinned rev, deliberately neither mainline `linuxPackages_latest` nor the LTS `linuxPackages`. A daily GitHub Actions check compares the kernel a candidate pin yields against the pinned one, using the flake's `kernelVersions` output, and stages any advance as a PR whose merge is the manual gate that triggers the build. GitHub Actions then builds that exact kernel and publishes it to the signed cache, and the laptop substitutes it. A kernel no cache holds yet is the documented exception where the laptop compiles it, and the local kernel-update timer was dropped because GitHub notifications cover it.

## Consequences

- A new kernel series arrives as an ordinary pin bump, not an edit to host files.
- Merging the kernel PR is only half the gate until the daily run applies it, which is why the daily run is the one that rebuilds the system.
- The `kernelVersions` output is the one question CI asks, so kernel selection is never re-derived in workflows.
