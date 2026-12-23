# varT-varQ-fixedlogo · icon and flake sources

VarT is VarQ with two changes (correct pixel flake, tmux tab `2:rustc`), then
one owner-approved tile change on 2026-12-23: Pi -> OpenBot, Orca -> T3 Code
and voxtype -> OpenCode (NOTES.md records it). The seven icons that did not
change were copied unmodified on 2026-12-22 from the verified set in
`taste/nixbtw-variants/varE-real-icons/icons/` via VarQ's own copies in
`taste/nixbtw-variants/varQ-terminal-muse/icons/` (sources only, per task
boundary; VarQ folder read-only). Their SHA-256 first 16 chars still match the
varE SOURCES.md table exactly (foot `afd748355f6feffb`, niri
`0d01c17fc256ab1e`, Zen `f9586255a530a435`, Neovim `e6e68a31327f67c2`,
Quickshell `2516892a4d02385f`, tmux `bdc956f2193c3cf4`, zsh
`2a63ac92baea0e4a`), re-verified with `sha256sum` on 2026-12-23. No icon was
recoloured, traced or redrawn here.

| Stack item | File here | Origin |
|---|---|---|
| foot | `icons/foot.svg` | foot 1.28.0 nixpkgs icon, upstream codeberg.org/dnkl/foot, MIT |
| niri | `icons/niri.svg` | github.com/niri-wm/niri `resources/niri.svg`, GPL-3.0 repo |
| Neovim | `icons/neovim.png` | Neovim 0.12.7 nixpkgs icon, Apache-2.0 (portions Vim licence) |
| Quickshell | `icons/quickshell.svg` | Quickshell 0.3.2 nixpkgs icon, LGPL-3.0 repo metadata |
| zsh | `icons/zsh.svg` | github.com/Zsh-art/logo official colour logomark, CC-BY-SA-4.0; attribution: Reblaze, art direction Justin Dorfman, designed by Guist. This attribution should travel with the banner if published. |
| Zen Browser | `icons/zen-browser.png` | github.com/zen-browser/desktop branding logo512.png, MPL-2.0 repo; Zen trademark |
| tmux | `icons/tmux.svg` | github.com/tmux/tmux `logo/tmux-logomark.svg`, ISC repo |
| OpenCode | `icons/opencode.svg` | opencode.ai official brand asset `opencode-logo-transparent-dark.svg`, downloaded 2026-12-23 from https://opencode.ai/brand/files/opencode-logo-transparent-dark.svg. OpenCode and the OpenCode logo are trademarks of Anomaly, used for identification only |
| OpenBot | `icons/openbot.png` | OpenBot 0.94.0 app icon from github.com/openbot-hub/openbot, the same 1600x1600 PNG installed at `~/.local/share/icons/hicolor/256x256/apps/openbot.png`; used for identification, upstream licence "Other" |
| T3 Code | `icons/t3code.svg` | T3 Code 0.1.17 app icon `share/icons/hicolor/scalable/apps/t3code.svg` from github.com/pingdotgg/t3code (MIT), built by `pkgs/t3code` in this repo |

The marks identify each tool. They are not NixBTW logos.

SHA-256 of the three files added on 2026-12-23:

| File | SHA-256 |
|---|---|
| `icons/opencode.svg` | `502ff18efbef0432d8a702481669767c0738d744d18c45d6c3bd3b776d2d6a8e` |
| `icons/openbot.png` | `d9103b4c8bfb4a010989ee421a18a534e8237cdded3d4b977890ab9ee82e488a` |
| `icons/t3code.svg` | `fbceddbceeb75136fb8e2c702cf0fe459d153b629abbda6262a63d7c4c65e673` |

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
