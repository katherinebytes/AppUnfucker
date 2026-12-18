#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mkdir -p build
export CLANG_MODULE_CACHE_PATH="$PWD/build/modules"
work=$(mktemp -d "${TMPDIR:-/tmp}/appunfucker.XXXXXX")
app="$work/App Unfucker.app"
bin="$app/Contents/MacOS/AppUnfucker"
zip=AppUnfucker-macOS-Universal.zip
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/AppUnfucker.iconset"
cp Resources/Info.plist "$app/Contents/"
plutil -lint "$app/Contents/Info.plist"
xcrun swift Scripts/icon.swift "$work/AppUnfucker.iconset"
iconutil --convert icns "$work/AppUnfucker.iconset" -o "$app/Contents/Resources/AppUnfucker.icns"
for arch in arm64 x86_64; do
    xcrun swiftc -O -whole-module-optimization -target "$arch-apple-macosx13.0" Sources/*.swift -o "$work/$arch"
done
xcrun lipo -create "$work/arm64" "$work/x86_64" -output "$bin"
arches=$(xcrun lipo -archs "$bin")
[[ " $arches " == *" arm64 "* && " $arches " == *" x86_64 "* ]] || exit 1
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent --norsrc "$app" "$work/$zip"
ditto -x -k "$work/$zip" "$work/check"
codesign --verify --deep --strict "$work/check/App Unfucker.app"
if [[ -e "build/App Unfucker.app" ]]; then mv "build/App Unfucker.app" "$work/previous.app"; fi
mv "$app" build/
mv "$work/$zip" build/
(cd build && shasum -a 256 "$zip" > SHA256SUMS && cat SHA256SUMS)
