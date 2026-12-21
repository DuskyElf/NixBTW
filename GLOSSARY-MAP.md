# Glossary Map

Pointers only. Each context's terms live in its own glossary and are not copied into the others.

## Contexts

- [Dotfiles](./GLOSSARY.md): the root context. Owns the tack pin vocabulary and its tracks (**Tack pin**, **Pin lock**, **Pin track**, **Daily pin**, **Frozen pin**, **Gated pin**), **Half** and **Entry point**, the **Jail** and its exceptions, **Power helper** naming, and the **Signed kernel cache**.
- [Pi agent](apps/pi/agent/GLOSSARY.md): the agent context, owned by the `agent` submodule at `apps/pi/agent`. Owns its own sessions, tools, skills, and jail vocabulary. No `GLOSSARY.md` is present at that path in this checkout (the submodule is not initialized in this worktree), so treat the agent glossary as not yet present here.
- [Neovim](apps/nvim/neovimBTW/GLOSSARY.md): the editor context, owned by the `neovimBTW` submodule at `apps/nvim/neovimBTW`. Owns the Neovim configuration's own vocabulary. No `GLOSSARY.md` is present at that path in this checkout (the submodule is not initialized in this worktree), so treat the editor glossary as not yet present here.
- [Wallpaper guardian](apps/wallpaper/wallpaper-guardian/GLOSSARY.md): the wallpaper context, owned by the `wallpaper-guardian` submodule at `apps/wallpaper/wallpaper-guardian`. Owns the wallpaper pool, rotation, and applier vocabulary. No `GLOSSARY.md` is present at that path in this checkout (the submodule is not initialized in this worktree), so treat the wallpaper glossary as not yet present here.

## Relationships

- **Dotfiles → each submodule**: the root reads each submodule through a `path:` tack pin and imports its module where one exists. A submodule bump lands here by moving the submodule commit, not by a rev edit or a lock move.
- **Dotfiles ↔ submodules**: a term defined in a submodule glossary is used as-is inside that context and is not imported into the root glossary, and the reverse holds for root terms.
