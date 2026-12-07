#!/usr/bin/env python3
"""Checks the translation catalogs (docs/localization-plan.md, section 5).

Usage:
  scripts/l10n-check.py            # all languages
  scripts/l10n-check.py tr de      # only these languages

Checks:
  - every key has a translator comment,
  - every language has a translation, in the "translated" state,
  - placeholders (%@, %lld, %1$@ …) match the source,
  - strings with numbers have all plural forms,
  - no Turkish keys are left in code (the source language must be English).
Exits with 1 if there are problems.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CATALOGS = [ROOT / "Benek/Localizable.xcstrings", ROOT / "Benek/InfoPlist.xcstrings"]
SPEC = re.compile(r"%(?:(\d+)\$)?[-+ 0#]*\d*(?:\.\d+)?(lld|llu|ld|lu|lf|d|u|i|f|@|%)")
TURKISH = re.compile(r"[çğıöşüÇĞİÖŞÜ]")
# CLDR plural forms (for the app's languages)
PLURAL_FORMS = {
    "en": {"one", "other"}, "tr": {"other"}, "de": {"one", "other"}, "fr": {"one", "many", "other"},
    "es": {"one", "many", "other"}, "ja": {"other"}, "zh-Hans": {"other"}, "zh-Hant": {"other"},
    "ko": {"other"}, "pt-BR": {"one", "many", "other"}, "it": {"one", "many", "other"},
    "nl": {"one", "other"}, "ru": {"one", "few", "many", "other"}, "uk": {"one", "few", "many", "other"},
    "pl": {"one", "few", "many", "other"},
}


def placeholders(text):
    """Placeholder types by position (for order-independent comparison)."""
    found, index = {}, 0
    for match in SPEC.finditer(text):
        kind = match.group(2)
        if kind == "%":
            continue
        position = int(match.group(1)) if match.group(1) else index + 1
        index += 1
        found[position] = "lld" if kind in ("lld", "ld", "d", "i") else kind
    return found


def units(localization):
    """(form name, text) pairs; expands plural variations."""
    if "stringUnit" in localization:
        yield None, localization["stringUnit"]
    for kind, forms in localization.get("variations", {}).items():
        for form, value in forms.items():
            if "stringUnit" in value:
                yield f"{kind}.{form}", value["stringUnit"]


def main():
    wanted = set(sys.argv[1:])
    problems = []
    for path in CATALOGS:
        if not path.exists():
            continue
        catalog = json.loads(path.read_text(encoding="utf-8"))
        source = catalog.get("sourceLanguage", "en")
        languages = set()
        for item in catalog["strings"].values():
            languages |= set(item.get("localizations", {}))
        languages = sorted((languages - {source}) & wanted if wanted else languages - {source})
        for key, item in sorted(catalog["strings"].items()):
            if item.get("shouldTranslate") is False or item.get("extractionState") == "stale":
                continue
            where = f"{path.name}: {key!r}"
            if path.name == "Localizable.xcstrings" and TURKISH.search(key):
                problems.append(f"{where}: key is Turkish (must be English in code)")
            if not item.get("comment", "").strip():
                problems.append(f"{where}: no translator comment")
            source_text = key
            source_loc = item.get("localizations", {}).get(source)
            if source_loc and "stringUnit" in source_loc:
                source_text = source_loc["stringUnit"]["value"]
            expected = placeholders(source_text)
            for language in languages:
                localization = item.get("localizations", {}).get(language)
                if not localization:
                    problems.append(f"{where}: {language} translation missing")
                    continue
                forms = set()
                for form, unit in units(localization):
                    if form:
                        forms.add(form.split(".", 1)[1])
                    if unit.get("state") not in ("translated", None):
                        problems.append(f"{where}: {language} {form or ''} state is '{unit.get('state')}'")
                    got = placeholders(unit.get("value", ""))
                    if got != expected and not (form and form.endswith(("one", "zero")) and set(got.values()) <= set(expected.values())):
                        problems.append(f"{where}: {language} {form or ''} placeholders differ {got} ≠ {expected}")
                if forms and language in PLURAL_FORMS and not PLURAL_FORMS[language] <= forms:
                    problems.append(f"{where}: {language} plural forms missing {sorted(PLURAL_FORMS[language] - forms)}")
    for line in problems:
        print(line)
    print(f"\n{len(problems)} problem(s)" if problems else "No problems found.")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
