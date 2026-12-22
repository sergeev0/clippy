#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
# Stage outside synced folders so Finder metadata does not interfere with signing.
stage="$(mktemp -d "${TMPDIR:-/tmp}/clippy-build.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/Clippy Voice.app"
contents="$app/Contents"
arch="${1:-$(uname -m)}"
if [[ "$arch" = x64 ]]; then arch=x86_64; fi
case "$arch" in arm64|x86_64) ;; *) echo "Unsupported Mac architecture: $arch" >&2; exit 1 ;; esac
export CLANG_MODULE_CACHE_PATH="$PWD/out/cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH" "$contents/MacOS" "$contents/Resources"
swiftc -swift-version 5 -target "$arch-apple-macosx14.0" -O -whole-module-optimization \
    src/voice-macos/*.swift -o "$contents/MacOS/ClippyVoice"
cp -X src/voice-macos/Info.plist "$contents/"
cp -X assets/icon.icns LICENSE.md src/renderer/images/animations/RestPose.png "$contents/Resources/"
plutil -lint "$contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto --norsrc "$app" "$PWD/out/Clippy Voice.app"
codesign --verify "$PWD/out/Clippy Voice.app"
printf 'Built %s\n' "$PWD/out/Clippy Voice.app"
