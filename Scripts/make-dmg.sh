#!/bin/sh
# Builds KineticWall and packs it into a DMG: dist/KineticWall-<version>.dmg
#
# The app is signed without a developer account. On a Mac that downloads it, macOS asks for permission once, see the README.
#
#   ./Scripts/make-dmg.sh
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
name=KineticWall
register=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

# Not inside the project: macOS adds data to files on the Desktop that makes the signature invalid. Not in the usual
# temporary folder either: that one belongs to a single user, and the DMG remembers the place where it was made.
work="$(mktemp -d /tmp/KineticWall.XXXXXX)"
# Not in /Volumes, where an earlier DMG may still be open.
volume="$work/volume"
clean_up() {
    if mount | grep -q " on [^ ]*$volume "; then diskutil eject force "$volume" >/dev/null || true; fi
    rm -rf "$work"
}
trap clean_up EXIT

# Without the entries for debuggers, because they contain the folders of the person who builds this. The names of
# functions stay in, so that crash reports can be read.
echo "Building ${name}. This takes about a minute…"
if ! xcodebuild build -project "$name.xcodeproj" -scheme "$name" -configuration Release \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$work/build" \
    DEPLOYMENT_POSTPROCESSING=YES STRIP_STYLE=debugging STRIP_SWIFT_SYMBOLS=NO >"$work/log.txt" 2>&1; then
    grep 'error:' "$work/log.txt" >&2 || tail -n 20 "$work/log.txt" >&2
    exit 1
fi
app="$work/build/Build/Products/Release/$name.app"
codesign --verify --deep --strict "$app"
# Every build registers its Lock Screen extension with macOS. This copy is about to disappear.
"$register" -u "$app" >/dev/null 2>&1 || true
version="$(defaults read "$app/Contents/Info" CFBundleShortVersionString)"

echo "Packing it…"
size=$(($(du -sm "$app" | cut -f1) + 20))
hdiutil create -quiet -size "${size}m" -fs HFS+ -volname "$name" "$work/draft.dmg"
hdiutil attach -quiet -nobrowse -noautoopen -mountpoint "$volume" "$work/draft.dmg"
ditto "$app" "$volume/$name.app"
ln -s /Applications "$volume/Applications"
xcrun swift Scripts/dmg-window.swift "$volume" "$name"
# The copy on the volume was registered as well.
"$register" -u "$volume/$name.app" >/dev/null 2>&1 || true
diskutil eject "$volume" >/dev/null
mkdir -p dist
rm -f "dist/$name-$version.dmg"
hdiutil convert -quiet "$work/draft.dmg" -format ULFO -o "dist/$name-$version.dmg"

# What counts is what comes out of the finished file.
hdiutil attach -quiet -nobrowse -noautoopen -readonly -mountpoint "$volume" "dist/$name-$version.dmg"
codesign --verify --deep --strict "$volume/$name.app"
[ "$(readlink "$volume/Applications")" = /Applications ]
found=0
grep -a -q -r -F "$HOME/" "$volume/$name.app" "$volume/.DS_Store" || found=$?
# 1 means that grep could read everything and found nothing.
if [ "$found" -ne 1 ]; then
    rm -f "dist/$name-$version.dmg"
    echo "The DMG would show the folders of the person who built it." >&2
    exit 1
fi
"$register" -u "$volume/$name.app" >/dev/null 2>&1 || true
diskutil eject "$volume" >/dev/null
echo "Done: dist/$name-$version.dmg"
shasum -a 256 "dist/$name-$version.dmg"
