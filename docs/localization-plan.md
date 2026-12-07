# Localization plan

Status (6 December 2026): **Wave 1 added.** German, French, Spanish, Japanese, and Simplified Chinese are in the catalog; a native-speaker review is still pending ([localization/review-needed.md](localization/review-needed.md)). Earlier status (9 November 2026): step 1 (infrastructure) is done. The source language is English; 1,212 strings live in `Benek/Localizable.xcstrings`, each with a translator comment and a Turkish translation. Permission prompts are in `Benek/InfoPlist.xcstrings`. Turkish screens were compared before and after; only two consistency fixes changed in the real UI ("Yapay Zekâ kotası" with a capital Z, the “Çıkar” quotation marks).

Tools: `scripts/l10n-check.py` (checks for missing translations, comments, placeholders, and plurals), `scripts/apple-terms.py` (looks up Apple terms in macOS). Rules for writing strings in code: [localization/conventions.md](localization/conventions.md). Terms: [localization/glossary.md](localization/glossary.md).

## 1. Languages

| Wave | Languages | Note |
|---|---|---|
| Current | Turkish (`tr`) | Today's strings are kept verbatim. |
| **Wave 1** | English (`en`), German (`de`), French (`fr`), Spanish (`es`), Japanese (`ja`), Simplified Chinese (`zh-Hans`) | German: long words, overflow testing. Japanese/Chinese: check fonts and widths. |
| Wave 2 | Brazilian Portuguese (`pt-BR`), Korean (`ko`), Italian (`it`), Russian (`ru`), Traditional Chinese (`zh-Hant`), Dutch (`nl`), Polish (`pl`), Ukrainian (`uk`) | After the wave 1 system has settled; volunteers can take these on. |
| Wave 3 | Arabic (`ar`), Hebrew (`he`) | Right-to-left: the island, settings, and pet screens must be mirrored. A separate design task. |

## 2. Infrastructure

- **The source language is English.** In `project.yml`, `developmentLanguage: tr` → `en` and `INFOPLIST_KEY_CFBundleDevelopmentRegion: tr` → `en`. Turkish is added as a translation of the source language and stays identical to today's strings.
- **One String Catalog:** `Benek/Localizable.xcstrings` (plus `InfoPlist.xcstrings` for permission texts if needed). `SWIFT_EMIT_LOC_STRINGS: YES` is turned on.
- **Code changes:**
  - SwiftUI `Text("…")`, `Button("…")`, `Toggle("…")`, etc. are read from the catalog automatically.
  - Strings kept as plain `String` (titles, descriptions, enum `title`/`caption`, `PetVisionFacts.pros/cons`, etc.) are wrapped in `String(localized:comment:)` or `LocalizedStringResource`.
  - Strings containing variables become a single formatted sentence instead of concatenation (`"…" + x`), so each language decides its own word order.
- **Plurals:** Every string that contains a number is defined in the catalog with plural variations (English one/other, Russian/Polish one/few/many/other, etc.).
- **Dates, times, numbers:** Never written by hand; formatted with `FormatStyle` according to the system language.
- **Language selection:** The app follows the Mac's language. A "Language" button is added to Settings that opens macOS's per-app language page (System Settings > General > Language & Region). There is no separate in-app language menu.

## 3. Context notes

**Every** string in the catalog gets a comment that states:

- where it appears (island / settings / tour / pet / menu…),
- what it is (title, button, description, accessibility label),
- the space limit (e.g. "single line in the island, at most ~24 characters"),
- what the variables are (such as `%@` = app name).

Example: `"Screen Vision"` — *"Settings > Pet: name of the feature that lets the pet look at lines on the screen. Toggle label, single line."*

## 4. Glossary and style

File: `docs/localization/glossary.md` (all languages in one table) + `docs/localization/style-<language>.md` per language.

