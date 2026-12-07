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
  MARKETING_VERSION="$VERSION" build 2>&1 | grep -E "error:" | grep -v "exit code 0" || true
BUILT="build.noindex/Build/Products/Release/$APP_NAME"
[ -d "$BUILT" ] || { echo "Build failed"; exit 1; }
./scripts/unregister-build.sh
# The release runs on both Apple silicon and Intel Macs (Universal): every piece must contain both architectures.
for binary in "$BUILT/Contents/MacOS/Benek" "$BUILT"/Contents/{Frameworks,Resources}/*.dylib(N); do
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

echo
echo "Ready: $DMG"
[ $NOTARIZE = 1 ] || { echo "Not notarized: this file is only for trying on this Mac, do not distribute it."; exit 0; }
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)
./scripts/homebrew-cask.sh "$VERSION" "$SHA" > "$DIST/benek.rb"
echo "sha256: $SHA"
echo "Homebrew cask: $DIST/benek.rb"
echo "Create a GitHub release tagged v$VERSION and attach the disk image; the cask file goes into the Homebrew repo."
