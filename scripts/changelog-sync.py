#!/usr/bin/env python3
"""Keeps the in-app release notes in step with CHANGELOG.md.

CHANGELOG.md is the only place release notes are written. This script turns its released sections into
Benek/Support/Changelog.swift, where every line is a String(localized:) so it is translated like any other text.

Usage:
  python3 scripts/changelog-sync.py                 # rewrite Changelog.swift
  python3 scripts/changelog-sync.py --check         # exit 1 if Changelog.swift is out of date
  python3 scripts/changelog-sync.py --notes 1.0.4   # print the release's notes as Markdown (for the Sparkle feed)
  python3 scripts/changelog-sync.py --has 1.0.4     # exit 1 if CHANGELOG.md has no section for that version
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CHANGELOG = ROOT / "CHANGELOG.md"
OUTPUT = ROOT / "Benek/Support/Changelog.swift"
HEADING = re.compile(r"^## \[(?P<version>[^\]]+)\](?: - (?P<date>\d{4}-\d{2}-\d{2}))?\s*$")


def parse():
    """Returns [(version, date, [lines])] in file order; the Unreleased section is included with date None."""
    releases = []
    for raw in CHANGELOG.read_text(encoding="utf-8").splitlines():
        match = HEADING.match(raw)
        if match:
            releases.append((match["version"], match["date"], []))
        elif releases and raw.startswith("- "):
            releases[-1][2].append(raw[2:].strip())
        elif releases and raw.startswith("  ") and releases[-1][2]:
            # A wrapped bullet continues the previous line.
            releases[-1][2][-1] += " " + raw.strip()
    for version, date, lines in releases:
        if version != "Unreleased" and not date:
            sys.exit(f"CHANGELOG.md: [{version}] has no date (expected '## [{version}] - YYYY-MM-DD').")
        if not lines and version != "Unreleased":
            sys.exit(f"CHANGELOG.md: [{version}] has no changes listed.")
    return releases


def swift_literal(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render(releases):
    out = [
        "// Generated from CHANGELOG.md by scripts/changelog-sync.py. Do not edit by hand: change CHANGELOG.md and run the script.",
        "import Foundation",
        "",
        "extension Changelog {",
        "    static let releases: [Release] = [",
    ]
    for version, date, lines in releases:
        if version == "Unreleased":
            continue
        comment = (f"Settings › About › What’s New (and Version History): one change in Benek {version}. "
                   "Written for people who use Benek; one or two sentences, wraps freely.")
        out.append(f"        Release(version: {swift_literal(version)}, date: {swift_literal(date)}, changes: [")
        for line in lines:
            out.append(f"            String(localized: {swift_literal(line)}, comment: {swift_literal(comment)}),")
        out.append("        ]),")
    out += ["    ]", "}", ""]
    return "\n".join(out)


def main():
    args = sys.argv[1:]
    releases = parse()
    if args[:1] == ["--notes"] and len(args) == 2:
        for version, _, lines in releases:
            if version == args[1]:
                print("\n".join(f"- {line}" for line in lines))
                return
        sys.exit(f"CHANGELOG.md has no section for {args[1]}.")
    if args[:1] == ["--has"] and len(args) == 2:
        if not any(version == args[1] for version, _, _ in releases):
            sys.exit(f"CHANGELOG.md has no '## [{args[1]}] - YYYY-MM-DD' section. Rename [Unreleased] to it first.")
        return
    text = render(releases)
    if args == ["--check"]:
        if not OUTPUT.exists() or OUTPUT.read_text(encoding="utf-8") != text:
            sys.exit("Benek/Support/Changelog.swift is out of date: run python3 scripts/changelog-sync.py")
        print("Changelog.swift is up to date.")
        return
    if args:
        sys.exit(__doc__)
    OUTPUT.write_text(text, encoding="utf-8")
    print(f"Wrote {OUTPUT.relative_to(ROOT)}; run ./scripts/l10n-sync.sh and translate the new lines.")


if __name__ == "__main__":
    main()
