#!/usr/bin/env python3
"""Update the VarT banner source strings and build the bump commit message.

  banner-bump.py apply --html <index.html> --versions <json>
  banner-bump.py message title|body <changes>

`apply` reads the JSON object the pinned flake answers for the banner host,
validates the version strings in index.html (the fact lines and the stage
aria-label copies), and writes one atomic replacement when any value moved. It
prints one "name<TAB>old<TAB>new" line per moved value. Nothing is written when
nothing moved, and an unexpected index.html shape or bad flake answer fails
without touching the file: no partial edits.

`message` turns that changes file into the commit subject and body for the
record; the daily workflow commits the edit with the lock.
"""
import argparse
import json
import os
import re
import sys
import tempfile
from pathlib import Path

FIELDS = ("release", "codeName", "kernel", "zsh", "tmux")
KEYS = ("os", "kernel", "zsh", "tmux")


def fail(message):
    print(f"banner-bump: {message}", file=sys.stderr)
    raise SystemExit(1)


def parse_versions(raw):
    try:
        data = json.loads(raw)
    except json.JSONDecodeError as exc:
        fail(f"flake answer is not JSON: {exc}")
    if not isinstance(data, dict):
        fail("flake answer is not a JSON object")
    values = {}
    for field in FIELDS:
        value = data.get(field)
        if not isinstance(value, str) or not value.strip():
            fail(f"flake answer has no {field}")
        if value != value.strip():
            fail(f"flake answer {field} has outer whitespace: {value!r}")
        if any(ch in '<>&"\'' or ord(ch) < 32 for ch in value):
            fail(f"flake answer {field} carries HTML markup or control characters: {value!r}")
        values[field] = value
    return values


def read_banner(html):
    stage_tags = re.findall(r'<div\b[^>]*\bclass="stage"[^>]*>', html, re.DOTALL)
    if len(stage_tags) != 1:
        fail(f"expected exactly one .stage div in index.html, found {len(stage_tags)}")
    labels = re.findall(r'aria-label="([^"]*)"', stage_tags[0])
    if len(labels) != 1:
        fail(f"expected exactly one aria-label on .stage, found {len(labels)}")
    aria = labels[0]
    aria_match = re.search(r"three facts: NixOS (\S+), kernel (\S+), zsh (\S+)\.", aria)
    if not aria_match:
        fail("stage aria-label does not carry 'three facts: NixOS <release>, kernel <kernel>, zsh <zsh>.'")
    aria_release, aria_kernel, aria_zsh = aria_match.groups()

    def one(pattern, what):
        found = re.findall(pattern, html)
        if len(found) != 1:
            fail(f"expected exactly one {what} in index.html, found {len(found)}")
        return found[0]

    os_fact = one(
        r'<span class="k">OS</span><span class="v">NixOS ([^()<>]+) \(([^()<>]+)\) x86_64</span>',
        "NixOS fact line",
    )
    kernel_fact = one(
        r'<span class="k">Kernel</span><span class="v">Linux ([^<>\s]+)</span>',
        "kernel fact line",
    )
    zsh_fact = one(
        r'<span class="k">Shell</span><span class="v">zsh ([^<>\s]+)</span>',
        "zsh fact line",
    )
    tmux_line = one(r"<span>tmux ([^<>\s]+)</span>", "tmux status line")
    old_release, old_codename = (part.strip() for part in os_fact)
    old_kernel = kernel_fact
    old_zsh = zsh_fact
    old_tmux = tmux_line

    for name, aria_value, fact_value in (
        ("release", aria_release, old_release),
        ("kernel", aria_kernel, old_kernel),
        ("zsh", aria_zsh, old_zsh),
    ):
        if aria_value != fact_value:
            fail(
                f"aria-label says {name} {aria_value!r} but the fact line says "
                f"{fact_value!r}; fix index.html before bumping"
            )

    # Every copy the helper knows how to update must be visible in its global
    # count too. A new stray copy fails here instead of being left stale.
    for literal, expected in (
        (f"NixOS {old_release}", 2),
        (f"Linux {old_kernel}", 1),
        (f"kernel {old_kernel}", 1),
        (f"zsh {old_zsh}", 2),
        (f"tmux {old_tmux}", 1),
    ):
        count = html.count(literal)
        if count != expected:
            fail(
                f"expected {expected} occurrence(s) of {literal!r} in index.html, "
                f"found {count}; refusing a partial edit"
            )

    return {
        "release": old_release,
        "codeName": old_codename,
        "kernel": old_kernel,
        "zsh": old_zsh,
        "tmux": old_tmux,
    }


