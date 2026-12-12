<p align="center"><img src="docs/benek-icon.png" width="128" alt="Benek icon"></p>

# Benek

Benek turns the notch at the top of your Mac's screen into something useful: music, notifications, timers, your coding agents, and a small pet that lives on your desktop. On Macs without a notch it draws one, or a floating island.

<p align="center"><img src="docs/readme-hero.png" width="840" alt="The notch opened on the Home tab, showing the song that is playing, the date, and the weather"></p>

Türkçe: [README.tr.md](README.tr.md)

## What it does

**In the open notch**

- **Home**: the song that is playing, with lyrics and a visualizer, next to your day's events.
- **Notifications**: history, quick reply, and one-click copy for verification codes.
- **Clipboard**: history of what you copied.
- **Notes**: Quick Note and your Reminders.
- **Shelf**: a place to drop files, then AirDrop or convert them.
- **Calendar** and **Timer** (timer, Pomodoro, stopwatch).
- **System**: processor, memory, network, disk, per-app volume, and display brightness.
- **AI**: usage limits and spending for Claude, Codex, Gemini, and others.

**In the closed notch (Live Activities)**

Now playing, volume and brightness, battery, Bluetooth devices, calls (Zoom, Meet, Teams, Slack, FaceTime), downloads, screenshots, Focus, and upcoming events. Music and info also show on the Lock Screen.

**Coding agents**

When Claude Code, Codex, or OpenCode asks for permission to run a command or edit a file, Allow and Deny appear in the notch. While an agent works you see it in the notch, and you get one "Done" when the whole job, background agents included, is finished.

Benek is also an MCP server for Claude Code, Codex, OpenCode, Antigravity, and any other MCP app. Connected agents can show a progress bar and short notes in the notch, ask you multiple-choice questions there, put the files they make on the Shelf, start timers, control music, check what is slowing your Mac down, and change Benek's settings or design a pet for you. Reading your calendar, clipboard history, and notifications needs a separate permission. Set it up in Settings › AI Agents.

**Desktop pet**

A pixel pet that walks along the Dock and your windows, climbs, naps, and can be dragged around. Seven are built in, and you can import your own or have an AI tool draw one.

## Install

**Homebrew**

```bash
brew install --cask autumnnus/benek/benek
```

**Direct download**

Download the latest `Benek-<version>.dmg` from the [Releases page](https://github.com/Autumnnus/benek/releases/latest), open it, and drag Benek to Applications.

Releases are signed with a Developer ID and notarized by Apple, so macOS opens them without a warning. The first launch starts a welcome tour that walks you through modules and permissions.

Benek updates itself. Once a day it checks for a new version and downloads it in the background; when it's ready, the notch shows an **Update** button that installs it and restarts Benek in one click (if you quit Benek first, the update is installed on the way out). Updates are signed and verified before they are installed. This works from version 1.0.2 on; older copies update once by hand (`brew upgrade --cask benek` or the new disk image).

## Requirements

- macOS 15 or later (developed and tested on macOS 27)
- Apple silicon or Intel (one Universal app for both)

On Intel Macs, external monitors are dimmed in software instead of through the monitor's own brightness control (DDC).

Benek works with or without a hardware notch. It is available in English, Turkish, German, French, Spanish, Japanese, and Simplified Chinese. The last five are new and no native speaker has checked them yet; if something reads oddly, see [docs/localization/review-needed.md](docs/localization/review-needed.md) and open an issue.

## Build from source

You need Xcode (the project is built with Xcode 27) and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
./scripts/run.sh
```

`run.sh` generates the project, builds a Release app, signs it, copies it to `/Applications`, and opens it. Without a Developer ID certificate the app is signed ad hoc, and macOS asks for its permissions again after every build.

## Permissions

macOS asks for each of these separately, and only for the features you turn on.

| Permission | Used for |
|---|---|
| Accessibility | Volume and brightness indicators, Clean Keyboard, Show Keys, Stay Online |
| Full Disk Access | Showing incoming notifications and detecting Focus |
| Calendar, Reminders | Events and to-dos |
| Location | Weather |
| Camera | Mirror |
| Screen Recording | Scanning QR codes on screen; optional screen vision for the pet |
| Bluetooth, Files and Folders, Automation, System Audio Recording, Keychain | Asked by macOS the first time the related feature is used |

## Privacy

Benek has no account and no analytics. It goes online only for:

- **Weather**: your approximate location is sent to Open-Meteo.
- **Artwork and lyrics**: the song's name is sent to iTunes and lrclib.net.
- **AI usage limits**: your own sign-ins are sent to their own providers to read your limits.
- **Updates**: once a day Benek reads the update feed attached to the latest GitHub release, and downloads a newer version from GitHub. You can turn this off in Settings › General.

Nothing else leaves your Mac.

## Good to know

- Benek is not affiliated with Apple.
- It relies on private macOS interfaces (for example to read what is playing and to draw on the Lock Screen). That is why it is not on the Mac App Store, and a macOS update can break a feature until Benek is updated.

## License

Benek is free software, released under the [GNU General Public License v3.0](LICENSE). You may use, study, share, and change it; if you distribute a changed version, it must stay under the same license.

Copyright © 2026 Kadir
