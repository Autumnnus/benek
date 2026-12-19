#!/bin/zsh
# Builds a release package: builds, signs with the hardened runtime, notarizes with Apple and makes a .dmg.
#
# Usage:
#   ./scripts/release.sh 1.0.0            # real release (needs a Developer ID certificate and a notary profile)
#   ./scripts/release.sh 1.0.0 --local    # trial: signs without a certificate (ad hoc), does not submit to Apple
#   ./scripts/release.sh 1.0.0 --unnotarized  # signs with Developer ID, does not submit to Apple (for trying on this Mac;
#                                             permissions are granted to the same identity as the real release; not for distribution)
#
# Keep the Mac unlocked while it runs (5-10 minutes) and do not start a second run at the same time:
# both runs use the same dist/stage folder and overwrite each other's files.
#
# One-time setup (for a real release):
#   1. Xcode > Settings > Accounts > your personal account > Manage Certificates > + > "Developer ID Application"
#   2. xcrun notarytool store-credentials benek-notary --apple-id <Apple ID> --team-id <team ID>
#      (asks for an app-specific password; appleid.apple.com > Sign-In and Security > App-Specific Passwords)
#   3. The Sparkle update key must be in the login keychain (made once with Sparkle's generate_keys; its public half is
#      SUPublicEDKey in Benek/Info.plist). Without it no appcast can be signed and installed copies can't update.
#      Back it up: build.noindex/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys -x <file> (keep the file private).
#
# Output: the disk image, dist/appcast.xml (Sparkle feed) and dist/benek.rb (Homebrew cask).
# Attach BOTH the disk image and appcast.xml to the GitHub release: installed copies read
# https://github.com/Autumnnus/benek/releases/latest/download/appcast.xml to find updates.
set -e
cd "$(dirname "$0")/.."

VERSION=${1:?Provide a version number, e.g. ./scripts/release.sh 1.0.0}
MODE=${2:-}
APP_NAME="Benek.app"
VOLUME="Benek"
PROFILE="benek-notary"
ENTITLEMENTS="scripts/Benek.entitlements"
DIST="dist"
DMG="$DIST/Benek-$VERSION.dmg"
SPARKLE_BIN="build.noindex/SourcePackages/artifacts/sparkle/Sparkle/bin"

# Release notes: CHANGELOG.md must have this version, and the in-app copy (translated) must match it.
python3 scripts/changelog-sync.py --has "$VERSION"
python3 scripts/changelog-sync.py --check
python3 scripts/l10n-check.py | tail -1 | grep -q "No problems found." \
  || { echo "Translations are incomplete: run python3 scripts/l10n-check.py"; exit 1; }

NOTARIZE=1
if [ "$MODE" = "--local" ]; then
  NOTARIZE=0
  SIGN=(--force --options runtime --timestamp=none --sign -)
else
  IDENTITY=$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)"/\1/')
  [ -n "$IDENTITY" ] || { echo "Developer ID Application certificate not found. See the setup steps at the top of this script."; exit 1; }
  if [ "$MODE" = "--unnotarized" ]; then
    NOTARIZE=0
  else
    xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 \
      || { echo "Notary profile ($PROFILE) not found. Do setup step 2 at the top of this script."; exit 1; }
  fi
  SIGN=(--force --options runtime --timestamp --sign "$IDENTITY")
  echo "Signing identity: $IDENTITY"
fi

