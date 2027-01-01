#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$#" -ne 3 ]; then
  echo "usage: $0 <voice-helper> <input.wav> <model-dir>" >&2
  exit 2
fi

test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-voice-pipeline-test.XXXXXX")"
binary="${test_root}/voice-pipeline-test"
arch="$(uname -m)"

xcrun --sdk macosx swiftc \
    -target "${arch}-apple-macos13.0" \
    "${root}/sources/RimeFlowVoiceSupport.swift" \
    "${root}/sources/RimeFlowVoiceSignature.swift" \
    "${root}/sources/RimeFlowVoiceRuntime.swift" \
    "${root}/tests/voice-pipeline/main.swift" \
    -o "${binary}"

echo "voice pipeline test root: ${test_root}"
"${binary}" "$1" "$2" "$3"
