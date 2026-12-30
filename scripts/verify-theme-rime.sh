#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
arch="$(uname -m)"
app="${1:-${root}/build/${arch}/Build/Products/Release/RimeFlow.app}"
shared="${app}/Contents/SharedSupport"
frameworks="${app}/Contents/Frameworks"

if [[ ! -d "${shared}" || ! -f "${frameworks}/librime.1.dylib" ]]; then
  echo "RimeFlow.app is required; build it before running this check." >&2
  exit 1
fi

test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-theme-rime.XXXXXX")"
mkdir -p "${test_root}/default-user/logs" "${test_root}/default-staging"
mkdir -p "${test_root}/custom-user/themes" "${test_root}/custom-user/logs"
mkdir -p "${test_root}/custom-staging"
mkdir -p "${test_root}/corrupt-user/logs" "${test_root}/corrupt-staging"

binary="${test_root}/theme-rime-test"
xcrun clang \
  -I "${root}/librime/src" \
  "${root}/tests/theme-rime/main.c" \
  -L "${frameworks}" -lrime.1 \
  -Wl,-rpath,"${frameworks}" \
  -o "${binary}"

echo "theme rime test root: ${test_root}"
"${binary}" \
  "${shared}" "${test_root}/default-user" "${test_root}/default-staging" \
  rimeflow_ink_light rimeflow_ink_dark linear 7 \
  preset_color_schemes/rimeflow_native_light/hilited_candidate_back_color 0xFFFF7A00 \
  preset_color_schemes/rimeflow_native_dark/hilited_candidate_back_color 0xFFFF840A

cat > "${test_root}/custom-user/themes/verify_theme.yaml" <<'EOF'
name: 验证主题
light:
  name: 验证主题 · 浅色
  back_color: 0xFF112233
  hilited_candidate_back_color: 0xFF445566
  candidate_text_color: 0xFFDDEEFF
  hilited_candidate_text_color: 0xFFFFFFFF
dark:
  name: 验证主题 · 深色
  back_color: 0xFF010203
  hilited_candidate_back_color: 0xFF665544
  candidate_text_color: 0xFFEEEEEE
  hilited_candidate_text_color: 0xFF000000
EOF

cat > "${test_root}/custom-user/squirrel.custom.yaml" <<'EOF'
patch:
  style/color_scheme: rimeflow_user_verify_light
  style/color_scheme_dark: rimeflow_user_verify_dark
  style/candidate_list_layout: stacked
  preset_color_schemes/rimeflow_user_verify_light:
    __include: themes/verify_theme.yaml:/light
  preset_color_schemes/rimeflow_user_verify_dark:
    __include: themes/verify_theme.yaml:/dark
EOF

cat > "${test_root}/custom-user/default.custom.yaml" <<'EOF'
patch:
  menu/page_size: 9
EOF

"${binary}" \
  "${shared}" "${test_root}/custom-user" "${test_root}/custom-staging" \
  rimeflow_user_verify_light rimeflow_user_verify_dark stacked 9 \
  preset_color_schemes/rimeflow_user_verify_light/back_color 0xFF112233 \
  preset_color_schemes/rimeflow_user_verify_dark/back_color 0xFF010203

cat > "${test_root}/corrupt-user/squirrel.custom.yaml" <<'EOF'
patch: [unterminated
EOF

"${binary}" \
  "${shared}" "${test_root}/corrupt-user" "${test_root}/corrupt-staging" \
  rimeflow_ink_light rimeflow_ink_dark linear 7 \
  preset_color_schemes/rimeflow_native_light/hilited_candidate_back_color 0xFFFF7A00

echo "ALL RIME THEME CHECKS PASSED"
