# Root paths are store-pinned scripts with narrow sudo rules, and `power.sh` is the only root path from keybinds

`power.sh` runs as root from a keybind behind one `NOPASSWD` rule, so it is built as a store copy with a fixed `PATH` of store paths, linked into `/usr/local/sbin`, and a bare `sh -c` or caller-`PATH` resolution inside it would hand root to anything running as the user. The sudo timestamp cache is off, the `input` group was removed because it could read the sudo password, and `trusted-users` is pinned to root for the same reason. The system switch helper follows the same shape: a store copy with a pinned `PATH` behind a rule whose empty argument list allows no arguments at all. Both helpers still evaluate or read a writable checkout only in the sense a hand rebuild does, minus the password, and that residual trust is documented rather than hidden.

## Consequences

- Editing `power.sh` does nothing live. It reaches root only through a rebuild installing the new store copy, so a manual switch is preceded by auditing root-visible changes.
- A root action from a keybind must route through `power.sh` or sudo hangs the keybind.
- The two root paths the sudo rule names share one directory derived from a single host option, so they cannot drift onto separate ones.
