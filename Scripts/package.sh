#!/bin/bash
# Run from an unpacked source checkout on macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
out="${1:-$PWD/dist}"
scratch="${TINYMAND_BUILD:-$PWD/.build}"
config="${CONFIGURATION:-release}"
mkdir -p "$out" "$scratch"
stage=$(mktemp -d "$scratch/stage.XXXXXX")
app="$stage/Tinymand.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources" "$stage/Tinymand.iconset"
swift build -c "$config" --scratch-path "$scratch" "${@:2}"
bin=$(swift build -c "$config" --scratch-path "$scratch" --show-bin-path "${@:2}")
cp "$bin/Tinymand" "$app/Contents/MacOS/"
cp "$bin/tinymand-ctl" "$app/Contents/Helpers/tinymand"
if [[ "$config" == release ]]; then
    strip -S -x "$app/Contents/MacOS/Tinymand"
    strip -S -x "$app/Contents/Helpers/tinymand"
fi
cp Resources/Zstandard-LICENSE.txt "$app/Contents/Resources/"
cp -R Resources/Localization "$app/Contents/Resources/"
cp -R Resources/System/*.lproj "$app/Contents/Resources/"
cp Resources/Info.plist "$app/Contents/"

# The desktop widget is a small sandboxed program inside the app. It may read one file with names and colors.
widget="$app/Contents/PlugIns/TinymandWidget.appex"
mkdir -p "$widget/Contents/MacOS" "$widget/Contents/Resources"
cp "$bin/TinymandWidget" "$widget/Contents/MacOS/"
[[ "$config" != release ]] || strip -S -x "$widget/Contents/MacOS/TinymandWidget"
cp Resources/Widget/Info.plist "$widget/Contents/"
cp -R Resources/System/*.lproj "$widget/Contents/Resources/"

# Shortcuts and Spotlight read a description of the app's actions. Xcode projects create it by themselves, packages do not.
actions="$stage/actions"; mkdir -p "$actions"
sdk="$(xcrun --show-sdk-path)"; triple="$(uname -m)-apple-macos15.0"
echo '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider"]' > "$actions/protocols.json"
xcrun swiftc -wmo -typecheck -suppress-warnings -parse-as-library -module-name TapRow -sdk "$sdk" -target "$triple" -I "$bin/Modules" -I "$bin" -I "$bin/FrameReader.build" \
    -emit-const-values-path "$actions/Tinymand.swiftconstvalues" -Xfrontend -const-gather-protocols-file -Xfrontend "$actions/protocols.json" "$PWD"/Sources/Tinymand/*.swift
printf '%s\n' "$PWD"/Sources/Tinymand/*.swift > "$actions/sources"; echo "$actions/Tinymand.swiftconstvalues" > "$actions/values"
xcrun appintentsmetadataprocessor --output "$actions" --module-name TapRow --sdk-root "$sdk" --platform-family macOS --deployment-target 15.0 --target-triple "$triple" \
    --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun -f swiftc)")")")" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
    --source-file-list "$actions/sources" --swift-const-vals-list "$actions/values" --force --quiet-warnings 2> "$actions/log" || { cat "$actions/log"; exit 1; }
[[ -s "$actions/Metadata.appintents/extract.actionsdata" ]] || { echo "Shortcuts description is missing"; cat "$actions/log"; exit 1; }
cp -R "$actions/Metadata.appintents" "$app/Contents/Resources/"
if [[ -n "${TINYMAND_ICON:-}" ]]; then
    cp "$TINYMAND_ICON" "$app/Contents/Resources/Tinymand.icns"
else
    swiftc -parse-as-library Sources/Tinymand/Orbit.swift Scripts/Icon.swift -o "$stage/MakeIcon"
    "$stage/MakeIcon" "$stage/Tinymand.iconset"
    iconutil -c icns "$stage/Tinymand.iconset" -o "$app/Contents/Resources/Tinymand.icns"
fi
codesign -fs - "$app/Contents/Helpers/tinymand"
# Existing registrations can still invoke the previous helper path.
ln -s tinymand "$app/Contents/Helpers/taprow"
codesign -fs - --entitlements Resources/Widget/Widget.entitlements "$widget"
codesign -fs - "$app"
codesign --verify --strict --deep "$app"
if [[ -e "$out/Tinymand.app" ]]; then
    mv "$out/Tinymand.app" "$stage/previous.app"
fi
mv "$app" "$out/"
echo "Built $out/Tinymand.app"
