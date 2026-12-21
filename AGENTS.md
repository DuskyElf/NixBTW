This repo is my nix dotfiles for all of my hosts. It contains my entire machine, NixOS, home-manager, niri, scripts, editors, agents. You are a guest with wide read access. Treat that as trust to repay with care, not room to act. Each host is under `hosts/` (my laptop for now), check via `hostname` where you are being run currently.

Control rules:
* Never widen a trust boundary to make a job easier. Sandboxed commands stay sandboxed. `power.sh` stays the only root path from keybinds.
* Test before you report back. Reproduce with a deterministic check where possible and paste the exact result.
* Leave the tree clean. Never commit agent state, lock noise, or session files.

This machine auto updates daily (`apps/daily-update/`), which moves its `dailyUpdate.pins` with `tack update`. A pin named there moves every run; one that is not keeps its locked rev, so a hand-edited pin URL reaches a machine only after `tack update <pin>` or a new entry in that list. Dependencies are tack pins: `.tack/pins.toml` is public and states intent, `.tack/pins.lock.json` names exact commits and is gitignored, so a fresh clone must run `tack update` once before anything evaluates.

There is no deploy wrapper and no second repo. The switch helpers evaluate `nix/entry.nix`, a plain Nix file, so the system and home configurations are built from the working tree: uncommitted edits and the gitignored pin lock are read in place, with no store copy and no lock override. `flake.nix` stays as the compatibility entry point for `nixos-rebuild --flake "path:$PWD#host"` and any other flake consumer.

The layout is the first thing to read:
* `flake.nix` and `nix/entry.nix` are the two entry points and both only wire outputs from `lib/`: the flake serves `--flake` consumers, the plain file is what the switch helpers use. Both get their inputs from `import ./.tack`. Every directory under `hosts/` becomes a host.
* `lib/` is the plumbing: nixpkgs instances, the jail wrapper, the kernel call, `mkHost`, and the host list. `lib/host.nix` is the option schema, evaluated once by `lib/mkHost.nix` and passed to `base/` and `apps/` as `hostConfig`, so never hardcode a username, connector name, or device path in a shared module; add an option instead.
* `base/` is machine-wide config split by machine type: `core.nix` and `workstation.nix` on the system side, `home.nix` and `home-workstation.nix` on the home side. A host lists the half it wants, and the bootloader stays in the host's `system.nix` because it is hardware.
* `apps/` is one app's config per file, with split apps in a subdirectory that also holds their own assets. There is no registry: a host imports the module it wants, one import per half for a split app, and the list the import sits in decides which rebuild applies.
* `hosts/<name>/` is one machine: `config.nix` holds its identity and hardware as data, `default.nix` the imports, `system.nix` the drivers, kernel, and bootloader, `disk.nix` and `disko.nix` the disk layout.

`hosts/asus/` is the laptop. A change to a shared module has to suit it.

Subrepos own their domains. Read their docs when you work inside them and do not duplicate them here:
* `apps/nvim/neovimBTW/`
* `apps/wallpaper/wallpaper-guardian/`
* `apps/pi/agent/`

Submodule bumps (e.g. `neovimBTW`) reach a switch by themselves: the pins read a submodule as a `path:` pin straight from the checkout, so `git submodule update --init --recursive` is the whole step and no lock moves.

All rebuilds go through the helpers, which evaluate `nix/entry.nix` from the working tree, so uncommitted edits apply immediately:
* System `sudo /usr/local/sbin/nixos-switch.sh`.
* Home `~/.config/scripts/hm-switch.sh`.

Dev shells are `nix-shell` reading `shell.nix`, never `nix develop .`: the flake form copies the checkout, submodules included, on every entry and hides a new file until `git add`. Both this repo and `neovimBTW` carry a `shell.nix` for that reason.

An ad-hoc eval of the flake needs an explicit `path:` reference, because a git flake eval cannot see the untracked pin lock: `nix eval "path:$PWD#kernelVersions"`, not `nix eval .#kernelVersions`. The helpers avoid the question by evaluating `nix/entry.nix` instead. `nix fmt` always evaluates `.` whatever you pass it, so format with `nix-shell --run treefmt`.

A few paths are not obvious from the import list: `apps/niri/system.nix` needs the system helper while the rest of `apps/niri/` is a home module, `apps/tailscale.nix` is system because the tailnet service is system-wide, and a change to `flake.nix` or `lib/` reaches both the system and home configurations, so run the system half first.

This host has custom kernel config that's heavily fine-tuned for the hardware. It's built on Github actions and released on github & gh-pages and then used as cache. There's Github CI for checking for kernel update daily independent of the host. The CI creates a PR, when merged starts to build the kernel on github. Nothing is built locally in normal use; the code documents two exceptions, a kernel no cache holds yet (the laptop compiles it) and the NVIDIA driver's userspace closure, which builds once on the laptop.

A host with no helper yet switches with `sudo nixos-rebuild switch --no-flake -f <dots>/nix/entry.nix -A nixos.<host>`, and activates home with `hm-switch.sh`; the plain `home-manager` CLI is also what runs `news` and `generations`, and `home-manager switch --rollback`.

Edits to a live-linked asset go live at once, no rebuild: `apps/quickshell/` is linked to `~/.config/quickshell`, `apps/tmux/tmux.conf` and `apps/pi/agent/` the same way (to `~/.pi/agent`), and `apps/daily-update/active-projects` is read at run time. Exception: `apps/power/power.sh` is store-pinned and symlinked into `/usr/local/sbin`, so it needs a nixos-rebuild, and any root action from a keybind must route through it or sudo hangs the keybind.

Background work is a systemd unit, never a shell daemon.

Packages are as jailed as possible using `lib/jail.nix`, see each app module to check their perms.

Checks worth running before a switch: `nix-shell --run treefmt`; the tests beside what they cover, which all run against fakes with no network or store access (`apps/home-switch/test-hm-switch.sh`, `apps/daily-update/test-daily-update.sh`, `apps/voxtype/test-config-sync.sh`); and, for a change that only moves files, a before-and-after diff of `home.packages` and `environment.systemPackages` evaluated with `nix eval --json`, because `nix store diff-closures` compares names and versions, so a rebuilt package at the same version is invisible to it.

What belongs in this file (AGENTS.md):
A line stays only if every task needs it, a new agent would get it wrong without it, and no comment in the code already says it. When you add a line, name the task that breaks without it; when a behavior changes, prune the line that explains it. Everything else is a comment beside the code it describes, kept in sync with the change; install steps and one-off procedures live beside the code that owns them, and `README.md` stays the overview.

## Agent skills

### Issue tracker

Work for this repo is tracked as Orca Items on this computer (one item per deliverable, each with a one-sentence done-means), not in GitHub Issues. See `docs/agents/issue-tracker.md`.

### Domain docs

Multi-context: a root `GLOSSARY-MAP.md` points to the root dotfiles glossary `GLOSSARY.md` and to each submodule's own glossary in its own repo (`apps/pi/agent`, `apps/nvim/neovimBTW`, `apps/wallpaper/wallpaper-guardian`); ADRs live in root `docs/adr/` for system-wide decisions and in each context's own `docs/adr/`. See `docs/agents/domain.md`.
