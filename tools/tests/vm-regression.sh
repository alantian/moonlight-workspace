#!/usr/bin/env bash
# Offline regression checks for the scheduled wrapper. No real SSH or downloads.
set -euo pipefail
tools="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/vm-check.XXXXXXXX")"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
mkdir -p tools/lib tools/e2e
cp "$tools/lib/common.sh" tools/lib/
cp "$tools/e2e/vm-regression.sh" tools/e2e/
export WS_LOCK_DIR="$PWD/locks" QT_VM_APPIMAGE="$PWD/image" E2E_ANDROID_APK="$PWD/apk"
touch image apk
unset ANDROID_VM_SSH DESKTOP_VM_SSH
# shellcheck disable=SC2016  # Must stay literal to detect accidental sourcing.
printf '%s\n' ANDROID_VM_SSH=android DESKTOP_VM_SSH=desktop 'unused=$(touch sourced)' >.env.local
cat >tools/e2e/run.sh <<'RUN'
#!/usr/bin/env bash
[[ "$DESKTOP_VM_SSH" = desktop && "$*" = "--test qt-desktop" ]] || exit 2
echo 'PASS  sunshine  qt-desktop  (1s)'
echo "$DESKTOP_RESULT  vibeshine  qt-desktop  (1s)"
exit "$DESKTOP_RC"
RUN
cat >tools/e2e/android-remote.sh <<'RUN'
#!/usr/bin/env bash
[[ "$ANDROID_VM_SSH" = android ]] || exit 2
touch ran-android
exit "$ANDROID_RC"
RUN
chmod +x tools/e2e/*.sh
check() {
    local rc=0
    rm -f ran-android
    DESKTOP_RESULT="$1" DESKTOP_RC="$2" ANDROID_RC="$3" tools/e2e/vm-regression.sh >out || rc=$?
    [[ "$rc" = "$4" && -f ran-android && ! -e sourced && ! -L "$WS_LOCK_DIR/e2e-gate" ]] || {
        cat out
        echo "unexpected wrapper result ($*): $rc" >&2
        exit 1
    }
}
check PASS 0 0 0
check SKIP 0 0 1
check PASS 2 0 1
check PASS 0 1 1
# Exercise the default release selection and verify that corrupt cache hits
# never reach a guest. SHA-256 below is the digest of the empty fixture.
unset QT_VM_APPIMAGE E2E_ANDROID_APK
mkdir bin
export PATH="$PWD/bin:$PATH"
cat >bin/curl <<'RUN'
#!/usr/bin/env bash
case "${!#}" in
    */releases/latest)
        name=Moonlight-x86_64.AppImage
        case "${!#}" in */moonlight-android/*) name=Moonlight-nonRoot-debug.apk ;; esac
        printf '{"tag_name":"v1.0-vibe.1","assets":[{"name":"%s","digest":"sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"}]}\n' "$name" ;;
    */releases/download/*)
        while [ "$1" != -o ]; do shift || exit 1; done
        touch "$2" ;;
    *) exit 2 ;;
esac
RUN
chmod +x bin/curl
check PASS 0 0 0
echo broken >build/e2e/releases/*AppImage
check PASS 0 0 1
echo "PASS VM regression wrapper"
