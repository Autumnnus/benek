# Contributing to Benek

Thanks for helping. Bug reports, translation fixes, and pull requests are all welcome.

## Reporting a bug or asking for a feature

Use the [issue templates](https://github.com/Autumnnus/benek/issues/new/choose). For a bug, please include your macOS version, your Mac model (with or without a notch, Apple silicon or Intel), and the Benek version from Settings › About. A screenshot of the notch helps a lot.

Security problems should not go in a public issue: see [SECURITY.md](SECURITY.md).

## Building

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen). The Xcode project is generated from `project.yml` and is not checked in.

```bash
brew install xcodegen
./scripts/run.sh            # generate, build Release, sign, install to /Applications, open
./scripts/run.sh Debug      # same with a Debug build
```

Without a Developer ID certificate the app is signed ad hoc, so macOS asks for its permissions again after every build. Open the installed copy in `/Applications` rather than the one in `build.noindex/`: macOS ties permissions to the app it launched.

## Project layout

| Folder | What lives there |
|---|---|
| `Benek/App` | App entry point and launch arguments |
| `Benek/Core` | Settings, live activity queue, shared models |
| `Benek/Notch` | The notch window, closed (compact) and open views |
| `Benek/Features/*` | One folder per feature: Media, Calendar, Pet, Agents, System… |
| `Benek/Onboarding` | The welcome tour |
| `Benek/Settings` | Settings window and settings search |
| `Benek/Support` | Updates, crash reports, preview renderer and other debug tools |
| `NowPlayingBridge` | Small helper that reads what is playing |
| `scripts` | Build, release, localization, and site scripts |

## Checking UI changes without clicking around

The app binary has a few command-line modes that draw views to PNG files and quit. They do not need any permissions:

```bash
BIN=build.noindex/Build/Products/Release/Benek.app/Contents/MacOS/Benek
"$BIN" --render-previews /tmp/previews               # every notch state
"$BIN" --render-previews /tmp/onboarding onboarding  # the welcome tour
"$BIN" --snapshot-settings /tmp/settings             # the settings window
"$BIN" -AppleLanguages '(de)' --render-previews /tmp/de   # in another language
```

Put `-AppleLanguages` before the mode flag. Use these to attach before/after images to a pull request that changes the UI.

## Localization

Benek ships in English, Turkish, German, French, Spanish, Japanese, and Simplified Chinese. Every piece of user-visible text has to exist in all of them.

- Write English in code: `Text("…")` or `String(localized: "…")`. Never put another language directly in code.
- After adding or changing text, run `./scripts/l10n-sync.sh`. It builds the app and adds new keys to `Benek/Localizable.xcstrings`.
- Give each new key a translator comment (where it appears and how much room it has) and a translation in every language. Use the fixed terms in [docs/localization/glossary.md](docs/localization/glossary.md); Apple terms must match macOS (`scripts/apple-terms.py` looks them up).
- Changing English text creates a new key: carry over the existing translations and update them.
- Check tight spots (closed notch, buttons, onboarding) with `--render-previews` in each language.
- `python3 scripts/l10n-check.py` must print "No problems found." before you open the pull request.

If you only want to fix a translation, edit `Benek/Localizable.xcstrings` (or `Benek/InfoPlist.xcstrings` for permission prompts) directly; you do not need to build. More detail: [docs/localization/conventions.md](docs/localization/conventions.md).

Not localized: identifiers, UserDefaults keys, log messages, and debug-only tools.

## Pull requests

- Keep a pull request to one change, and describe what you changed and how you checked it.
- If people using Benek will notice the change, add one line for it under `## [Unreleased]` in [CHANGELOG.md](CHANGELOG.md). Write it for them, not for developers. At release time the section gets a version, and `python3 scripts/changelog-sync.py` copies it into the app, where it is translated like any other text.
- Write code comments, commit messages, and log messages in English.
- Follow the style of the surrounding code. There is no linter; the build should produce no new warnings.
- New optional features start turned off and should not appear over full-screen video or games.
- By contributing you agree that your contribution is released under the [GPL-3.0](LICENSE).

## Code of conduct

Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md).
