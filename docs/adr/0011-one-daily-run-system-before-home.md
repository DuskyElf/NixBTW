# One daily run updates, switches system before home, and collects, as a systemd unit

Partly superseded by [0013](0013-one-daily-ci-workflow-commit-last.md): the laptop run no longer re-locks pins. Its ordering guarantees stand.

Five timers that each did part of a morning's work, in an order set by accident of clock times, were replaced by one daily run: re-lock the host's named pins, rebuild and switch the system, then switch home, pin the listed devshells, and collect the store, with collection running even when an earlier step failed. System goes before home because a change spanning both halves, such as a `power.sh` argument and its niri caller, needs the new store copy installed before home activation calls into it, and a failed system switch therefore skips the home half. Merging a pin, kernel PR included, is then enough, because the run applies it, and background work is a systemd unit, never a shell daemon.

## Consequences

- A boot that missed timers no longer fires all of them at once.
- A pull or re-lock that rewrites the run script hands over to the new copy as a child, and an in-progress human rebase or merge stops the run instead of being guessed at.
- The store optimiser that saved nothing on a walk of 1.6M paths was removed entirely, along with the `dailyUpdate.optimise` option and its monthly timer, and collection markers are written from an exit trap so a switch that restarts the display manager cannot swallow them.
