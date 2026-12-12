#!/bin/zsh
# Generates the project, builds, signs, installs into the Applications folder and opens the app.
# Usage: ./scripts/run.sh [Debug|Release]   (default: Release)
#
# Signing: if the keychain has a "Developer ID Application" certificate, signs with it, using the hardened
# runtime and entitlements as in a release; macOS permissions (Accessibility, Camera…) are then granted to
# the same identity as the release build and are not reset between builds. Otherwise signs ad hoc, and
# permissions are asked again on every build.
set -e
cd "$(dirname "$0")/.."

CONFIG=${1:-Release}
APP_NAME="Benek.app"
ENTITLEMENTS="scripts/Benek.entitlements"
if [ -w /Applications ]; then INSTALL_DIR=/Applications; else INSTALL_DIR="$HOME/Applications"; fi

xcodegen generate --quiet
xcodebuild -project Benek.xcodeproj -scheme Benek -configuration "$CONFIG" \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build.noindex -quiet build 2>&1 \
  | grep -v "IDERunDestination: Supported platforms" || true

BUILT="build.noindex/Build/Products/$CONFIG/$APP_NAME"
[ -d "$BUILT" ] || { echo "Build failed"; exit 1; }
./scripts/unregister-build.sh

DEVELOPER_ID=$(security find-identity -v -p codesigning | grep "Developer ID Application" | head -1 | sed -E 's/.*"(.*)"/\1/')
if [ -n "$DEVELOPER_ID" ]; then
  SIGN=(--force --options runtime --timestamp=none --sign "$DEVELOPER_ID")
  APP_SIGN=("${SIGN[@]}" --entitlements "$ENTITLEMENTS")
else
  echo "Note: no Developer ID certificate, signing ad hoc (macOS will ask for permissions again on every build)."
  SIGN=(--force --sign -)
  APP_SIGN=("${SIGN[@]}")
fi

# So no unsigned build copy is left next to the installed one, the signature is applied to the copied app.
STAGE="build.noindex/install-stage"
rm -rf "$STAGE" && mkdir -p "$STAGE"
ditto "$BUILT" "$STAGE/$APP_NAME"
for lib in "$STAGE/$APP_NAME"/Contents/{Frameworks,Resources}/*.dylib(N); do codesign "${SIGN[@]}" "$lib"; done
# Sparkle (updates): helpers inside out, as in release.sh.
SPARKLE="$STAGE/$APP_NAME/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign "${SIGN[@]}" "$SPARKLE/XPCServices/Installer.xpc"
codesign "${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/XPCServices/Downloader.xpc"
codesign "${SIGN[@]}" "$SPARKLE/Autoupdate"
codesign "${SIGN[@]}" "$SPARKLE/Updater.app"
codesign "${SIGN[@]}" "$STAGE/$APP_NAME/Contents/Frameworks/Sparkle.framework"
codesign "${APP_SIGN[@]}" "$STAGE/$APP_NAME"

# Quit only the main app; keep the "--mcp" bridges started by agents running.
MAIN_PID=$(ps -axo pid=,command= | grep "[/]$APP_NAME/Contents/MacOS/Benek\$" | awk '{print $1}')
if [ -n "$MAIN_PID" ]; then
  kill $MAIN_PID 2>/dev/null || true
  for i in {1..20}; do kill -0 $MAIN_PID 2>/dev/null || break; sleep 0.2; done
fi
rm -rf "$INSTALL_DIR/$APP_NAME"
ditto "$STAGE/$APP_NAME" "$INSTALL_DIR/$APP_NAME"
rm -rf "$STAGE"
open "$INSTALL_DIR/$APP_NAME"
echo "Installed: $INSTALL_DIR/$APP_NAME"
