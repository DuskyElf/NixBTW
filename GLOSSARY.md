# Dotfiles

The root context is the whole-machine NixOS and home-manager configuration in this repository: hosts, shared base modules, per-app modules, dependency pins, and the helpers that switch them. Terms belonging to a submodule context live in that submodule's own glossary, reached through [GLOSSARY-MAP.md](./GLOSSARY-MAP.md), and are not redefined here.

## Language

**Half**:
Unqualified, one of the two configurations a host rebuilds: the system half or the home half, as `mkHost` checks an import against. Inside an app directory the same word also means that app's own portion (the daily update's user half lives in its `home.nix`), so qualify it by context wherever the two readings could meet.
_Avoid_: Bare "half" for an app portion when the configuration is meant

**Tack pin**:
A dependency named in `.tack/pins.toml`, which states intent publicly in this repository. `import ./.tack` returns the pins in a flake-shaped `inputs` set, so code reading `inputs.<name>` is reading a tack pin; "input" there names the access shape, not a flake input.
_Avoid_: Flake input for a tack pin outside the `inputs` access shape

**Pin lock**:
The generated `.tack/pins.lock.json` naming exact commits for the **Tack pins**. It is tracked in this repository and committed by the daily CI run after a successful build and publish, so a fresh clone evaluates immediately.
_Avoid_: flake.lock

**Pin track**:
How a **Tack pin** is allowed to move, on an axis separate from the daily run's pin list. The header of `.tack/pins.toml` names three: daily pins float every run, gated pins move by their own gate, and frozen pins move by hand. Pins.toml also follows home-manager and stylix on their 26.11 refs and voxtype on its v1.3.2 tag, while the voxtype package itself comes from the hand-moved `nixpkgs-voxtype-fork` pin; those are ref-following pins on their own updaters, not a fourth named track.
_Avoid_: Treating track and daily-list membership as the same fact

**Daily pin**:
A **Tack pin** named in a host's `dailyUpdate.pins`, re-locked by the daily run. Membership decides only that the run re-locks it: for a floating-ref pin that floats it forward, and for the rev-pinned kernel pin it merely re-locks to the rev `pins.toml` already names, which is how a merged kernel PR reaches the machine. A pin not named keeps its locked rev. "Floating pin" in comments means a pin whose ref can float under `tack update`, which is not quite the daily list.
_Avoid_: Floating pin, for the daily list as a whole

**Frozen pin**:
A **Tack pin** kept at a fixed ref and moved only by hand, for tools missing from the stable channel, build bases that must not drift, or packages no channel carries yet. Unqualified in `pins.toml` it names that hand-moved class, not only the `nixpkgs-unstable-frozen` channel pin.
_Avoid_: Stable pin unless the stable channel is meant

**Gated pin**:
A **Tack pin** whose rev moves only through its own review gate, currently `nixpkgs-kernel-update`, moved by kernel CI alone. It sits in `dailyUpdate.pins` only so the daily run re-locks it to the gated rev; naming it there does not make it a **Daily pin** in the floating sense.
_Avoid_: Daily kernel pin

**Power helper**:
The root helper behind the power keybind, `power.sh`, store-pinned and installed on a narrow sudo path whose fixed `PATH` and argument shape are part of its trust boundary. Edits reach root only through a rebuild that installs the new store copy. Bare "helper" is overloaded across the switch, power, and reboot helpers, so prefer the compound name.
_Avoid_: Root script, bare helper

**Jail**:
A sandbox wrapper from `lib/jail.nix` around a package, granting only the paths and access its combinators name. Apps are jailed where that works; every not-jailed exception is a deliberate, documented choice in its module. Usage in comments prefers "not jailed" ("installed plain, not jailed") over the commit-message spellings "unjailed" and "un-jailed".
_Avoid_: Sandbox for the whole machine, unjailed

**Signed kernel cache**:
The binary cache that serves this machine's tuned kernel and the out-of-tree nvidia module built against it, keyed and signed so the laptop substitutes what CI built instead of compiling it. This is the preferred name; the same cache is called "signed cache" and "binary cache" in adjacent comments and a "substituter" when naming its Nix setting. Narinfos are served from the project page while the nar files themselves live as release assets.
_Avoid_: Local kernel build, bare substituter for this cache

**Entry point**:
Unqualified, either of the two files that only wire outputs from `lib/`: `flake.nix` for consumers that ask with `--flake`, and the plain `nix/entry.nix` the switch helpers use. Neither computes a machine of its own. In jail and power comments the same words name the executable invoked (a "jailed entry point", a "keybind entry point"); qualify those readings, because the unqualified term belongs to the wiring files.
_Avoid_: Main flake
