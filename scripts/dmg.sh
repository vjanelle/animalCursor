#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build

if [[ $# == 0 ]]; then
    xcodebuild -quiet -project AnimalCursor.xcodeproj -scheme AnimalCursor \
        -configuration Release -destination 'generic/platform=macOS' \
        -derivedDataPath .build/native CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
    app="$PWD/.build/native/Build/Products/Release/AnimalCursor.app"
else
    app="$1"
fi

stage=$(mktemp -d "$PWD/.build/dmg.XXXXXX")
trap 'rm -rf "$stage"' EXIT
ditto "$app" "$stage/AnimalCursor.app"
app="$stage/AnimalCursor.app"
codesign --verify --strict --deep "$app"
for arch in arm64 x86_64; do
    lipo "$app/Contents/MacOS/AnimalCursor" -verify_arch "$arch"
done
if [[ $# != 0 ]]; then
    # Check the exact copy that goes into the image. Never re-sign the Apple export.
    codesign --verify --strict --all-architectures -R='anchor apple generic and identifier "local.animalcursor.AnimalCursor" and certificate leaf[subject.OU] = "6VTHZTZF59" and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$app"
    test "$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")" = local.animalcursor.AnimalCursor
    test "$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")" = "${2:?Expected version required}"
    xcrun stapler validate "$app"
    spctl --assess --type execute --verbose=2 "$app"
fi

ln -s /Applications "$stage/Applications"
hdiutil create -ov -format UDZO -fs HFS+ -volname "Animal Cursor" -srcfolder "$stage" .build/AnimalCursor.dmg
cd .build
hdiutil verify AnimalCursor.dmg
shasum -a 256 AnimalCursor.dmg > AnimalCursor.dmg.sha256
shasum -a 256 -c AnimalCursor.dmg.sha256
