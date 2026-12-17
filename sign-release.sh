#!/bin/bash
set -euo pipefail
umask 077
: "${FIRSTCLICK_P12:?Missing FIRSTCLICK_P12}" "${FIRSTCLICK_PASSWORD:?Missing FIRSTCLICK_PASSWORD}"
dir=$(mktemp -d)
kc="$dir/release.keychain-db"
cleanup() {
  security delete-keychain "$kc" >/dev/null 2>&1 || true
  rm -rf "$dir"
}
trap cleanup EXIT
password=$(openssl rand -hex 32)
security create-keychain -p "$password" "$kc"
security unlock-keychain -p "$password" "$kc"
# The hosted runner must also discover the identity via its search list.
if [[ ${RUNNER_ENVIRONMENT:-} == github-hosted ]]; then security list-keychains -d user -s "$kc" "$HOME/Library/Keychains/login.keychain-db"; fi
echo "Importing signing identity"
printf '%s' "$FIRSTCLICK_P12" | base64 -D > "$dir/key.p12"
security import "$dir/key.p12" -k "$kc" -P "$FIRSTCLICK_PASSWORD" -T /usr/bin/codesign
unset FIRSTCLICK_P12 FIRSTCLICK_PASSWORD
echo "Configuring private key access"
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$kc" >/dev/null
ditto -x -k ../FirstClick.zip "$dir"
app="$dir/FirstClick.app"
echo "Signing FirstClick"
codesign --force --keychain "$kc" --sign 1DA4EFE7F10D91D6FA8CA5CB47F8E92E149A515A --timestamp=none "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$dir/FirstClick.zip"
mv "$dir/FirstClick.zip" ../FirstClick.zip