- **Apple terms** (System Settings, Screen Recording, Accessibility, Dock, menu bar, Notification Center, Live Activities, Control Center, Focus…): in every language, use the word macOS itself uses. Source: the localized strings in the Mac's system apps and Apple's official localization glossaries. No guessing.
- **App terms** (island, pet, Screen Vision, Live Activities…): decided once per language and used the same everywhere; kept in the glossary with a short definition.
- **Style notes:** form of address (informal/formal, following Apple's choice in that language), capitalization rules for buttons and menus (Title Case in English, etc.), punctuation, abbreviation rules, Apple's tone in that language.

## 5. Translation and quality control

1. **Draft:** An AI model drafts the translations screen by screen (not sentence by sentence), using the glossary, style notes, and context notes, so the text reads naturally as a whole.
2. **Automated checks** (scripts under `scripts/`):
   - missing / outdated translations,
   - glossary terms used correctly,
   - space limits exceeded,
   - variables such as `%@` and `%lld` preserved,
   - plural variations complete.
3. **Screenshots:** `PreviewRenderer.swift` renders every screen to PNG in every language (a language parameter is to be added). Overflow, truncation, and bad line breaks are checked by eye. An overflow test with an elongated pseudo-language is added as well.
4. **Native-speaker review:** A native speaker makes the final check for naturalness and for any "written by AI" feel. Until a reviewer approves, the language is marked "experimental".

## 6. Places that are logic, not text

These files **look for Turkish words** on other apps' screens, or use `Locale(identifier: "tr")` in their logic:

- `Features/System/NotificationCodes.swift`
- `Features/Meeting/MeetingMonitor.swift`
- `Features/System/KeyboardTools.swift`
- `Features/AI/AIUsage.swift`

They are handled as a separate task, not as part of the UI translation: the words they look for move into per-language lists, and the equivalents in all supported languages are recognized regardless of the monitored app's language (and independent of our own app's language).

## 7. Settings search

`Settings/SettingsSearch.swift`: keywords are defined per language; search runs in the selected language, and typo tolerance is adapted for each language (Turkish-specific letter matching applies to Turkish only). English queries also return results in every language.

## 8. Adding a language (volunteers)

When the project goes open source, `CONTRIBUTING` gets a short guide:

1. Add the new language column to the glossary (Apple terms from macOS).
2. Write the style note.
3. Fill in the translations in `Localizable.xcstrings` (with Xcode).
4. Run the check script and the screenshot renderer, and attach the images.
5. Submit the change; the language stays "experimental" until a native speaker approves it.

No separate translation platform is used at first; one (Crowdin, Weblate, etc.) will be considered if the number of volunteers grows.

## 9. Implementation order

1. Infrastructure: switch the source language to English, set up the catalog, move all strings into the catalog. **Nothing changes in the Turkish UI**; screenshots are compared before and after.
2. English translation + glossary + style notes + context notes.
3. German, French, Spanish, Japanese, Chinese (Simplified).
4. Check every screen in every language, fix issues.
5. Features that read on-screen text (section 6) and settings search (section 7).
6. Native-speaker approval; remove the "experimental" labels.

## Open issues

- Who the native-speaker reviewer for each language will be (not yet known).
- To be decided in the Turkish review: terms that differ from Apple's (Zamanlayıcı ↔ Sayaç, Kilit ekranı ↔ Kilitli Ekran, Ekolayzır ↔ Ekolayzer, Hızlı Bakış ↔ Göz At); capitalization differences ("Finder'da Göster" / "Finder'da göster", "Metni Kopyala" / "Metni kopyala", "Ayarları aç" / "Sistem Ayarları'nı aç"); percent suffixes that don't agree with the number ("%82'i" — the correct form is "%82'si").
- Other language-dependent things noticed outside the logic in section 6: keyboard keys are uppercased with Turkish rules (`KeyboardTools`; in English, "i" → "İ"), the weather request sends `language=tr`, AI window names are lowercased with Turkish rules (`AIUsage`), the name and content of the `BENİ OKU.txt` file written to the pet folder, and the `CrashReporter` developer note staying in Turkish.
- The license and README will be handled separately when going open source.