def apply_changes(html, old, new):
    moves = []
    if new["release"] != old["release"] or new["codeName"] != old["codeName"]:
        pairs = [(f"NixOS {old['release']} ({old['codeName']}) x86_64",
                  f"NixOS {new['release']} ({new['codeName']}) x86_64", 1)]
        if new["release"] != old["release"]:
            pairs.append((f"NixOS {old['release']}, kernel",
                          f"NixOS {new['release']}, kernel", 1))
        moves.append((
            "os",
            f"{old['release']} ({old['codeName']})",
            f"{new['release']} ({new['codeName']})",
            pairs,
        ))
    if new["kernel"] != old["kernel"]:
        moves.append((
            "kernel",
            old["kernel"],
            new["kernel"],
            [
                (f"kernel {old['kernel']}, zsh", f"kernel {new['kernel']}, zsh", 1),
                (f"Linux {old['kernel']}", f"Linux {new['kernel']}", 1),
            ],
        ))
    if new["zsh"] != old["zsh"]:
        moves.append((
            "zsh",
            old["zsh"],
            new["zsh"],
            [
                (f"zsh {old['zsh']}. Real logos", f"zsh {new['zsh']}. Real logos", 1),
                (f'<span class="v">zsh {old["zsh"]}</span>',
                 f'<span class="v">zsh {new["zsh"]}</span>', 1),
            ],
        ))
    if new["tmux"] != old["tmux"]:
        moves.append((
            "tmux",
            old["tmux"],
            new["tmux"],
            [(f"<span>tmux {old['tmux']}</span>",
              f"<span>tmux {new['tmux']}</span>", 1)],
        ))

    if not moves:
        return html, []

    # Check every copy before changing anything, so a surprise shape fails with
    # the original file intact.
    for _key, _old_value, _new_value, pairs in moves:
        for old_text, new_text, expected in pairs:
            count = html.count(old_text)
            if count != expected:
                fail(
                    f"expected {expected} occurrence(s) of {old_text!r} in index.html, "
                    f"found {count}; refusing a partial edit"
                )
            if old_text == new_text:
                fail(f"replacement for {old_text!r} does not change the text")

    updated = html
    for _key, _old_value, _new_value, pairs in moves:
        for old_text, new_text, expected in pairs:
            updated = updated.replace(old_text, new_text, expected)

    changes = [(key, old_value, new_value) for key, old_value, new_value, _pairs in moves]
    return updated, changes


def cmd_apply(args):
    versions = parse_versions(args.versions)
    path = Path(args.html)
    try:
        html = path.read_text(encoding="utf-8")
    except OSError as exc:
        fail(f"cannot read {path}: {exc}")
    old = read_banner(html)
    updated, changes = apply_changes(html, old, versions)
    if not changes:
        return
    try:
        mode = path.stat().st_mode & 0o777
        fd, tmp_name = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp")
        try:
            with os.fdopen(fd, "w", encoding="utf-8", newline="") as handle:
                handle.write(updated)
            os.chmod(tmp_name, mode)
            os.replace(tmp_name, path)
        except BaseException:
            try:
                os.unlink(tmp_name)
            except OSError:
                pass
            raise
    except OSError as exc:
        fail(f"cannot write {path}: {exc}")
    for key, old_value, new_value in changes:
        print(f"{key}\t{old_value}\t{new_value}")


def read_changes(path):
    try:
        raw = Path(path).read_text(encoding="utf-8")
    except OSError as exc:
        fail(f"cannot read {path}: {exc}")
    lines = [line for line in raw.splitlines() if line.strip()]
    if not lines:
        fail(f"no banner changes in {path}")
    items = []
    seen = set()
    for line in lines:
        parts = line.split("\t")
        if len(parts) != 3 or not all(parts):
            fail(f"bad changes line: {line!r}")
        key, old_value, new_value = parts
        if key not in KEYS:
            fail(f"unknown banner key {key!r} in {path}")
        if key in seen:
            fail(f"duplicate banner key {key!r} in {path}")
        seen.add(key)
        items.append((key, old_value, new_value))
    return items


def display(key, old_value, new_value):
    label = "NixOS" if key == "os" else key
    return label, old_value, new_value


def cmd_message(args):
    items = read_changes(args.changes)
    if args.kind == "title":
        parts = [
            f"NixOS {old_value} -> {new_value}" if key == "os" else f"{key} {old_value} -> {new_value}"
            for key, old_value, new_value in items
        ]
        print("chore(banner): bump " + ", ".join(parts))
        return
    noun = "version" if len(items) == 1 else "versions"
    out = [f"The pinned flake moved the {noun} the banner shows:", ""]
    for key, old_value, new_value in items:
        label, old_text, new_text = display(key, old_value, new_value)
        out.append(f"- {label}: {old_text} -> {new_text}")
    out += [
        "",
        "This updates every copy of the moved strings in",
        "assets/banner-source/index.html (the fact lines and the aria-label copies near",
        "the top of the stage div). assets/nixbtw-banner.png still shows the old text",
        "until it is regenerated from the source, from inside assets/banner-source:",
        "",
        "    ./shoot.sh index.html stills/varT-1280x640.png 1280 640",
        "",
        "The daily run commits this edit together with the pin lock it built and",
        "published, after the closures build and the cache verifies.",
    ]
    print("\n".join(out))


def main():
    parser = argparse.ArgumentParser(prog="banner-bump.py")
    sub = parser.add_subparsers(dest="mode", required=True)
    apply_parser = sub.add_parser("apply")
    apply_parser.add_argument("--html", required=True)
    apply_parser.add_argument("--versions", required=True)
    apply_parser.set_defaults(func=cmd_apply)
    message_parser = sub.add_parser("message")
    message_parser.add_argument("kind", choices=("title", "body"))
    message_parser.add_argument("changes")
    message_parser.set_defaults(func=cmd_message)
    args = parser.parse_args()
    args.func(args)


if __name__ == "__main__":
    main()