echo "1/5 Building ($VERSION)…"
xcodegen generate --quiet
xcodebuild -project Benek.xcodeproj -scheme Benek -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath build.noindex -quiet ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$VERSION" build 2>&1 | grep -E "error:" | grep -v "exit code 0" || true
BUILT="build.noindex/Build/Products/Release/$APP_NAME"
[ -d "$BUILT" ] || { echo "Build failed"; exit 1; }
./scripts/unregister-build.sh
# The release runs on both Apple silicon and Intel Macs (Universal): every piece must contain both architectures.
for binary in "$BUILT/Contents/MacOS/Benek" "$BUILT"/Contents/{Frameworks,Resources}/*.dylib(N) \
              "$BUILT/Contents/Frameworks/Sparkle.framework/Versions/B/Sparkle"; do
  ARCHES=$(lipo -archs "$binary")
  [[ "$ARCHES" == *arm64* && "$ARCHES" == *x86_64* ]] || { echo "Not universal: $binary ($ARCHES)"; exit 1; }
done
BUILT_VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$BUILT/Contents/Info.plist")
[ "$BUILT_VERSION" = "$VERSION" ] || { echo "Version mismatch: $BUILT_VERSION"; exit 1; }

echo "2/5 Signing…"
rm -rf "$DIST/stage" && mkdir -p "$DIST/stage"
ditto "$BUILT" "$DIST/stage/$APP_NAME"
APP="$DIST/stage/$APP_NAME"
for lib in "$APP"/Contents/{Frameworks,Resources}/*.dylib(N); do codesign "${SIGN[@]}" "$lib"; done
# Sparkle's helpers are signed inside out, as Sparkle's documentation asks (the Downloader keeps its own entitlements).
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${SIGN[@]}" "$SPARKLE/XPCServices/Installer.xpc"
codesign "${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
codesign "${SIGN[@]}" "$SPARKLE/Autoupdate"
codesign "${SIGN[@]}" "$SPARKLE/Updater.app"
codesign "${SIGN[@]}" "$APP/Contents/Frameworks/Sparkle.framework"
codesign "${SIGN[@]}" --entitlements "$ENTITLEMENTS" "$APP"
codesign --verify --deep --strict "$APP"

if [ $NOTARIZE = 1 ]; then
  echo "3/5 Notarizing the app with Apple (may take a few minutes)…"
  ditto -c -k --keepParent "$APP" "$DIST/stage/app.zip"
  xcrun notarytool submit "$DIST/stage/app.zip" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$APP"
  rm "$DIST/stage/app.zip"
else
  echo "3/5 (trial) Apple notarization skipped"
fi

echo "4/5 Preparing the disk image…"
ln -s /Applications "$DIST/stage/Applications"
rm -f "$DMG"
# On macOS 26 and later hdiutil create is deprecated; the new command is used when available.
if diskutil image create from --help >/dev/null 2>&1; then
  diskutil image create from --format UDZO --volumeName "$VOLUME" "$DIST/stage" "$DMG" >/dev/null 2>&1
else
  hdiutil create -volname "$VOLUME" -srcfolder "$DIST/stage" -ov -format UDZO "$DMG" >/dev/null
fi
[ -f "$DMG" ] || { echo "Could not create the disk image"; exit 1; }
rm -rf "$DIST/stage"

[ "$MODE" = "--local" ] || codesign --force --timestamp --sign "$IDENTITY" "$DMG"
if [ $NOTARIZE = 1 ]; then
  echo "5/5 Notarizing the disk image…"
  # The notary profile can only be read while the Mac is unlocked. If the screen locks meanwhile, continue by hand from here.
  xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1 || {
    echo "Could not read the notary profile (happens if the screen locked). The app is notarized; only the disk image remains."
    echo "Unlock the Mac and run:"
    echo "  xcrun notarytool submit \"$DMG\" --keychain-profile $PROFILE --wait && xcrun stapler staple \"$DMG\""
    exit 1
  }
  xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
  xcrun stapler staple "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG"
else
  echo "5/5 (trial) Disk image notarization skipped"
fi

# Sparkle feed: one entry, this version, signed with the update key from the keychain (macOS may ask to allow access).
FEED="$DIST/feed"
rm -rf "$FEED" && mkdir -p "$FEED" && cp "$DMG" "$FEED/"
# A notes file named like the disk image becomes the update's description in Sparkle's window.
python3 scripts/changelog-sync.py --notes "$VERSION" > "$FEED/Benek-$VERSION.md"
"$SPARKLE_BIN/generate_appcast" --download-url-prefix "https://github.com/Autumnnus/benek/releases/download/v$VERSION/" \
  --full-release-notes-url "https://github.com/Autumnnus/benek/releases/tag/v$VERSION" \
  --link "https://github.com/Autumnnus/benek" --embed-release-notes -o "$DIST/appcast.xml" "$FEED"
rm -rf "$FEED"
grep -q "sparkle:edSignature" "$DIST/appcast.xml" || { echo "appcast.xml is not signed; is the Sparkle key in the keychain?"; exit 1; }

echo
echo "Ready: $DMG"
echo "Sparkle feed: $DIST/appcast.xml"
[ $NOTARIZE = 1 ] || { echo "Not notarized: this file is only for trying on this Mac, do not distribute it."; exit 0; }
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
./scripts/homebrew-cask.sh "$VERSION" "$SHA" > "$DIST/benek.rb"
echo "sha256: $SHA"
echo "Homebrew cask: $DIST/benek.rb"
echo "Create a GitHub release tagged v$VERSION and attach the disk image AND appcast.xml (installed copies update from it);"
echo "use the notes from: python3 scripts/changelog-sync.py --notes $VERSION"
echo "the cask file goes into the Homebrew repo."
