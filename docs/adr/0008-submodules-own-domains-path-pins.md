# Submodules own their domains, reached by path pins and bumped by submodule commit

Three submodules own their contexts in their own repositories: the Pi agent at `apps/pi/agent` (removed since: the `agent` submodule, its `path:` pin, and the packages it fed are gone from this repo), `neovimBTW` at `apps/nvim/neovimBTW`, and `wallpaper-guardian` at `apps/wallpaper/wallpaper-guardian`. Each is a `path:` tack pin, so a switch reads the submodule working tree, and a bump lands by moving the submodule commit in this repo, never by a rev edit in `pins.toml` or a `tack update` of a rev pin. The wallpaper pool was extracted this way when its script and library modules living beside unrelated dotfiles made every wallpaper change drag the scripts along, and the agent was moved this way when a rev pin made each agent change wait on a push, a reviewed rev edit, and a lock move.

## Consequences

- Submodule bumps reach a switch by themselves after `git submodule update --init --recursive`. No lock moves.
- Root docs point into a submodule's own glossary and ADRs without copying them, per `docs/agents/domain.md` and `GLOSSARY-MAP.md`.
- Moving a submodule is one `git mv`, which rewrites `.gitmodules` and the gitdir links together.
