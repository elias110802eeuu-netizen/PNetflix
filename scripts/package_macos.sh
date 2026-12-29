#!/bin/bash
# Turns a built PNetflix.app into an Apple Silicon .dmg.
#
#   scripts/package_macos.sh <torrserver-darwin-arm64> <output.dmg>
#
# The TorrServer plugin prepares its engine but never copies it into the app, so
# a plain `flutter build macos` cannot play a torrent. This puts it beside the
# executable, where the plugin looks first, and signs everything again from the
# inside out, because adding a file breaks the signature Xcode left.
set -euo pipefail
cd "$(dirname "$0")/.."
engine=$1
output=$2
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/PNetflix.app"

ditto build/macos/Build/Products/Release/PNetflix.app "$app"
helper="$app/Contents/MacOS/torrserver-darwin-arm64"
install -m 755 "$engine" "$helper"

find "$app/Contents/Frameworks" -name '*.dylib' -type f -exec codesign --force --sign - {} \;
for framework in "$app"/Contents/Frameworks/*.framework; do
  codesign --force --sign - "$framework"
done
# The engine runs as a child process, so it takes on the app's own sandbox.
codesign --force --sign - --entitlements macos/Runner/Helper.entitlements "$helper"
codesign --force --sign - --entitlements macos/Runner/Release.entitlements "$app"
codesign --verify --deep --strict "$app"

ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname PNetflix -srcfolder "$stage" -ov -format UDZO "$output"
