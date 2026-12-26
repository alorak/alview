#!/bin/bash
# Builds out/alview.app. With --dmg also out/alview_<version>_aarch64.dmg.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64
app=out/alview.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --arch arm64 --show-bin-path)/alview" "$app/Contents/MacOS/alview"
cp Resources/Info.plist "$app/Contents/Info.plist"
[[ out/icon.icns -nt Resources/icon.svg ]] || swift scripts/icon.swift out/icon.icns
cp out/icon.icns "$app/Contents/Resources/icon.icns"
# The names of the languages are enough for macOS to show its own panels in them.
mkdir -p "$app/Contents/Resources/en.lproj" "$app/Contents/Resources/tr.lproj"
codesign --force --options runtime --sign - "$app"
echo "$app"

if [[ "${1:-}" == "--dmg" ]]; then
  version=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)
  dmg="out/alview_${version}_aarch64.dmg"
  stage=$(mktemp -d)
  trap 'rm -rf "$stage"' EXIT
  cp -R "$app" "$stage/"
  ln -s /Applications "$stage/Applications"
  hdiutil create -quiet -ov -volname alview -srcfolder "$stage" -format UDZO "$dmg"
  echo "$dmg"
fi
