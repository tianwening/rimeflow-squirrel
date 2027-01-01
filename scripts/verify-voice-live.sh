#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$#" -gt 1 ]; then
  echo "usage: $0 [input.wav]" >&2
  exit 2
fi

test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-voice-live-test.XXXXXX")"
binary="${test_root}/voice-live-test"
arch="$(uname -m)"

xcrun --sdk macosx swiftc \
    -target "${arch}-apple-macos13.0" \
    "${root}/sources/RimeFlowVoiceSupport.swift" \
    "${root}/sources/RimeFlowVoiceSignature.swift" \
    "${root}/sources/RimeFlowVoicePackageManager.swift" \
    "${root}/sources/RimeFlowVoiceRuntime.swift" \
    "${root}/tests/voice-live/main.swift" \
    -o "${binary}"

echo "voice live test root: ${test_root}"
"${binary}" "$@"
