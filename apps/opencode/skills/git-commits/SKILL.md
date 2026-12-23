---
name: git-commits
description: Use automatically when writing or drafting a commit message or changing history.
---

# Git commits

A commit is a message to whoever reads the log in six months, usually
DuskyElf. It says what changed and why it mattered, not which functions
moved.

## What goes in one commit

One concern per commit. Three commits that each explain themselves beat one
commit listing three things under a title that names none of them.

Stage by hand when the change spans concerns. `git add -A` is how unrelated
files end up travelling together.

## The title

Lowercase after the prefix, imperative, no full stop. `docs:`, `fix:`,
`feat:`, `refactor:`, `chore:`, with a scope when the repo uses one.

The title says why it matters, not what the diff touches:

```
bad    perf(server): negotiate permessage-deflate on the websocket
good   perf(server): cut websocket frame size by 70%+ with gzipping
```

Read the repo's recent log first and follow its habit. Conventional prefixes
are the default, not a rule that overrides the repo.

## The body

Open with the problem, in the words of whoever hit it. Then the solution, in
a line or two. A body that opens with an inventory of renamed functions and
deleted helpers has the order backwards:

```
bad    Remove implicit workspace carry-over from every "new thread" entry
       point (cmd+n, sidebar v1/v2, command palette). Deleted
       buildContextualThreadOptions, startNewThreadInProjectFromContext.
good   My "new worktree" defaults were ignored when starting threads on an
       existing worktree. Unintuitive. Now preferences always apply.
```

Blank line after the title. Wrap the body. Keep it shorter than the diff it
explains. `git show --stat` already has the file list.

## Before pushing

Review the diff against the base branch, `origin/main` or `upstream/master`,
and check it does what the title claims. A commit that fixes three things
the title does not mention is two commits.

Sign with `git commit -S` when a key is configured. Without one, say the
commit is unsigned instead of leaving it silent.

## History rewrites

Rewriting history keeps the dates as long as `GIT_AUTHOR_DATE` and
`GIT_COMMITTER_DATE` are left alone. Prove it by diffing the date list
before and after, not by trusting the filter.

Force push with `--force-with-lease`, and say it was forced.

## Cut before committing

- A title that names the mechanism and hides the point.
- A body that leads with the file list.
- A commit named after the agent, the tool, or the session that made it.
- State, transcripts, or build output in the repo, ever.
