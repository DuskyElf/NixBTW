# Issue tracker: Orca Items

Issues, specs, and tickets for this repo live as Orca Items on this computer, tracked with the `orca-ide bot item` commands. Item numbers are per computer. This repo's origin remote is GitHub (DuskyElf/NixBTW), but GitHub Issues are not the tracker for this work; do not create `gh` issues for it.

## Conventions

- One item per deliverable. A spec is one item; each implementation ticket is its own item, never a combined tickets item.
- Every item carries a one-sentence done-means: the result the owner accepts, stated at the level of the deliverable. Close an item only when its done-means is met, with `orca-ide bot item done <n>`; drop one explicitly with `orca-ide bot item cancel <n> --reason <why>` when it will not be done.
- The item description holds the spec or ticket body (Problem Statement, Solution, stories, decisions, acceptance). Comments and worker results append to the item activity, not to chat.
- Before creating an item about a PR, issue, or thread, check `orca-ide bot item list --link <ref>` first; if an item already covers it, update that item instead of duplicating it, and link new refs with `orca-ide bot item add --link <ref>` or `orca-ide bot item set <n> ...` as applicable.

## When a skill says "publish to the issue tracker"

Create one item, with the body written to a temp file and passed by file so quotes and backticks stay literal:

```sh
orca-ide bot item add --title "<short plain name>" --description-file <path> --done-means "<one sentence>" --status planned
```

## When a skill says "fetch the relevant ticket"

Read it back by number, and list open items newest-change-first when you need to find one:

```sh
orca-ide bot item show <n>
orca-ide bot item list [--status <s>] [--link <ref>] [--limit <n>]
```

## Update, comment, close

```sh
orca-ide bot item set <n> --description-file <path> --done-means "<one sentence>" [--comment <text>]
orca-ide bot item comment <n> --text "<result or decision for the owner>"
orca-ide bot item done <n> [--note <text>]
orca-ide bot item cancel <n> --reason "<why it was dropped>"
```

## How to-spec and ticket publishing plug in

- `to-spec` publishes exactly one planned Orca item for the whole spec, with the rendered spec template as the description and a one-sentence done-means, then reads it back with `orca-ide bot item show <n>`.
- Any ticket-publishing skill must follow this convention here: each deliverable becomes its own item with its own done-means, linked back to the spec item, PR, or ref so `orca-ide bot item list --link <ref>` finds the family. No such skill is assumed to be installed; the convention applies if and when one is used.
- Wayfinding (map/child tickets, if used): the map is the parent spec item (description holds Notes / Decisions so far / Fog); child tickets are separate items linked to it; blocking is recorded in the child item description and comment activity; resolve = append the answer as an item comment, then `orca-ide bot item done <n>` and add a context pointer to the map item.
