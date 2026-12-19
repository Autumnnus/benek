# Changelog

What changed in each Benek release. Benek shows these notes in Settings › About and once in the notch after an
update, translated into every language Benek supports.

Format: one `## [version] - YYYY-MM-DD` heading per release, newest first, and one line per change written for
people who use Benek (not for developers). New changes go under `## [Unreleased]`. To release, rename that heading
to the version, then run `python3 scripts/changelog-sync.py` and translate the new lines (see
`docs/localization/conventions.md`). `scripts/release.sh` refuses to run until this is done.

## [Unreleased]

## [1.0.4] - 2026-12-19

- The lyric line no longer covers your windows: when a window sits under it, it moves up next to the notch, and it folds away when the pointer comes near.
- Lyrics keep showing while an AI agent works or another activity takes the notch.
- Choose Benek’s language in Settings › General.
- See what’s new in Settings › About; after an update, the notch tells you once.

## [1.0.3] - 2026-12-12

- Update in Settings › About now installs the new version and restarts Benek reliably.
- The Updates row shows the installed version and whether an update is downloading, ready or being installed.
- The menu bar item for installing an update appears only once the update is ready.

## [1.0.2] - 2026-12-12

- One-click updates: Benek downloads new versions in the background, checks their signature and offers them in the notch. Update installs and restarts.
- If you quit Benek while an update is ready, it is installed on the way out.

## [1.0.1] - 2026-12-07

- System › Apps shows each app’s energy and processor use for now, the last hour and today, with a timeline chart.
- Smart buttons on notifications: join calls, open links, add dates to Calendar, open addresses in Maps and copy tracking numbers.
- Claude Code no longer sends a “done” alert for background subagents; it arrives once everything has finished.
- OpenCode support: approvals in the notch, completion alerts and the MCP server.
- New AI Agents settings page. Agents can show progress and messages in the notch, ask short questions, start timers, add files to the Shelf, control music and read system status.
- The open notch no longer shows the battery percentage in its header.

## [1.0.0] - 2026-12-07

- First public release.
