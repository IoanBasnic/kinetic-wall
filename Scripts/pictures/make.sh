#!/bin/sh
# Makes all pictures of the README again and puts them into docs/pictures. Needs Xcode, Google Chrome and Node 22.
#
#   ./Scripts/pictures/make.sh
#
# While working on them, keep the results of each step and repeat only one: landscapes, interface or scenes.
#
#   WORK=/tmp/pictures ./Scripts/pictures/make.sh scenes
set -eu
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
tools=Scripts/pictures
if [ -n "${WORK:-}" ]; then work="$WORK"; mkdir -p "$work"; else work="$(mktemp -d /tmp/KineticWallPictures.XXXXXX)"; trap 'rm -rf "$work"' EXIT; fi

landscapes() {
    echo "Drawing the landscapes…"
    node "$tools/landscapes.mjs" "$work"
}

# Compiles the views of the app together with a small program that photographs them.
interface() {
    echo "Photographing the interface…"
    # The program must not open anything on the Desktop. Otherwise macOS asks whether it may.
    cp "$tools/wallpapers.json" docs/icon.png "$work/"
    build="$work/build"; app="$work/Pictures.app"; views="$build/libKineticWall.a"
    set -- -swift-version 6 -target arm64-apple-macos26.0 -default-isolation MainActor -enable-upcoming-feature NonisolatedNonsendingByDefault \
        -enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature MemberImportVisibility -D DEBUG
    # Not again if nothing has changed since the last time.
    if [ ! -f "$views" ] || [ -n "$(find KineticWall LockScreenExtension -name '*.swift' -newer "$views")" ]; then
        rm -rf "$build"; mkdir -p "$build/app"
        find KineticWall LockScreenExtension -name '*.swift' ! -name LockScreenExtension.swift -exec cp {} "$build/app/" \;
        # The program below is the one that starts, and not the app.
        sed -i '' '/^@main$/d' "$build/app/KineticWallApp.swift"
        xcrun swiftc "$@" -enable-testing -parse-as-library -module-name KineticWall -emit-module -emit-module-path "$build/KineticWall.swiftmodule" \
            -emit-library -static -o "$views" "$build"/app/*.swift 2>"$build/log.txt" || { grep 'error:' "$build/log.txt" >&2; exit 1; }
    fi
    rm -rf "$app"; mkdir -p "$app/Contents/MacOS"; cp "$tools/interface.swift" "$build/main.swift"
    xcrun swiftc "$@" -I "$build" -L "$build" -lKineticWall -o "$app/Contents/MacOS/Pictures" "$build/main.swift" 2>"$build/log.txt" || { grep 'error:' "$build/log.txt" >&2; exit 1; }
    cat >"$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleIdentifier</key><string>test.kineticwall.pictures</string>
<key>CFBundleExecutable</key><string>Pictures</string><key>CFBundleName</key><string>KineticWall</string><key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>NSPrincipalClass</key><string>NSApplication</string><key>NSHighResolutionCapable</key><true/></dict></plist>
PLIST
    codesign --force --sign - "$app" 2>/dev/null
    rm -f "$work/interface.txt"
    # In the background, and in English, whatever language this Mac speaks.
    open -g -n -W --stderr "$work/interface.txt" "$app" --args "$work" "$work/icon.png" -ApplePersistenceIgnoreState YES -AppleLocale en_US -AppleLanguages '(en)' || true
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$app" >/dev/null 2>&1 || true
    if grep '^interface: ' "$work/interface.txt" >&2; then exit 1; fi
    taken="$(grep -c ' × ' "$work/interface.txt" || true)"
    if [ "$taken" -eq 0 ]; then echo "interface: it has ended without a picture" >&2; exit 1; fi
    echo "$taken pictures of the interface"
}

scenes() {
    echo "Putting the scenes together…"
    node "$tools/scenes.mjs" "$work" docs/pictures "$@"
}

case "${1:-all}" in
all) landscapes; interface; scenes ;;
landscapes | interface) "$1" ;;
scenes) shift; scenes "$@" ;;
*) sed -n '2,9p' "$0" >&2; exit 1 ;;
esac
