# Writing user-visible text in code

The app is localized with one String Catalog: `Benek/Localizable.xcstrings`.
**English is the source language.** Every user-visible string in Swift is written in English;
all other languages (Turkish included) live in the catalog. Terms come from [glossary.md](glossary.md).

## Which API

| Where the text ends up | Write |
|---|---|
| SwiftUI views that take a `LocalizedStringKey`: `Text`, `Button`, `Toggle`, `Label`, `Picker`, `Section`, `LabeledContent`, `Menu`, `.help`, `.navigationTitle`, `.accessibilityLabel`, `.alert`, `.confirmationDialog`… | A plain English literal: `Text("Open System Settings")` |
| Anything stored or passed as `String` (properties, enum `title`/`caption`, function results, arrays, `NSMenuItem`, `NSAlert`, errors shown to the user, banner/HUD text) | `String(localized: "Show icon in menu bar")` |
| A value built with `String(format:)` | `String(format: String(localized: "%.2f s"), seconds)` — keep the same specifiers, so output in every language stays exactly as before |

- `Text(someString)` with a `String` **variable** shows it verbatim. That is correct when the variable already came from `String(localized:)`; never pass a raw literal through a `String` variable expecting it to be translated.
- Do not concatenate sentence pieces (`name + " yüklenemedi"`). Write one sentence with interpolation: `String(localized: "\(name) couldn’t be loaded")`. Each language orders words its own way.
- Interpolate `String` and integer values. Do not interpolate a raw `Double`/`CGFloat` (it becomes `%lf` and is formatted per locale with six decimals); format it to a `String` first, or use the `String(format:)` pattern above.
- Never compare UI text in logic (`if title == "Müzik"`). Compare identifiers or enum cases instead.

## What is *not* localized

Identifiers, `UserDefaults` keys, SF Symbol names, JSON/API keys, URLs, bundle IDs, regexes, AppleScript source, `print`/log messages, debug-only tools (`Support/*Debug*.swift`, `PreviewRenderer.swift`, `ReplyBannerTest.swift`), and **text the app looks for on screen in other apps** (notification codes, meeting window titles, keyboard-tool and AI-usage parsing). That last group is handled separately: it must recognize every supported language, independent of the app’s own language.

## Catalog rules

- Every key has a **comment**: where it appears (notch / settings page / onboarding / pet / menu…), what it is (title, button, toggle, caption, accessibility label), the space it has ("single line in the closed notch, ~20 characters"), and what each placeholder is (`%@` = app name).
- Strings with a count get **plural variations** (English `one`/`other`; other languages per their own rules).
- When a translation reorders placeholders, use positional specifiers: `%2$@ … %1$lld`.
- Same English text with two different meanings needs two different keys — write the English so the meaning is unambiguous, or use `String(localized: "pet.size.title", defaultValue: "Size")`.

## Adding or changing a string

1. Write the English in code with the right API (above).
2. Run `./scripts/l10n-sync.sh` (or build in Xcode): new keys appear in `Localizable.xcstrings`, removed ones are marked stale.
3. In the catalog, give each new key a comment and a translation for **every supported language** (every language already in the catalog). No string ships in only some languages. Changing the English text creates a new key, so the old translations must be carried over.
4. `python3 scripts/l10n-check.py` must print “No problems found.” before committing.

## English style

See the style section of [glossary.md](glossary.md): Title Case for buttons, menu items, tab and page titles; sentence case for toggles, labels and captions; “typographic quotes” and the single-character ellipsis "…".
