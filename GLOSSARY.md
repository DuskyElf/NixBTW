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
The generated `.tack/pins.lock.json` naming exact commits for the **Tack pins**. It is tracked in this repository and committed by the daily CI run after a successful build and publish, so a fresh clone evaluates immediately once its submodules are initialized (`git submodule update --init --recursive`); the home configuration reads the path:-pinned submodule trees.
_Avoid_: flake.lock

**Pin track**:
How a **Tack pin** is allowed to move, on an axis separate from the daily run's pin list. The header of `.tack/pins.toml` names three: daily pins float every run, gated pins move by their own gate, and frozen pins move by hand. Pins.toml also follows home-manager and stylix on their 26.11 refs and voxtype on its tag, pinned to the version `nixpkgs-unstable-small-daily` packages, while the voxtype package itself comes plain from that daily pin (its module is dormant and unimported until nixpkgs and upstream both carry the latest voxtype); those are ref-following pins on their own updaters, not a fourth named track.
_Avoid_: Treating track and daily-list membership as the same fact

**Daily pin**:
A **Tack pin** named in a host's `dailyUpdate.pins`, moved by the daily CI run and committed to main with the lock it built. The laptop's daily run applies that commit and never re-locks a pin. A pin not named keeps its locked rev, except `nixpkgs-kernel-update`, which the daily run always names explicitly (forward-only), so omitting it from a host's list does not freeze it. "Floating pin" in comments means a pin whose ref can float under `tack update`, which is not quite the daily list.
_Avoid_: Floating pin, for the daily list as a whole

**Frozen pin**:
A **Tack pin** kept at a fixed ref and moved only by hand, for tools missing from the stable channel, build bases that must not drift, or packages no channel carries yet. Unqualified in `pins.toml` it names that hand-moved class, not only the `nixpkgs-unstable-frozen` channel pin.
_Avoid_: Stable pin unless the stable channel is meant

**Gated pin**:
A **Tack pin** whose rev moves only through its own build gate, currently `nixpkgs-kernel-update`. The daily CI run re-locks it from its release branch and holds it at its locked rev whenever any host would go backwards; the gate is the successful build, not a merge.
_Avoid_: Daily kernel pin

**Power helper**:
The root helper behind the power keybind, `power.sh`, store-pinned and installed on a narrow sudo path whose fixed `PATH` and argument shape are part of its trust boundary. Edits reach root only through a rebuild that installs the new store copy. Bare "helper" is overloaded across the switch, power, and reboot helpers, so prefer the compound name.
_Avoid_: Root script, bare helper

**Jail**:
A sandbox wrapper from `lib/jail.nix` around a package, granting only the paths and access its combinators name. Apps are jailed where that works; every not-jailed exception is a deliberate, documented choice in its module. Usage in comments prefers "not jailed" ("installed plain, not jailed") over the commit-message spellings "unjailed" and "un-jailed".
_Avoid_: Sandbox for the whole machine, unjailed

**Declared package**:
A derivation named at its definition site: `passthru.declaredForCache` on the package's own definition, or the kernel and nvidia driver a host selected. The flake's `declaredPackages` output lists them per host as derivation paths, the same way `dailyPins` exposes the pin list. One declaration decides both halves: the daily run builds declared packages and only declared packages, and publishes their closure paths that CI actually built (a local build log exists), that no public cache serves, and that are not downloads, wrappers or generated config. A declared derivation in no closure fails the run red. Undeclared packages are never built or published by CI; a heavy one compiles on the laptop, and that local build is where the next declaration is decided.
_Avoid_: heavy path, heavy compilation (the retired build-log criterion)

**Signed kernel cache**:
The binary cache that serves declared packages' locally built paths the public caches lack (the tuned kernel, the out-of-tree nvidia module, Rust and Go builds), as one signed daily release, keyed and signed so the laptop substitutes what CI built instead of compiling it. The site serves the newest two daily releases. This is the preferred name; the same cache is called "signed cache" and "binary cache" in adjacent comments and a "substituter" when naming its Nix setting. Narinfos are served from the project page while the nar files themselves live as release assets.
_Avoid_: Local kernel build, bare substituter for this cache

**Entry point**:
Unqualified, either of the two files that only wire outputs from `lib/`: `flake.nix` for consumers that ask with `--flake`, and the plain `nix/entry.nix` the switch helpers use. Neither computes a machine of its own. In jail and power comments the same words name the executable invoked (a "jailed entry point", a "keybind entry point"); qualify those readings, because the unqualified term belongs to the wiring files.
_Avoid_: Main flake
