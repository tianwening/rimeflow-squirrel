#!/bin/bash

set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd -P)"
test_root="$(mktemp -d "${TMPDIR:-/tmp}/rimeflow-coexistence-test.XXXXXX")"
xcrun --sdk macosx swiftc -target "$(uname -m)-apple-macos13.0" \
    "${root}/sources/InputMethodLaunchGuard.swift" \
    "${root}/tests/coexistence/main.swift" -o "${test_root}/verify-launch"
"${test_root}/verify-launch" "${test_root}"

# Run the installer in a fake console session with a fake application bundle.
export DSTROOT="${test_root}/input-methods"
export trace="${test_root}/calls"
app_dir="${DSTROOT}/RimeFlow.app/Contents/MacOS"
mkdir -p "${app_dir}"

cat > "${test_root}/stat" <<'EOF'
#!/bin/bash
echo test-user
EOF
cat > "${test_root}/id" <<'EOF'
#!/bin/bash
echo 0
EOF
cat > "${test_root}/sudo" <<'EOF'
#!/bin/bash
test "$1" = -u && test "$2" = test-user || exit 2
shift 2
exec "$@"
EOF
cat > "${test_root}/killall" <<'EOF'
#!/bin/bash
printf 'killall %s\n' "$*" >> "${trace}"
EOF
cat > "${app_dir}/RimeFlow" <<'EOF'
#!/bin/bash
printf '%s\n' "$1" >> "${trace}"
case "$1" in
    --is-input-source-enabled) exit "${already_enabled}" ;;
    *) exit 0 ;;
esac
EOF
chmod +x "${test_root}/stat" "${test_root}/id" "${test_root}/sudo" \
    "${test_root}/killall" "${app_dir}/RimeFlow"

sed -E -e 's/^app_name=.*/app_name=RimeFlow/' \
    -e "s@/usr/bin/(stat|id|sudo|killall) @\"${test_root}/\1\" @g" \
    "${root}/scripts/postinstall" > "${test_root}/postinstall"
printf '%s\n' --enable-input-source --quit --register-input-source > "${test_root}/expected"
for already_enabled in 0 1; do
    : > "${trace}"
    already_enabled="${already_enabled}" bash "${test_root}/postinstall"
    LC_ALL=C sort -u "${trace}" > "${test_root}/actual"
    diff -u "${test_root}/expected" "${test_root}/actual"
done
echo 'PASS: fresh install and upgrade issue only RimeFlow quit, register and enable commands'
