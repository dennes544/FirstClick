#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
xcrun swiftc -swift-version 5 Tests/main.swift Updater.swift -o "$tmp/test"
"$tmp/test" ../FirstClick.zip "$(plutil -extract CFBundleShortVersionString raw Info.plist)" "$@"
