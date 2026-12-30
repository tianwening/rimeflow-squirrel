#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-theme-store-test.XXXXXX")"
mkdir -p "${test_root}/shared"
cp "${root}/data/squirrel-rimeflow.yaml" "${test_root}/shared/squirrel.yaml"

binary="${test_root}/theme-store-test"
arch="$(uname -m)"

xcrun --sdk macosx swiftc \
    -target "${arch}-apple-macos13.0" \
    "${root}/sources/RimeFlowTheme.swift" \
    "${root}/tests/theme-store/main.swift" \
    -o "${binary}"

echo "theme test root: ${test_root}"
"${binary}" "${test_root}"
