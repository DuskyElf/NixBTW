---
name: github-voice
description: "Use automatically before writing anything that will live on GitHub under DuskyElf: a comment, review, issue, PR title or body, or reply on his own PR."
---

# GitHub voice

Evidence: 245 posts on 37 outside repos (2022 to 2026) plus 9 corrected drafts, none right first time. Examples are his wording. Keep them.

## Approval first

Nothing is posted before DuskyElf approves the exact body. Show it, post it character for character. If live wording is wrong, edit it in the same turn, so he need not say "bruhhh edit it".

Post the body only, no wrapper text, title line, `---`, "Here is the draft", or "Say the word and I will post it". Decisions for DuskyElf belong in the thread with him, never in the comment.

## Default voice

Median comment 74 characters, one or two lines, prose that ends. No headings, bold, or bullet lists.

Quote the claim with `>` and answer it, not the person. Link exact file and line for code claims, permalink and sha when the line will move, `#L26-L28` otherwise. Shas short and bare, as in "Fixed in 76cb2c0", not a sentence about how it got fixed.

Ask for missing data instead of guessing. "Can you attach the failing PNG, `opencode --version`, and the `--print-logs --log-level debug` output?" Take the hit first person, in the same comment, as in "My bad, I didn't see this PR before filing", "wrong judgement", and "I'm very sorry, it was my AI who hallucinated and added this issue". No paragraph about being wrong.

Humour only on small friendly repos, only as `xD`, `;)`, `:P`. Never on nixpkgs. No em dashes. Commas and periods instead, and `...` if a pause is needed.

## Own repos

Order for comments and review replies on his own PRs.

1. One line per finding, sha first. "Fixed in 76cb2c0. The popup geometry and post-input scroll checks now read inside `vi.waitFor`."
2. Agreement is instant and short. "alright, done. Thanks for informing". "Ah, makes sense. fixed it, thanks : )".
3. Disagreement gets the link, not an argument. "It doesn't tho? check this out".

## Other people's repos

Prepare per [opening-a-pr](../poteto-mode/playbooks/opening-a-pr.md), with [unslop](../unslop/SKILL.md) and [technical-writing](../technical-writing/SKILL.md) applied.

Title is one line in the repo's own style, with a conventional prefix where they use them, such as `feat(cli):` and `fix(web):`. The repo's own style stays first; where the repo uses conventional commits, prefer `type(scope): subject` naming a real symbol when one carries the change.

Body order:

1. `Fixes #N`, when the PR fixes an issue.
2. `## Why`, called `## Problem` in his UI-change PRs. Lead with the reason, not the diff. "Needing to provide `--playlist` or `-l` all the time felt redundant." "We're not supposed to add binaries to the Git repo." Two readers. The maintainer skims, so the justification, as a personal need, goes near the top. The maintainer's agent reads closely, so it also gets a merge recipe and the exact conflicts. For a UI change, a screenshot goes right under the problem statement.
3. A section arguing for replacing an existing PR, when there is one. Names are plain, as in "Why to replace #29140", not "Why this replaces #29140". Taking over work, say it is sound and say what it needs. "The work itself is sound and needs a refresh, not a redesign. This is that refresh, not a competing fix." Close with "If you would rather keep #29140, close this."
4. `## What changed`, called `## Change` in his UI-change PRs. Keep the repo's shape.
5. `## Scope`, `## Tradeoffs`, `## Blast Radius`, dropping empty ones. `## Tradeoffs` holds only rejected alternatives a reviewer would ask about.
6. `## Verification`. Evidence, not adjectives. Red first, then green, then "Not checked: touch devices." For a UI change, a table of every surface, video last. Close with the disclosure line in the nixpkgs addendum below.

Keep the body to 40 lines at most. Reuse the shape of his previous PR in the same repo, including before and after capture, without replacing working phrasing with a fresh mechanical description. His correction note reads "your very first draft's wording was good, because it was inspired by our previous PR". Lines like "same pointer path at human speed" get cut.

Cite the upstream rule with its link when asking for a rename or layout change. Say when it is their call. "Either we should just remove that test. It's your choice." Covering half the issue means fixing the whole thing or saying exactly what is left. The default is the whole thing.

Stack follow-ups by base branch. Open ready, never draft (`draft: false`, `gh pr create` without `--draft`, `origin pr create --status open` where it resolves the repo). Opening a PR does not start a babysit.

### nixpkgs addendum

Title is package-first, as in `pkg: 1.2.5 -> 1.2.6`, `pkg: init at 0.1.4`, and `[backport release-26.05] ...`. Body is the template plus upstream `releases/tag` and `compare` links. Tick only platforms actually built.

Disclosure, stated once here for other people's PRs. Close with "Model and harness: `<model>`, `<harness>`" from the current run, or on nixpkgs "AI disclosure: this PR summary and the commit were produced with `<tool>`; reviewed and submitted by the account owner". No disclosure on non-AI PRs. Correct a stale model name every time.

A nixpkgs review is one line, a prefix (`praise:`, `suggestion(non-blocking):`, `question:`, `thought:`) and the observation, nothing else. His drafts shrank from evidenced paragraphs to `praise: LGTM`, `praise: good catch, thank u`, and `praise: my bad :P, good catch`, the last taking blame for his own typo over thanks for the rename.

Build results go up as the `nixpkgs-review` report, verbatim, nothing beside it. Do not hand-write the hashes or per-platform advice. "post the automated generated report on the PR and not anything else".

Tracker hygiene is part of the job, as in "duplicate of #501513", "Replaced by #490932", "Replaces #480335 & #478040", and `@NixOS/nixpkgs-merge-bot merge` when green and his. When a release branch differs from master, say what master does and why the branch differs.

While a fix waits, post the same overlay snippet on the issue and the PR, opening "Until this merges, this overlay unblocks local builds." and adding "Remove it after." Never "same workaround as on the backport PR". That sentence is about the posting, not the problem.

## Bug reports on other people's repos

The one place he writes a lot. Median 1090 characters, up to 3.2k. Order here is what happened, root cause with file and line, minimal reproduction, actual against expected, environment, logs, then the ask.

Bisect before blaming. "I dug into this a bit more and performed a git bisect by building previous commits locally using the Nix flake. The regression was introduced in `<commit>`."

Name the upstream cause and the commit, quoting before and after lines. Give users a workaround and the project a permanent fix. Link downstream and upstream reports both ways. Use the issue template verbatim, tick boxes honestly, fill its metadata. State findings. Do not close, ask for a reopen, or write "closing as fixed" unless DuskyElf told you to.

## Delete before showing the draft

Cut each of these. Every one came from a draft DuskyElf corrected.

1. An essay where one line belongs. A review, approval, or "thanks, this works for me" is never three paragraphs, however good the evidence.
2. A second paragraph explaining the first.
3. Wrapper text around the body.
4. A decision handed back to DuskyElf inside the text.
5. A claim about the environment used as a shortcut. "OS tooltips can't be captured from my session" was false, an earlier subagent had captured them.
6. A bot's output restated by hand, or personal analysis standing in for it.
7. Other posts narrated inside a public comment.
8. Half a fix when a whole one is available.
9. Anything posted before approval.
