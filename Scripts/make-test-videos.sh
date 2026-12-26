#!/bin/sh
# Writes two numbered 4K HEVC clips to TestMedia/, for checking loops by eye.
set -eu
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
tool="$(mktemp -d)/make-test-videos"
trap 'rm -rf "$(dirname "$tool")"' EXIT
xcrun swiftc -O -swift-version 6 -target arm64-apple-macos26.0 \
    KineticWallTests/Support/TestVideo.swift Scripts/make-test-videos/main.swift -o "$tool"
"$tool" TestMedia
