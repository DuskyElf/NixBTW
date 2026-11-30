#!/usr/bin/env python3
"""Render the voxtype daemon config from the live vocabulary list.

Home Manager writes the declarative config with the seed prompt. The list the
Quickshell panel edits is a separate file, so the daemon needs a config whose
initial_prompt is rebuilt from it. This reads the template, replaces the one
line, writes the result atomically, and restarts the unit only when the bytes
changed.

The daemon reads its config once at startup and has no reload signal, so a
changed list means a restart. The seed prompt in the template is only a
fallback for starting the daemon by hand; Home Manager restarts it on a switch
through X-Restart-Triggers and the path unit restarts it on a list edit.
"""

import argparse
import json
import os
import re
import subprocess
import sys
import tempfile


def toml_string(value):
    """A TOML basic string. JSON's escapes are a subset TOML accepts."""
    return json.dumps(value, ensure_ascii=False).replace("\x7f", "\\u007F")


def read_terms(path):
    """Trimmed, whitespace-collapsed, case-insensitively deduplicated terms."""
    try:
        with open(path, encoding="utf-8") as handle:
            lines = handle.read().splitlines()
    except FileNotFoundError:
        return []
    terms = []
    seen = set()
    for line in lines:
        term = " ".join(line.split())
        if not term:
            continue
        key = term.casefold()
        if key in seen:
            continue
        seen.add(key)
        terms.append(term)
    return terms


def render(template, prompt):
    """Replace the single initial_prompt line, or fail loudly."""
    pattern = re.compile(r"(?m)^initial_prompt\s*=.*$")
    rendered, count = pattern.subn(
        lambda _: "initial_prompt = " + toml_string(prompt), template
    )
    if count != 1:
        raise SystemExit(
            "voxtype-config-sync: expected one initial_prompt line in the "
            f"template, found {count}"
        )
    return rendered


def write_if_changed(path, content):
    """Atomic replace, returning whether the file differs from content."""
    try:
        with open(path, encoding="utf-8") as handle:
            if handle.read() == content:
                return False
    except FileNotFoundError:
        pass

    directory = os.path.dirname(path)
    os.makedirs(directory, exist_ok=True)
    fd, temporary = tempfile.mkstemp(dir=directory, prefix=".config.toml.")
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(content)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temporary, 0o644)
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
        raise
    return True


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--template", required=True)
    parser.add_argument("--vocabulary", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--prefix", default="")
    parser.add_argument("--unit", default="voxtype.service")
    parser.add_argument(
        "--no-restart",
        dest="restart",
        action="store_false",
        help="render only; used by the service's ExecStartPre",
    )
    args = parser.parse_args()

    with open(args.template, encoding="utf-8") as handle:
        template = handle.read()

    terms = read_terms(args.vocabulary)
    prompt = args.prefix + ", ".join(terms)
    changed = write_if_changed(args.output, render(template, prompt))

    if changed and args.restart:
        subprocess.run(
            ["systemctl", "--user", "try-restart", args.unit],
            check=True,
        )

    print("changed" if changed else "unchanged")
    return 0


if __name__ == "__main__":
    sys.exit(main())
