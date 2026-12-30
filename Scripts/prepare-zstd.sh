#!/bin/bash
# Optional for a local build, required for a distribution with compressed history support.
set -euo pipefail
cd "$(dirname "$0")/.."
version=1.5.7
prefix="${TINYMAND_ZSTD_PREFIX:-$PWD/.build/zstd-macos15}"
mkdir -p "$prefix/lib" "$prefix/include"
work=$(mktemp -d "$prefix/source.XXXXXX")
archive="zstd-$version.tar.gz"
if [[ -n "${TINYMAND_ZSTD_ARCHIVE:-}" ]]; then
    cp "$TINYMAND_ZSTD_ARCHIVE" "$work/$archive"
else
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --max-time 120 \
        "https://github.com/facebook/zstd/releases/download/v$version/$archive" -o "$work/$archive"
fi
echo "eb33e51f49a15e023950cd7825ca74a4a2b43db8354825ac24fc1b7ee09e6fa3  $work/$archive" | shasum -a 256 -c -
tar -xzf "$work/$archive" -C "$work"
src="$work/zstd-$version"
cmp "$src/LICENSE" Resources/Zstandard-LICENSE.txt
MACOSX_DEPLOYMENT_TARGET=15.0 make -C "$src/lib" -j4 libzstd.a \
    ZSTD_LIB_COMPRESSION=0 ZSTD_LEGACY_SUPPORT=0 ZSTD_MULTITHREAD=0 \
    CFLAGS="-O2 -fvisibility=hidden -mmacosx-version-min=15.0"
cp "$src/lib/libzstd.a" "$prefix/lib/"
cp "$src/lib/zstd.h" "$src/lib/zstd_errors.h" "$prefix/include/"
