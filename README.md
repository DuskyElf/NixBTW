# NixBTW

![NixBTW banner, a terminal window over the stack list](assets/nixbtw-banner.png)

My NixOS config in one place :P. Everything is declarative, and most of it
is defined through home-manager. Apps get jailed with
[jail.nix](https://git.sr.ht/~alexdavid/jail.nix) via bubblewrap wherever
possible, through the shared wrapper in [lib/jail.nix](lib/jail.nix). The
kernel is fine-tuned for this machine in
[hosts/asus/system.nix](hosts/asus/system.nix), and GitHub Actions builds
it into a Cachix cache the laptop substitutes from.

My stack:

- [niri](apps/niri/home.nix): the Wayland desktop
- [Zen Browser](apps/zen-browser.nix): daily browser
- [foot](apps/foot.nix): terminal
- [Neovim](apps/nvim.nix): editor
- [Quickshell](apps/quickshell.nix): shell widgets
- [voxtype](apps/voxtype.nix): voice typing
- [tmux](apps/tmux.nix) and [zsh](apps/zsh.nix): shell

It fixed the annoying parts of running a rolling laptop for years. Kernel
updates stopped meaning a long compile on the machine I was trying to use,
the daily timer and my manual switch run the exact same helper, and the
channel mix is pinned on purpose instead of drifting into whatever was
current that week.

## The cool part

**Kernel bumps build themselves.** One daily GitHub Actions run moves the
pins, evaluates both top level derivations, builds and pushes only the
[declared packages](docs/adr/0014-publish-by-declaration.md) to the
[Cachix cache](docs/adr/0016-cachix-replaces-the-pages-signed-cache.md), and only
then commits the lock to main. The laptop run applies it and builds nothing.
The one exception is a kernel no cache holds yet, where the daily run
skips the switch rather than compiling it here.

**Pins with a tracked lock.** Channels mix by purpose, not by accident.
[Tack](docs/adr/0013-one-daily-ci-workflow-commit-last.md) keeps the intent
in [pins.toml](.tack/pins.toml) and the resolved commits in the tracked
[pins.lock.json](.tack/pins.lock.json), committed by the daily CI run, so a
clone evaluates immediately. Clone recursively (or run
`git submodule update --init --recursive`) first: the home configuration
reads the `neovimBTW` and `wallpaper-guardian` submodule trees.

| Track | Carries |
|---|---|
| `nixpkgs-unstable-frozen` | zen-browser build base and pinned inputs |
| `nixpkgs-unstable-small-daily` | pi and the daily-moving tools |
| `nixpkgs-kernel-update` | the tuned kernel |
| stable 26.11 | the rest |

**No wrapper flake, no ceremony.** The helpers [evaluate the working tree
directly](docs/adr/0003-flake-free-entry-evaluates-working-tree.md), so what
is on disk is what switches. The [one daily run](docs/adr/0011-one-daily-run-system-before-home.md)
uses the same system helper you run by hand below.

> The niri and voxtype flakes stay for their Home Manager modules.
> Decisions live in the [glossary](GLOSSARY.md) and [ADRs](docs/adr/),
> traced to the commits that earned them.

## Rebuild

System, through the helper the daily timer also uses:

```sh
sudo /usr/local/sbin/nixos-switch.sh
```

Home:

```sh
~/.config/scripts/hm-switch.sh
```

A host with no helper yet switches explicitly. There is no wrapper flake: the
helpers evaluate `nix/entry.nix` straight from the checkout, so the flake is only
there for anything that asks for `--flake "path:$PWD#host"`.

```sh
sudo nixos-rebuild switch --no-flake -f ~/dotfiles/nix/entry.nix -A nixos.asus
```

## Development shell

```sh
nix-shell
```

`shell.nix` reads the same pins and evaluates in place, so entering it copies
nothing of this tree and a new file needs no `git add`. The `neovimBTW` submodule
has its own `shell.nix` with the Neovim plugin environment.

## This is not a template

The asus hardware files (disk layout, BIOS offsets, undervolt values, and the
kernel tuning) describe this one laptop. A second machine gets its own
`hosts/<name>` and a real hardware config.
