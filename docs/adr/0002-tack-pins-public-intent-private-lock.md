# Dependencies are tack pins, with a public intent file and an untracked lock

Superseded by [0013](0013-one-daily-ci-workflow-commit-last.md): the lock is now tracked and committed by the daily CI run.

Every dependency is a tack pin: `.tack/pins.toml` states intent and is public, while `.tack/pins.lock.json` names exact commits and stays out of this repository, and `import ./.tack` returns the pins as flake-shaped inputs. This replaced flake inputs, where keeping three nixpkgs channels straight took a wall of `follows` lines, every submodule bump needed a lock move, and the lock naming exact revisions could not live in the public repo. One `[all_follow]` in `pins.toml` now replaces that wall, and `nixpkgs-kernel-update` is rev-pinned in its URL because CI builds the exact kernel closure the laptop substitutes and has no lock of its own.

## Consequences

- A fresh clone must run `tack update` once before either entry point can resolve.
- A hand-edited pin URL reaches a machine only after `tack update <pin>` or a new entry in the daily pin list.
- Rollback for the lock is local (`tack undo`), since no lock is versioned here.
- The lock is seeded into new worktrees through `.worktreeinclude`, so identical trees evaluate against the same pins without publishing exact versions.
