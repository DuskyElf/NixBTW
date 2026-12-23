---
name: code-review
description: Use this skill automatically when you feel your code ready for human review. This means the code works and achieves a standard goal, verified by your own tests and/or, if you deem it necessary, human testing.
disable-model-invocation: true
---

# Code review

The author trusts their own assumptions. A reviewer with a fresh
context does not share them, so the reviewer sees what the author
missed. A reviewer from a different model class sees different things.

## What the reviewer gets

Pin the fixed point the user named, such as a commit, branch, tag, or
`main`, or ask if they named nothing. Confirm it resolves with `git
rev-parse <fixed-point>` and that the diff is not empty. Give the reviewer
`git diff --merge-base <fixed-point>`, untracked files from `git ls-files
--others --exclude-standard`, and `git log <fixed-point>..HEAD --oneline`.

Give the reviewer the originating spec, from issue references in commit
messages or a query the user passed, and the repo's standards sources,
found by searching for files that document coding standards. Include
`CODING_STANDARDS.md` and `CONTRIBUTING.md` when they exist. For every
round after the first, include what earlier rounds checked, found, fixed,
or dismissed, so the reviewer builds on that work.

## What the reviewer answers

The reviewer answers three questions in separate sections. Do not merge
them into one verdict or rerank across them.

1. Spec. Does the change meet the spec? Name missing or partial
   requirements, behaviour nobody asked for, and requirements that look
   implemented but look wrong. Quote the spec line for each finding.
2. Standards. Does the change meet the repo standards? Cite the file and
   rule for each hard violation. On top of the documented standards,
   the reviewer may also flag Fowler smells in _Refactoring_ chapter 3
   as judgement calls, naming the smell and quoting the hunk. A
   documented standard always wins over a smell. Skip anything tooling
   enforces. Big-picture check. What else had to change alongside, and did the
   change miss any of it?
3. Simplicity. This comes the last after the code is proven to already satisfy
   the spec. Is this change the best way to implement this spec? Can it
   be hugely simplified by a later refactor? Refactors within the change itself
   are blocking while broader ideas are non-blocking and should be stated to
   the user instead, proactively.

## What comes back

The reviewer returns findings on the exact head under review, or a clean
verdict on it. Fix every finding, or dismiss it with a reason, before the
next round. The loop ends on a clean verdict, never on a count of rounds.

Scale the review to the change. A tiny docs or config change gets a
light packet and one fresh read, and the loop still runs until clean.
Save repeated rounds for large, risky, or hard-to-reverse changes.
