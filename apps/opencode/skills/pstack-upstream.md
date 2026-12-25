# pstack upstream record

Source repo: https://github.com/cursor/plugins , path pstack/skills, plugin version 0.15.51 (pstack/plugin.json).
Copied on 2026-12-20.

A future update is a deliberate re-copy from a named upstream version. After any re-copy, reapply only the local flag edit recorded under Adaptations below. Do not edit vendored skills in place without recording the change here.

## Selected skills

Copied whole, including references, playbooks, scripts, and assets inside each folder, except test suites and generated outputs (statechart `scripts/test/` corpora and `*.out`/`*.exit` files, poteto-mode watch-pr `*.test.ts`), which nothing here executes and which were dropped in the #25 cleanup. Re-copies should drop the same material:

architect, arena, automate-me, benchmark-checklist, blast-radius, bro, correct, create-formal-verification-skill, create-verification-skill, figure-it-out, how, in-your-own-words, interrogate, maintain-formal-verification-skill, ketchup, ketchup-video, make-bot-ui, maintain-verification-skill, no-comments, no-prose, poteto-help, poteto-mode, principle-attack-the-premise, principle-boundary-discipline, principle-build-the-lever, principle-encode-lessons-in-structure, principle-exhaust-the-design-space, principle-experience-first, principle-explain-the-number, principle-fix-root-causes, principle-foundational-thinking, principle-guard-the-context-window, principle-laziness-protocol, principle-make-operations-idempotent, principle-migrate-callers-then-delete-legacy-apis, principle-minimize-reader-load, principle-model-the-domain, principle-never-block-on-the-human, principle-outcome-oriented-execution, principle-prove-it-works, principle-redesign-from-first-principles, principle-separate-before-serializing-shared-state, principle-sequence-verifiable-units, principle-subtract-before-you-add, principle-test-behavior-not-implementation, principle-type-system-discipline, recall, reflect, reframe, setup-pstack, sharpen, show-me-your-work, statechart, swarm, tdd, teach, why, unslop, technical-writing

Total: 59 skills.

make-bot-ui and setup-pstack joined in the pack completion copy. Tdd and teach joined last on 2026-12-20 at owner direction, copied whole from the same pin after their local versions were deleted that day. All 60 upstream pstack skill names are present now. The local typescript-best-practices fills the last name.

## Not copied

From pstack: the pstack version of typescript-best-practices only. Its local version predated this copy and stays as it was. The pstack tdd and teach folders joined last, unchanged, after the local versions were deleted.

pstack agents were not added as registered agent types. poteto-mode/worker.md shipped inside the poteto-mode folder upstream and was copied with it, verbatim.

## Adaptations on top of the copy

None, apart from one flag edit. All 59 skills are verbatim from the pin above, including poteto-help, poteto-mode, make-bot-ui, and setup-pstack.

The sole local edit is in setup-pstack/SKILL.md: a
`disable-model-invocation: true` frontmatter line was added after the
description. The other 58 skills already carry that flag upstream.

Earlier Orca and Pi adaptations of these skills were removed when the
folders were restored verbatim from this pin. Those adapted copies
lived only in Pi's tree, which is no longer part of this repo, not here.
