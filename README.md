# NixBTW

![NixBTW banner, a terminal window over the stack list](assets/nixbtw-banner.png)

Banner designed by Designer with Muse Ember 1.1 and DeepSeek v4.1 flash. The pixel Nix snowflake in it comes from NixOS artwork, the snowflake Simon Frankau drew for a 2009 Haskell logo contest and Tim Cuthbertson redesigned in hexagon form in 2015, CC BY 4.0. zsh mark by Reblaze, art direction Justin Dorfman, designed by Guist, CC BY-SA 4.0. Tool marks in the banner identify each tool and are not NixBTW logos.

My NixOS config in one place :P. Everything is declarative, and most of it
is defined through home-manager. Apps get jailed with
[jail.nix](https://git.sr.ht/~alexdavid/jail.nix) via bubblewrap wherever
possible, through the shared wrapper in [lib/jail.nix](lib/jail.nix). The
kernel is fine-tuned for this machine in
[hosts/asus/system.nix](hosts/asus/system.nix), and GitHub Actions builds
it into a signed cache the laptop substitutes from.

My stack:

- [niri](apps/niri/home.nix): the Wayland desktop
- [Zen Browser](apps/zen-browser.nix): daily browser
- [foot](apps/foot.nix): terminal
- [Neovim](apps/nvim.nix): editor
- [Quickshell](apps/quickshell.nix): shell widgets
- [voxtype](apps/voxtype.nix): voice typing
- [Pi and Orca bots](apps/pi.nix): the agent setup, with
  [custom-tooling](apps/custom-tooling.nix) for search and fetch
- [tmux](apps/tmux.nix) and [zsh](apps/zsh.nix): shell

It fixed the annoying parts of running a rolling laptop for years. Kernel
updates stopped meaning a long compile on the machine I was trying to use,
the daily timer and my manual switch run the exact same helper, and the
channel mix is pinned on purpose instead of drifting into whatever was
current that week.

## The cool part

**Kernel bumps build themselves.** The tuned kernel compiles in GitHub
Actions behind a [merge gate](docs/adr/0005-kernel-built-in-ci-behind-a-merge-gate.md)
and lands in the [signed cache](docs/adr/0006-publish-the-kernel-and-nvidia-module-to-the-signed-cache.md)
the laptop substitutes from. The one exception still compiling locally is a
kernel no cache holds yet.

**Pins with a public face and a private lock.** Channels mix by purpose,
not by accident. [Tack](docs/adr/0002-tack-pins-public-intent-private-lock.md)
keeps the intent in public [pins.toml](.tack/pins.toml) and the resolved
lock out of git, so a clone runs `tack update` once.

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

The asus hardware files (disk layout, BIOS offsets, undervolt values, the
screenpad quirk, and the kernel tuning) describe this one laptop. A second
machine gets its own `hosts/<name>` and a real hardware config.
