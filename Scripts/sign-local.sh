#!/bin/bash
# Explicitly sign only the local pre-release. Never upload or request an online timestamp.
set -euo pipefail
app="${1:?Provide a built Tinymand.app path}"
[[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist") == xyz.xravity.taprow ]]
identities="$(security find-identity -v -p codesigning | awk '/Developer ID Application:/{print $2}')"
if [[ -z "$identities" || "$identities" == *$'\n'* ]]; then
  echo 'Expected exactly one usable Developer ID Application identity.' >&2
  exit 1
fi
widget="$app/Contents/PlugIns/TinymandWidget.appex"
codesign --force --sign "$identities" --options runtime --timestamp=none --entitlements "$(dirname "$0")/../Resources/Widget/Widget.entitlements" "$widget"
for target in "$app/Contents/Helpers/tinymand" "$app"; do
  codesign --force --sign "$identities" --options runtime --timestamp=none "$target"
done
codesign --verify --strict --deep --verbose=2 "$app"
for target in "$app/Contents/Helpers/tinymand" "$widget" "$app"; do
  codesign -dvvv "$target" 2>&1 | awk '/^Authority=Developer ID Application:/{cert=1} /flags=.*runtime/{runtime=1} END{if(!cert || !runtime)exit 1}'
done
echo 'Developer ID verified for the app, the helper and the widget. Local only. Not notarized.'
