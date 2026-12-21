# NixBTW

NixBTW is my NixOS and home-manager config for `asus`, a UX581GV laptop
that gets treated like a workstation with opinions. The hardware files and
the kernel are tuned to this exact machine, GitHub Actions builds that
kernel into a signed cache the laptop just substitutes from, and the
switch helpers evaluate `nix/entry.nix` straight out of this checkout.
Practical and easy to tweak, rather than a polished template.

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
