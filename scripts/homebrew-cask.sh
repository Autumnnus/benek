#!/bin/zsh
# Prints the Homebrew cask. The release script calls this to produce dist/benek.rb;
# that file goes into the Homebrew repo (Autumnnus/homebrew-benek, Casks/benek.rb).
# Usage: ./scripts/homebrew-cask.sh <version> <sha256 of the disk image>
set -e
VERSION=${1:?Provide a version number}
SHA=${2:?Provide the sha256 digest}
cat <<CASK
cask "benek" do
  version "$VERSION"
  sha256 "$SHA"

  url "https://github.com/Autumnnus/benek/releases/download/v#{version}/Benek-#{version}.dmg"
  name "Benek"
  desc "Notch companion with media, notifications, a shelf and coding-agent approvals"
  homepage "https://github.com/Autumnnus/benek"

  livecheck do
    url :url
    strategy :github_latest
  end

  # Benek updates itself (Sparkle); brew upgrade leaves it alone unless --greedy is given.
  auto_updates true
  depends_on macos: :sequoia

  app "Benek.app"

  zap trash: [
    "~/Library/Application Support/Benek",
    "~/Library/Caches/io.github.autumnnus.benek",
    "~/Library/Logs/Benek",
    "~/Library/Preferences/io.github.autumnnus.benek.plist",
  ]
end
CASK
