#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
export CLANG_MODULE_CACHE_PATH="$PWD/.build/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
mkdir -p "$CLANG_MODULE_CACHE_PATH"

swift build -c release "$@"
bin=$(swift build -c release --show-bin-path "$@")
app="$PWD/AnimalCursor.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
"$bin/ArtPreview" "$PWD/.build"
install -m 644 .build/AnimalCursor.icns "$app/Contents/Resources/AnimalCursor.icns"
install -m 755 "$bin/AnimalCursor" "$app/Contents/MacOS/AnimalCursor"
install -m 644 Resources/Info.plist "$app/Contents/Info.plist"
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
echo "Built $app"
