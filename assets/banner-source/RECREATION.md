# VarT banner recreation

Source of truth for assets/nixbtw-banner.png. Designer sent the whole
varT-varQ-fixedlogo folder on 2026-12-22 and it is copied here byte for byte
except fonts.conf, whose cachedir was repointed from the Designer workspace
path to the relative _tmp/fontcache as noted below. NOTES.md and SOURCES.md
travel with the code and carry the full provenance, licences and hashes.

Runtime files are index.html, gen_flake.py, shoot.sh, fonts.conf, fonts/,
flake-source/ and icons/. The stills are proof output only and are not kept
here. The shipped banner itself is assets/nixbtw-banner.png, 1280x640.

Verify a copy with sha256sum against the manifest in SOURCES.md and NOTES.md.
The font file fonts/jb-var.woff2 is pinned by its hash only. No upstream
JetBrains Mono version was recorded by Designer, so keep the file as is and
never re-download it under that name.

Regenerate, from inside this folder:

    ./shoot.sh index.html stills/varT-1280x640.png 1280 640
    ./shoot.sh index.html stills/varT-narrow-800x640.png 800 640
    ./shoot.sh index.html stills/varT-crop-800x640.png 800 640 'crop=1'

shoot.sh needs a Chromium on PATH or CHROME_PATH set, and python3 only for
gen_flake.py. It writes a throwaway profile under _tmp and a .proof.txt
sidecar next to each still. Clean _tmp afterwards.

fonts.conf portability: the dejavu fallback dir names an absolute nix store
path from the machine that made the stills. On another machine, repoint that
dir line to a local DejaVu fonts dir. The web font does the real rendering
and the fallback only backs missing glyphs. The cachedir line is relative
_tmp/fontcache here, so run shoot.sh from inside this folder.

When versions move, change only these strings in index.html, including the
aria-label copies near the top of the stage div:

- NixOS line: new release, codename and arch.
- Kernel line: new Linux version.
- Shell line: new zsh version. The zsh icon at icons/zsh.svg comes from the
  Zsh-art/logo main branch and carries no zsh release version, so it stays
  fixed unless upstream changes the mark itself.
- tmux status line: new tmux version. The tmux icon at icons/tmux.svg comes
  from tmux master and likewise carries no release version.

Icons change only when an upstream mark itself changes. Then replace the one
file, update its hash row in SOURCES.md, and keep its attribution. The Nix
flake regenerates only if the nixos-artwork polygons change:

    python3 gen_flake.py --cols 47 --cell 5 --out flake.svg --metrics metrics.json

Paste that output over the two paths in the .snowcol svg block in index.html.
Everything else in VarT stays fixed by owner approval: layout, palette,
wordmark, tagline and proof discipline. The tile set last changed on
2026-12-23 (OpenBot, T3 Code and OpenCode; NOTES.md and SOURCES.md carry it).
Inspect regenerated stills at full size before replacing assets/nixbtw-banner.png.

## Proof run from this repo (2026-12-23)

Ran from inside assets/banner-source, after the OpenBot/T3 Code/OpenCode tile
change:

    ./shoot.sh index.html stills/varT-1280x640.png 1280 640

Headless Chromium 159.0.8154.112, throwaway profile under _tmp (removed
with stills/ after the compare). PNG header reads 1280x640. SHA-256:

    d689fa4ecf7f5979941b6aeffde135b8864d39c4485591dc9dfccd93bc28c2cf  stills/varT-1280x640.png
    d689fa4ecf7f5979941b6aeffde135b8864d39c4485591dc9dfccd93bc28c2cf  assets/nixbtw-banner.png

Byte-identical on a second run too, so the PNG is reproducible from this
folder, not just one lucky shoot. The committed index.html, fonts, icons and
flake source recreate assets/nixbtw-banner.png exactly on this machine. The
fonts.conf DejaVu fallback dir exists here; on another machine repoint that
dir line (see fonts.conf portability above) or missing-glyph fallback may
differ.

The daily workflow compares these version strings against the pinned flake
and commits any edit together with the pin lock; see
.github/workflows/daily.yml. Regenerating the PNG stays a manual step.
