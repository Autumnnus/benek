#!/bin/zsh
# On every build, Xcode registers the app in the build folder with macOS's app list. Because it has the
# same identity as the installed version, macOS (relaunch after granting a permission, Spotlight, `open -b`)
# may open this unsigned copy instead of the installed one; that copy has no permissions, and tests end up
# running on the wrong version.
#
# Two measures work together:
#   1. The build folder is named build.noindex: Spotlight does not index folders ending in .noindex.
#   2. This script removes the build copies from the app list. Every script that builds (run.sh,
#      l10n-sync.sh, release.sh) calls it after building.
cd "$(dirname "$0")/.."
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
for app in build.noindex/Build/Products/*/Benek.app(N); do
  "$LSREGISTER" -u "$PWD/$app" >/dev/null 2>&1 || true
done
exit 0
