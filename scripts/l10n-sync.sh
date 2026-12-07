#!/bin/zsh
# Copies the strings in code into the translation catalog (Benek/Localizable.xcstrings), then checks it.
# Building from Xcode does this automatically; this is for command-line builds.
# Usage: ./scripts/l10n-sync.sh
set -e
cd "$(dirname "$0")/.."

xcodegen generate --quiet
xcodebuild -project Benek.xcodeproj -scheme Benek -configuration Release \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build.noindex -quiet build 2>&1 \
  | grep -v "IDERunDestination: Supported platforms" || true
./scripts/unregister-build.sh

# Only this Mac's architecture: the release script also builds for Intel, and that folder may hold stale strings.
DATA=(${(f)"$(find build.noindex/Build/Intermediates.noindex -path '*Release*' -path '*Benek.build*' -path "*/$(uname -m)/*" -name '*.stringsdata')"})
[ ${#DATA} -gt 0 ] || { echo "String list (.stringsdata) not found; the build may have failed."; exit 1; }
xcrun xcstringstool sync Benek/Localizable.xcstrings --stringsdata $DATA
echo "Translation catalog updated. Add comments and translations for the new strings:"
python3 scripts/l10n-check.py
