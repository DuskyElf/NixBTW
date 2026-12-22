# varT-varQ-fixedlogo · icon and flake sources

VarT is VarQ with two changes (correct pixel flake, tmux tab `2:rustc`).
All ten icons were copied unmodified on 2026-12-22 from the verified set in
`taste/nixbtw-variants/varE-real-icons/icons/` via VarQ's own copies in
`taste/nixbtw-variants/varQ-terminal-muse/icons/` (sources only, per task boundary;
VarQ folder read-only). SHA-256 first 16 chars of the copies in this folder match
the varE SOURCES.md table exactly (foot `afd748355f6feffb`, niri
`0d01c17fc256ab1e`, Zen `f9586255a530a435`, Neovim `e6e68a31327f67c2`,
Quickshell `2516892a4d02385f`, voxtype `942fea5df991411b`, tmux
`bdc956f2193c3cf4`, zsh `2a63ac92baea0e4a`, Pi `abd66e7868b2d24f`, Orca
`d61af203949af19b`), re-verified with `sha256sum` against VarQ's copies on
2026-12-22. Full source URLs, versions and licences are in
`../varE-real-icons/SOURCES.md`; no icon was recoloured, traced or redrawn here.

| Stack item | File here | Origin (via varE SOURCES.md) |
|---|---|---|
| foot | `icons/foot.svg` | foot 1.28.0 nixpkgs icon, upstream codeberg.org/dnkl/foot, MIT |
| niri | `icons/niri.svg` | github.com/niri-wm/niri `resources/niri.svg`, GPL-3.0 repo |
| Neovim | `icons/neovim.png` | Neovim 0.12.7 nixpkgs icon, Apache-2.0 (portions Vim licence) |
| Quickshell | `icons/quickshell.svg` | Quickshell 0.3.2 nixpkgs icon, LGPL-3.0 repo metadata |
| zsh | `icons/zsh.svg` | github.com/Zsh-art/logo official colour logomark, CC-BY-SA-4.0; attribution: Reblaze, art direction Justin Dorfman, designed by Guist. This attribution should travel with the banner if published. |
| Zen Browser | `icons/zen-browser.png` | github.com/zen-browser/desktop branding logo512.png, MPL-2.0 repo; Zen trademark |
| tmux | `icons/tmux.svg` | github.com/tmux/tmux `logo/tmux-logomark.svg`, ISC repo |
| voxtype | `icons/voxtype.svg` | github.com/peteonrails/voxtype `assets/icon.svg`, MIT repo |
| Pi | `icons/pi.svg` | pi.dev/logo-auto.svg, official Pi logo, MIT repo earendil-works/pi |
| Orca | `icons/orca.png` | Orca 1.4.315 installed package desktop icon, app asset used for identification |

The marks identify each tool. They are not NixBTW logos.

## Pixel Nix snowflake (the one VarT graphic change)

Source geometry, copied unmodified into `flake-source/` from
`taste/nixbtw-variants/varL-fastfetch-screen/flake-source/`:

| File | Upstream | SHA-256 | Licence |
|---|---|---|---|
| `flake-source/nix-snowflake-white.svg` | https://raw.githubusercontent.com/NixOS/nixos-artwork/master/logo/nix-snowflake-white.svg | `27fb7de01cf47d408bf769b5258f60ce7bb40cb7f2eae2103ba00918adc21006` | CC-BY 4.0 |
| `flake-source/nix-snowflake-colours.svg` | https://raw.githubusercontent.com/NixOS/nixos-artwork/master/logo/nix-snowflake-colours.svg | `e37b5a1c11e81496e9d46af04908951ada6babaa416d670aaae4934cce912eb2` | CC-BY 4.0 |

Hashes byte-identical to VarL's copies (re-verified 2026-12-22). **Attribution:
NixOS logo under CC-BY 4.0; originally designed by Simon Frankau, revised by
Tim Cuthbertson.** The inline SVG in `index.html` is generated from these
polygons by `gen_flake.py` (copied from VarL; cell centres inside official arm
polygons only, no invented geometry), 47 cols x 5 px cells = 235x205, official
light arms mapped to teal `#7daea3` and dark arms to sage `#89b482`. It is
presented only as a lived fastfetch motif, not an official NixBTW logo.
