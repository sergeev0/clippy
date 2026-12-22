#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/out/cache"
mkdir -p "$CLANG_MODULE_CACHE_PATH"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" \
    src/voice-macos/{Codex,Speech}.swift test/VoiceTests.swift -o out/voice-tests
OPENAI_API_KEY=test-only CODEX_API_KEY=test-only ./out/voice-tests
