#!/bin/bash
# Build a local drag-to-install disk image. No upload without --notarize.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:---local}"
case "$mode" in
  --local) ;;
  --sign|--notarize) : "${TINYMAND_SIGN_ID:?Set the Developer ID Application certificate hash}" ;;
  *) echo "Usage: Scripts/distribute.sh [--local|--sign|--notarize] [output-directory]" >&2; exit 2 ;;
esac
if [[ "$mode" == --notarize ]]; then
    export TINYMAND_ZSTD_PREFIX="${TINYMAND_ZSTD_PREFIX:-$PWD/.build/zstd-macos15}"
    [[ -f "$TINYMAND_ZSTD_PREFIX/lib/libzstd.a" && -f "$TINYMAND_ZSTD_PREFIX/include/zstd.h" ]] || { echo "Run Scripts/prepare-zstd.sh before distributing."; exit 2; }
    : "${TINYMAND_NOTARY_PROFILE:?Set a notarytool keychain profile name}"
fi
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
arch=$(uname -m)
out="${2:-$PWD/dist/$version}"
mkdir -p "$out"
out=$(cd "$out" && pwd)
dmg="$out/Tinymand-$version-$arch.dmg"
[[ ! -e "$dmg" && ! -e "$out/Tinymand.app" ]] || { echo "Choose an empty destination." >&2; exit 2; }
scratch="${TINYMAND_BUILD:-$PWD/.build}"
mkdir -p "$scratch"
stage=$(mktemp -d "$scratch/installer.XXXXXX")
folder="$stage/disk"
CONFIGURATION=release Scripts/package.sh "$folder"
app="$folder/Tinymand.app"
widget="$app/Contents/PlugIns/TinymandWidget.appex"
helper="$app/Contents/Helpers/tinymand"
for bundle in "$app" "$widget"; do
    [[ $(plutil -extract CFBundleShortVersionString raw "$bundle/Contents/Info.plist") == "$version" ]]
    [[ $(plutil -extract CFBundleVersion raw "$bundle/Contents/Info.plist") == "$(plutil -extract CFBundleVersion raw Resources/Info.plist)" ]]
done
if [[ "$mode" != --local ]]; then
    identity="$TINYMAND_SIGN_ID"
    [[ "$identity" =~ ^[A-Fa-f0-9]{40}$ ]]
    security find-identity -v -p codesigning | grep -F "$identity" | grep -F 'Developer ID Application:' >/dev/null
    codesign --force --timestamp --options runtime --sign "$identity" --entitlements Resources/Widget/Widget.entitlements "$widget"
    for part in "$helper" "$app"; do
        codesign --force --timestamp --options runtime --sign "$identity" "$part"
    done
    for part in "$helper" "$widget" "$app"; do
        codesign -dvvv "$part" 2>&1 | awk '/^Authority=Developer ID Application:/{a=1} /flags=.*runtime/{b=1} /^Timestamp=/{c=1} END{if(!a || !b || !c)exit 1}'
    done
fi
codesign --verify --deep --strict "$app"
ln -s /Applications "$folder/Applications"
cat > "$folder/安装说明 - Read Me.txt" <<'TXT'
小令 Tinymand
1. 先在菜单栏退出旧版小令，保留原资料库。
2. 将 Tinymand 拖入 Applications（应用程序），弹出磁盘映像。
3. 从应用程序打开小令，点菜单栏的星芒。首次使用可以选一个项目文件夹。
安装或升级前请保存工作。不要同时启动两个版本，不要关闭系统安全保护。

Tinymand. Tiny commands, one tap.
Save your work and quit the previous version. Drag Tinymand into Applications,
eject the disk image and open the app from Applications. Click the star in
the menu bar. Keep macOS security protections enabled.
TXT
hdiutil create -quiet -fs HFS+ -format UDZO -volname "Tinymand $version" -srcfolder "$folder" "$dmg"
if [[ "$mode" != --local ]]; then
    codesign --timestamp --sign "$identity" "$dmg"
    codesign --verify --strict "$dmg"
fi
ditto "$app" "$out/Tinymand.app"
if [[ "$mode" == --notarize ]]; then
    # Keep the submission ID even if waiting is interrupted. Never resubmit on timeout.
    xcrun notarytool submit "$dmg" --keychain-profile "$TINYMAND_NOTARY_PROFILE" --output-format json > "$out/submission.json"
    id=$(plutil -extract id raw "$out/submission.json")
    echo "Apple submission $id"
    xcrun notarytool wait "$id" --keychain-profile "$TINYMAND_NOTARY_PROFILE" --timeout 30m --output-format json > "$out/decision.json"
    [[ $(plutil -extract status raw "$out/decision.json") == Accepted ]] || { echo "Notarization not accepted. Inspect the receipt." >&2; exit 1; }
    for part in "$dmg" "$out/Tinymand.app"; do
        xcrun stapler staple "$part"
        xcrun stapler validate "$part"
    done
    spctl --assess --type open --context context:primary-signature "$dmg"
    spctl --assess --type execute "$out/Tinymand.app"
    echo "Apple notarization and Gatekeeper checks passed."
else
    echo "No notarization requested. For local evaluation only."
fi
hdiutil verify -quiet "$dmg"
codesign --verify --deep --strict "$out/Tinymand.app"
(cd "$out" && shasum -a 256 "$(basename "$dmg")" > SHA256.txt)
echo "Built $dmg"
