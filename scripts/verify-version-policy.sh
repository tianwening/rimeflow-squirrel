#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-version-policy-test.XXXXXX")"
binary="${test_root}/version-policy-test"
arch="$(uname -m)"

xcrun --sdk macosx swiftc \
    -target "${arch}-apple-macos13.0" \
    "${root}/sources/RimeFlowVersionPolicy.swift" \
    "${root}/tests/version-policy/main.swift" \
    -o "${binary}"

echo "version policy test root: ${test_root}"
"${binary}"
