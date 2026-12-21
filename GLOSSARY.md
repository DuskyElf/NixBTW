# Dotfiles

The root context is the whole-machine NixOS and home-manager configuration in this repository: hosts, shared base modules, per-app modules, dependency pins, and the helpers that switch them. Terms belonging to a submodule context live in that submodule's own glossary, reached through [GLOSSARY-MAP.md](./GLOSSARY-MAP.md), and are not redefined here.

## Language

**Host**:
One machine described by a directory under `hosts/`. A host states its identity and hardware-linked facts as data once, and shared `base/` and `apps/` modules read those facts instead of restating them.
_Avoid_: Machine template, generic host

**hostConfig**:
The evaluated identity of a **Host**, produced against the schema in `lib/host.nix` and passed to both the system and home configurations. It carries the account, names, and hardware facts other modules assume.
_Avoid_: Host options, hostVariables

**mkHost**:
The builder in `lib/` that evaluates a **Host** file once and assembles its NixOS and home-manager configurations from `base/`, the host's own modules, and the apps it imports.
_Avoid_: Host factory

**Base**:
The machine-wide configuration every suitable host takes, split into the half needed on any machine and the workstation half that assumes a desktop session.
_Avoid_: Common config, shared system

**App**:
One application's configuration, kept in one file or one directory under `apps/` with any assets it reads beside the module that owns them. A host enables an app by importing its module into the **Half** that rebuilds it. Preferred over "app module" when naming the owner; "module" alone names any Nix file unit, including `base/` files that are not apps.
_Avoid_: Package set, cli or gui bucket

**Split app**:
An **App** with a `home.nix` **Half** and a `system.nix` **Half**, where the list a host imports each half into decides whether it belongs to the home or system rebuild.
_Avoid_: Dual module

**Half**:
Unqualified, one of the two configurations a host rebuilds: the system half or the home half, as `mkHost` checks an import against. Inside an app directory the same word also means that app's own portion (the daily update's user half lives in its `home.nix`), so qualify it by context wherever the two readings could meet.
_Avoid_: Bare "half" for an app portion when the configuration is meant

**Tack pin**:
A dependency named in `.tack/pins.toml`, which states intent publicly in this repository. `import ./.tack` returns the pins in a flake-shaped `inputs` set, so code reading `inputs.<name>` is reading a tack pin; "input" there names the access shape, not a flake input.
_Avoid_: Flake input for a tack pin outside the `inputs` access shape

**Pin lock**:
The generated `.tack/pins.lock.json` naming exact commits for the **Tack pins**. It is not tracked in this repository, so a fresh clone runs `tack update` once before anything evaluates.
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

**Path pin**:
A **Tack pin** whose URL is `path:` into this checkout, used for submodule contexts so a switch reads the submodule working tree and a bump moves the submodule commit here rather than a locked rev.
_Avoid_: Local input, rev pin

**Switch helper**:
A script that rebuilds one half of the machine from this checkout. The system helper is store-pinned, while the home helper is an out-of-store symlink to this checkout, so an edit to it takes effect without a rebuild. Both helpers evaluate `nix/entry.nix` in place, so uncommitted edits and the untracked **pin lock** are part of the evaluation.
_Avoid_: Deploy wrapper, rebuild alias

**Power helper**:
The root helper behind the power keybind, `power.sh`, store-pinned and installed on a narrow sudo path whose fixed **PATH** and argument shape are part of its trust boundary. Edits reach root only through a rebuild that installs the new store copy. Bare "helper" is overloaded across the switch, power, and reboot helpers, so prefer the compound name.
_Avoid_: Root script, bare helper

**Daily update**:
The single daily run, as a systemd unit and never a shell daemon, that re-locks the named **Daily pins**, rebuilds system before home, pins listed devshells, and collects the store.
_Avoid_: Morning timers

**Jail**:
A sandbox wrapper from `lib/jail.nix` around a package, granting only the paths and access its combinators name. Apps are jailed where that works; every not-jailed exception is a deliberate, documented choice in its module. Usage in comments prefers "not jailed" ("installed plain, not jailed") over the commit-message spellings "unjailed" and "un-jailed".
_Avoid_: Sandbox for the whole machine, unjailed

**Signed kernel cache**:
The binary cache that serves this machine's tuned kernel and the out-of-tree nvidia module built against it, keyed and signed so the laptop substitutes what CI built instead of compiling it. This is the preferred name; the same cache is called "signed cache" and "binary cache" in adjacent comments and a "substituter" when naming its Nix setting. Narinfos are served from the project page while the nar files themselves live as release assets.
_Avoid_: Local kernel build, bare substituter for this cache

**Stable kernel selector**:
The rule in `hosts/asus/stable-kernel.nix` that picks the newest kernel series already carrying a stable patch release at the pinned nixpkgs rev, rather than the mainline or LTS aliases.
_Avoid_: linuxPackages_latest, linuxPackages

**Substituter**:
A binary-cache URL, with its trusted public key, declared once for the machine. The **signed kernel cache** is one such substituter alongside upstream caches.
_Avoid_: Cache mirror

**Kernel versions output**:
The flake output reporting, per **Host**, the version of the kernel that host runs. CI asks it one question of a candidate pin instead of re-deriving a host's kernel selection.
_Avoid_: Kernel check script

**Disk layout**:
The asus installer layout, a 200 GiB compressed f2fs root with home taking the remainder, described separately from the installed system so only an install reads it.
_Avoid_: Partition scheme in shared modules

**Dev shell**:
The development environment from `shell.nix`, entered with `nix-shell` so the checkout is evaluated in place. It is not a flake dev shell, which would copy the tree to the store on every entry.
_Avoid_: nix develop shell

**Entry point**:
Unqualified, either of the two files that only wire outputs from `lib/`: `flake.nix` for consumers that ask with `--flake`, and the plain `nix/entry.nix` the **switch helpers** use. Neither computes a machine of its own. In jail and power comments the same words name the executable invoked (a "jailed entry point", a "keybind entry point"); qualify those readings, because the unqualified term belongs to the wiring files.
_Avoid_: Main flake
