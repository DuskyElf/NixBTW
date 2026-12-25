# Switch helpers evaluate `nix/entry.nix` from the working tree; the flake is compatibility only

Partly superseded by [0013](0013-one-daily-ci-workflow-commit-last.md): the lock is tracked, so the `path:` requirement for the pin lock no longer applies. The working-tree evaluation stands.

Both switch helpers evaluate the plain file `nix/entry.nix` against the live checkout, so uncommitted edits and the gitignored pin lock apply immediately and nothing is copied to the store. This dropped the deploy wrapper and its second flake with a `path:` override, which existed only because a git flake cannot see the untracked lock. `flake.nix` remains as the compatibility entry point for `--flake "path:$PWD#host"` consumers, but it is not a second model: it wires the same outputs from `lib/`.

## Consequences

- Ad-hoc flake evaluation needs an explicit `path:` reference, because a git flake eval cannot see the untracked pin lock.
- Format with the dev shell (`nix-shell --run treefmt`), since `nix fmt` always evaluates `.` and cannot see the lock.
- A change to `flake.nix` or `lib/` reaches both configurations, so the system half is switched first.
