#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-dictionary-store-test.XXXXXX")"
cleanup() {
  if [[ -n "${test_root}" && "${test_root}" == "${TMPDIR:-/tmp}"/rimeflow-dictionary-store-test.* ]]; then
    rm -rf "${test_root}"
  fi
}
trap cleanup EXIT

shared="${test_root}/shared"
mkdir -p "${shared}/rimeflow"
cp "${root}/../../resources/rime-ice/dictionaries.json" "${shared}/rimeflow/dictionaries.json"
cp "${root}/../../build/resources/rime-ice/rime_ice.dict.yaml" "${shared}/rime_ice.dict.yaml"
mkdir -p "${shared}/cn_dicts"
for name in 8105 base others 41448 ext tencent; do
  : > "${shared}/cn_dicts/${name}.dict.yaml"
done
cp -R "${root}/../../build/resources/rime-ice/rimeflow_extensions" "${shared}/rimeflow_extensions"

binary="${test_root}/dictionary-store-test"
swiftc \
  -O \
  -framework Foundation \
  "${root}/sources/RimeFlowDictionary.swift" \
  "${root}/tests/dictionary-store/main.swift" \
  -o "${binary}"
"${binary}" "${test_root}"
