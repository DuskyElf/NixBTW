# Skills

This folder holds 77 skills. 59 came from pstack, 12 from Matt Pocock's
skills repo, 4 are local, 1 is a vendored Ardia module, and 1
(baseline-ui) is vendored from ibelick/skills with its pin in its own
folder README.
Vendored skills ship only runtime material: test suites, corpora, and
generated outputs upstream carries are dropped (recorded in
`pstack-upstream.md`).

Poteto-mode is the main mode here.
Everything poteto carries has model invocation off, so it loads only when
you invoke it or a worker spec points at the file.

## Poteto

Pstack lives in [cursor/plugins](https://github.com/cursor/plugins) at
pstack/skills. We vendored version 0.15.51 from commit
[aa9d1df](https://github.com/cursor/plugins/commit/aa9d1dfec8a1e0a24e6cd71fb4f85d8ce66e75cb)
in local commit bdb7f1c, then landed the remaining eleven names in
later reviewed copies at the same pin. [pstack-upstream.md](pstack-upstream.md)
lists the 59 names.

The 59 stay verbatim from that pin, with one local edit:
setup-pstack gained a `disable-model-invocation: true` frontmatter
flag. The other 58 already carry that flag upstream. There are no
Orca or Pi rewrites in this tree; the adapted copies live only in
Pi's tree.

## Matt Pocock

Matt's repo is [mattpocock/skills](https://github.com/mattpocock/skills).
We vendored from commit
[6634aff](https://github.com/mattpocock/skills/commit/6634aff3416b6cd9cc6ac825ab68349096ff35eb),
confirmed as main HEAD at the time in df15c43. Twenty-five skills came
over that pin across three local commits. Twelve stay.

What's left is codebase-design, domain-modeling, grill-me,
grill-with-docs, grilling, handoff, improve-codebase-architecture,
research, setup-matt-pocock-skills, to-questionnaire, to-spec, and
wait-what. They stay verbatim, with one edit. Grilling alone gained a
`disable-model-invocation: true` frontmatter flag. It is user-invoked
now, for fuzzy calls that need your brain.

The other thirteen are not present here.

## Local

Four skills were written here. Code-review stays off by default.
Git-commits, github-voice, and typescript-best-practices stay
model-invocable, along with codebase-design, domain-modeling, and
research from Matt Pocock's set. Six in total.

## Vendored Ardia

One module was vendored on 2026-12-21: ardia. It comes from
[ardia-browser/plugins](https://github.com/ardia-browser/plugins) at
pinned commit
[44744a7](https://github.com/ardia-browser/plugins/commit/44744a75b2f731d538fa57928e5321248b15933e)
(Apache License, Version 2.0). Its own README carries its pin,
vendored date, local changes, and license notice.

The five Orca modules that were here (orca-workers, orca-worker,
orca-worktrees, orca-automations, and orca-browser) were removed from
this tree. They remain in Pi's tree only.

## Updating

An update is never autonomous. Diff old pin to new pin inside the
copied paths, bring the owner that diff, and talk through what upstream
pushed. Copy only what the owner agrees to take, reapply the local
changes above (the disable-model-invocation flags on grilling and
setup-pstack, plus the flags recorded in the ardia and baseline-ui
READMEs), and update the pins here: the pstack and Matt Pocock pins
above, and the Ardia and baseline-ui pins in their own READMEs.
