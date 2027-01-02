#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-voice-core-test.XXXXXX")"
binary="${test_root}/voice-core-test"
arch="$(uname -m)"

xcrun --sdk macosx swiftc \
    -target "${arch}-apple-macos13.0" \
    "${root}/sources/RimeFlowVoiceSupport.swift" \
    "${root}/sources/RimeFlowVoiceFFIProvider.swift" \
    "${root}/sources/RimeFlowVoiceSignature.swift" \
    "${root}/sources/RimeFlowVoicePackageManager.swift" \
    "${root}/tests/voice-core/main.swift" \
    -o "${binary}"

echo "voice core test root: ${test_root}"
"${binary}" "$@"
