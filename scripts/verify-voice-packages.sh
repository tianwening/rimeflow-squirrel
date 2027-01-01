#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-voice-packages-test.XXXXXX")"
binary="${test_root}/voice-packages-test"
arch="$(uname -m)"

xcrun --sdk macosx swiftc \
    -target "${arch}-apple-macos13.0" \
    "${root}/sources/RimeFlowVoiceSupport.swift" \
    "${root}/sources/RimeFlowVoiceSignature.swift" \
    "${root}/sources/RimeFlowVoicePackageManager.swift" \
    "${root}/tests/voice-packages/main.swift" \
    -o "${binary}"

echo "voice packages test root: ${test_root}"
"${binary}"
