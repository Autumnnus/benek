#!/usr/bin/env python3
"""Finds Apple terms in macOS's own translations.

Usage:
  scripts/apple-terms.py "Screen Recording" "Accessibility"
  scripts/apple-terms.py --langs tr,de,ja "Menu Bar"

Looks for the exact English text in the .loctable files of system apps
and prints the same key's equivalent in the other languages. Used as a source
when filling in the glossary (docs/localization/glossary.md).
"""
import argparse
import glob
import plistlib
import sys
from collections import Counter, defaultdict

ROOTS = [
    "/System/Library/ExtensionKit/Extensions/*.appex/Contents/Resources/*.loctable",
    "/System/Applications/*.app/Contents/Resources/*.loctable",
    "/System/Applications/Utilities/*.app/Contents/Resources/*.loctable",
    "/System/Library/CoreServices/*.app/Contents/Resources/*.loctable",
    "/System/Library/PrivateFrameworks/*.framework/Versions/A/Resources/*.loctable",
    "/System/Library/PrivateFrameworks/*.framework/Resources/*.loctable",
    "/System/Library/Frameworks/*.framework/Versions/A/Resources/*.loctable",
    "/System/Library/Frameworks/*.framework/Resources/*.loctable",
]
DEFAULT_LANGS = "tr,de,fr,es,ja,zh_CN"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("terms", nargs="+")
    parser.add_argument("--langs", default=DEFAULT_LANGS)
    parser.add_argument("--exact", action="store_true", help="exact matches only (case-sensitive)")
    args = parser.parse_args()
    langs = args.langs.split(",")
    wanted = {t if args.exact else t.lower(): t for t in args.terms}
    found = defaultdict(lambda: defaultdict(Counter))  # term -> lang -> value -> count
    sources = defaultdict(set)

    files = sorted({f for pattern in ROOTS for f in glob.glob(pattern)})
    for path in files:
        try:
            with open(path, "rb") as handle:
                table = plistlib.load(handle)
        except Exception:
            continue
        english = table.get("en") or table.get("English") or {}
        for key, value in english.items():
            if not isinstance(value, str):
                continue
            probe = value if args.exact else value.lower()
            if probe not in wanted:
                continue
            term = wanted[probe]
            sources[term].add(path.split("/")[-3] if "/Contents/" in path else path.split("/")[-4])
            for lang in langs:
                translated = (table.get(lang) or {}).get(key)
                if isinstance(translated, str):
                    found[term][lang][translated] += 1

    for term in args.terms:
        print(f"== {term}  ({len(sources[term])} sources: {', '.join(sorted(sources[term])[:4])})")
        if not found[term]:
            print("   not found")
        for lang in langs:
            values = found[term][lang].most_common(3)
            print(f"   {lang:6} " + " | ".join(f"{v} ({n})" for v, n in values))
    return 0


if __name__ == "__main__":
    sys.exit(main())
