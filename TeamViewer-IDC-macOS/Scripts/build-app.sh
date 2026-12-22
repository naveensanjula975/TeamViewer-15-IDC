#!/bin/zsh
# Build the local Finder app with Apple's Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

out="$PWD/.build/local-app"
app="$PWD/dist/IDC.app"
sdk=$(xcrun --sdk macosx --show-sdk-path)
mkdir -p "$out/modules"

for arch in arm64 x86_64; do
    tmp="$out/$arch"
    mkdir -p "$tmp"
    flags=(-O -swift-version 6 -target "${arch}-apple-macosx13.0" -sdk "$sdk"
           -module-cache-path "$out/modules" -I "$tmp" -parse-as-library)
    echo "Building IDC for $arch"
    for target in IDCChecks IDCUI; do
        swiftc "${flags[@]}" -module-name "$target" -whole-module-optimization \
            -emit-module -emit-module-path "$tmp/$target.swiftmodule" \
            -emit-object -o "$tmp/$target.o" Sources/$target/*.swift
    done
    swiftc "${flags[@]}" -module-name IDC -o "$tmp/IDC" \
        "$tmp/IDCChecks.o" "$tmp/IDCUI.o" Sources/IDC/*.swift
done

mkdir -p "$app/Contents/MacOS"
plutil -lint Support/Info.plist
cp Support/Info.plist "$app/Contents/Info.plist"
lipo -create "$out/arm64/IDC" "$out/x86_64/IDC" -output "$app/Contents/MacOS/IDC"
architectures=" $(lipo -archs "$app/Contents/MacOS/IDC") "
if [[ "$architectures" != *" arm64 "* || "$architectures" != *" x86_64 "* ]]; then
    echo "Both arm64 and x86_64 are required for this build." >&2
    exit 1
fi
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"
echo "Built $app"
