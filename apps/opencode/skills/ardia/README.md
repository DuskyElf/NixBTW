# Vendoring

- Source repo and path: `ardia-browser/plugins`, `plugins/cli/ts/assets/skill`
  (`SKILL.md` and `references/`).
- Pinned commit: `44744a75b2f731d538fa57928e5321248b15933e`
- Upstream version: Command Line plugin 0.11.0 (`plugins/cli/plugin.json`).
- Vendored: 2026-12-21.
- Local changes: added `disable-model-invocation: true` to the frontmatter
  of `SKILL.md`. Nothing else; the core is not rewritten.
- License: Apache License, Version 2.0. Required notice lines: retain the
  copyright notice and this permission notice in copies; "Licensed under
  the Apache License, Version 2.0 (the "License"); you may not use this
  file except in compliance with the License. You may obtain a copy of
  the License at http://www.apache.org/licenses/LICENSE-2.0". Upstream
  copyright owner: the Ardia project contributors (no single copyright
  line ships in the upstream LICENSE appendix).

## Updating

Never autonomous. Diff the old pin to the new pin inside the copied paths,
bring the owner that diff, copy only what the owner agrees to take,
reapply the local changes above, and bump the pin here.
