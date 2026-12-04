# NixBTW

NixOS and home-manager config for my two machines: `asus`, a UX581GV laptop, and
`homelab`, a headless box on the LAN. Both are tuned to their hardware, kernels
included, and GitHub Actions builds those kernels into a cache both machines
substitute from. A kernel that is not in that cache is the exception: the laptop
compiles it, and the homelab skips its switch.

The laptop mixes nixpkgs channels on purpose (nixpkgs-unstable-frozen for the
zen-browser build base, nixpkgs-unstable-small-daily for pi, opencode, t3 and
the other daily tools, nixpkgs-kernel-update for its tuned kernel); the rest
is stable 26.11. The niri and voxtype flakes stay for their Home Manager
modules. The homelab is on stable apart from pi, multi-scrobbler (both from
nixpkgs-unstable-small-daily) and its kernel. Pins live
in `.tack/pins.toml`, which is public; `.tack/pins.lock.json` is not, and a
clone runs `tack update` once.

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
