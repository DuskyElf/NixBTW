# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

## Before exploring, read these

- **`GLOSSARY-MAP.md`** at the repo root: it points at one `GLOSSARY.md` per bounded context. Read each one relevant to the topic. The contexts are the root dotfiles context and each git submodule (`apps/pi/agent`, `apps/nvim/neovimBTW`, `apps/wallpaper/wallpaper-guardian`), reached by path from the map, never copied into the superproject.
- **`docs/adr/`**: read ADRs that touch the area you're about to work in. For context-scoped decisions, also check that context's own `docs/adr/` inside its own repo (for example `apps/pi/agent/docs/adr/` in the agent repo).
- Root `AGENTS.md` and `README.md` remain the overview and the every-task rules; they are not the glossary. Subrepos own their domains: read a submodule's docs when working inside it and do not duplicate them at the root.

If any of these files don't exist, **proceed silently**. Don't flag their absence; don't suggest creating them upfront. The `/domain-modeling` skill (reached via `/grill-with-docs` and `/improve-codebase-architecture`) creates them lazily when terms or decisions actually get resolved.

## File structure

Multi-context repo (presence of `GLOSSARY-MAP.md` at the root):

```
/
├── GLOSSARY-MAP.md                      <- pointers only, incl. submodule contexts
├── GLOSSARY.md                          <- root dotfiles terms
├── docs/adr/                            <- system-wide (whole-machine) decisions
├── hosts/asus/
├── apps/
│   ├── pi/agent/                        <- submodule, own repo: own GLOSSARY.md + docs/adr/ there
│   ├── nvim/neovimBTW/                  <- submodule, own repo: own GLOSSARY.md + docs/adr/ there
│   └── wallpaper/wallpaper-guardian/    <- submodule, own repo: own GLOSSARY.md + docs/adr/ there
└── lib/, base/, nix/
```

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in the relevant context's `GLOSSARY.md`. Don't drift to synonyms the glossary explicitly avoids, and don't import a submodule's term into the root glossary (or the reverse).

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).

## Flag ADR conflicts

If your output contradicts an existing ADR, surface it explicitly rather than silently overriding:

> _Contradicts ADR-0007 (event-sourced orders), but worth reopening because…_
