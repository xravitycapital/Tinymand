#!/bin/bash
# Render interface previews with synthetic data. Never opens the user's library.
# Usage: Scripts/preview.sh <output folder> [zh-Hans|en ...]
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
out="${1:?Usage: Scripts/preview.sh <output folder> [zh-Hans|en ...]}"; shift
mkdir -p "$out"; out="$(cd "$out" && pwd)"
[[ $# -gt 0 ]] || set -- zh-Hans en
work="${TINYMAND_BUILD:-$root/.build}/preview"
mkdir -p "$work/Sources/Preview"
rm -f "$work/Sources/Preview/"*.swift
ln -sfn "$root/Sources/HubCore" "$work/Sources/HubCore"
cp Sources/Tinymand/*.swift Sources/TinymandWidget/KeysView.swift Scripts/Preview.swift "$work/Sources/Preview/"
sed -i '' '/^@main$/d' "$work/Sources/Preview/Application.swift"
cat > "$work/Package.swift" <<'P'
// swift-tools-version: 5.10
import PackageDescription
let package = Package(name:"Preview",platforms:[.macOS("15.0")],targets:[
    .target(name:"HubCore"),.executableTarget(name:"Preview",dependencies:["HubCore"],swiftSettings:[.define("TINYMAND_PREVIEW")])])
P
swift build --package-path "$work" --product Preview
bin="$(swift build --package-path "$work" --show-bin-path)"
app="$work/Preview.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources"
cp "$bin/Preview" "$app/MacOS/"
rm -rf "$app/Resources/Localization"; cp -R Resources/Localization "$app/Resources/"
cat > "$app/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>xyz.xravity.taprow.preview</string>
<key>CFBundleExecutable</key><string>Preview</string><key>LSUIElement</key><true/></dict></plist>
P
pids=()
for lang in "$@"; do "$app/MacOS/Preview" "$out" -uiLanguage "$lang" & pids+=($!); done
for pid in "${pids[@]}"; do wait "$pid"; done
echo "Rendered to $out"
