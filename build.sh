#!/bin/bash
set -eu
cd "$(dirname "$0")"
tmp=$(mktemp -d)
app="$tmp/FirstClick.app"
icons="$tmp/FirstClick.iconset"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$icons"
cp Info.plist "$app/Contents/"
for n in 16 32 128 256 512;do
 sips -z "$n" "$n" Icon.png --out "$icons/icon_${n}x${n}.png" >/dev/null
 sips -z "$((2*n))" "$((2*n))" Icon.png --out "$icons/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/FirstClick.icns"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos14.0 main.swift Settings.swift Updater.swift -o "$app/Contents/MacOS/FirstClick"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
"$app/Contents/MacOS/FirstClick" --test
ditto -c -k --keepParent "$app" ../FirstClick.zip
rm -r "$tmp"
