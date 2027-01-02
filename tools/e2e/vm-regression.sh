#!/usr/bin/env bash
# Both guests, both hosts. Missing results, skips and infrastructure errors fail the run.
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/common.sh"
cd "$WS_ROOT"
umask 077
vm_target() {
    if [ -f .env.local ]; then
        sed -n "s/^$1=//p" .env.local | tail -1 | sed -e 's/^["'\'']//; s/["'\'']$//'
    fi
}
export ANDROID_VM_SSH="${ANDROID_VM_SSH-$(vm_target ANDROID_VM_SSH)}"
export DESKTOP_VM_SSH="${DESKTOP_VM_SSH-$(vm_target DESKTOP_VM_SSH)}"
: "${ANDROID_VM_SSH:?set ANDROID_VM_SSH in environment or .env.local}"
: "${DESKTOP_VM_SSH:?set DESKTOP_VM_SSH in environment or .env.local}"
mkdir -p build/e2e/releases
out="$(mktemp -d "$WS_ROOT/build/e2e/regression.XXXXXXXX")"
echo "Regression logs: $out"
machine_lock e2e-gate "${E2E_GATE_LOCK_WAIT:-3600}"
trap 'machine_unlock e2e-gate' EXIT

# Only published fork assets. Check the digest on every run, including cache hits.
checksum() {
    if have sha256sum; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}
# Shared devboxes can exhaust the anonymous GitHub API quota. Keep the same
# release endpoint and digest checks when an authenticated CLI is available.
release_metadata() {
    local endpoint="repos/alantian/$1/releases/latest" metadata
    if metadata="$(curl -fsSL --retry 2 --max-time 45 "https://api.github.com/$endpoint")"; then
        printf '%s\n' "$metadata"
    elif have gh; then
        echo "Public release lookup failed, retrying with gh" >&2
        gh api --hostname github.com "$endpoint"
    else
        return 1
    fi
}
release_asset() {
    local repo="$1" suffix="$2" row tag name digest file
    row="$(release_metadata "$repo" |
        jq -er --arg suffix "$suffix" '.tag_name as $tag |
            [.assets[] | select(.name | endswith($suffix))] |
            if length == 1 then [$tag, .[0].name, .[0].digest] | @tsv else error("expected one asset") end')" || return 1
    IFS=$'\t' read -r tag name digest <<<"$row"
    [[ "$tag" =~ ^v[0-9.]+-vibe\.[0-9]+$ && "$name" =~ ^[a-zA-Z0-9._-]+$ && "$digest" =~ ^sha256:[0-9a-f]{64}$ ]] || return 1
    file="$WS_ROOT/build/e2e/releases/${digest#sha256:}-$name"
    echo "$repo $tag $name $digest" >&2
    if [ ! -f "$file" ]; then
        curl -fsSL --retry 2 --max-time 240 -o "$out/$name" "https://github.com/alantian/$repo/releases/download/$tag/$name" || return 1
        printf '%s  %s\n' "${digest#sha256:}" "$out/$name" | checksum -c - >&2 || return 1
        mv "$out/$name" "$file" || return 1
    fi
    printf '%s  %s\n' "${digest#sha256:}" "$file" | checksum -c - >&2 || return 1
    echo "$file"
}

desktop() {
    if [ -z "${QT_VM_APPIMAGE:-}" ]; then
        QT_VM_APPIMAGE="$(release_asset moonlight-qt -x86_64.AppImage)" || return 1
    fi
    export QT_VM_APPIMAGE
    checksum "$QT_VM_APPIMAGE" || return 1
    tools/e2e/run.sh --test qt-desktop | tee "$out/desktop.results" || return 1
    for kind in sunshine vibeshine; do
        grep -E "^PASS  $kind  qt-desktop " "$out/desktop.results" >/dev/null || return 1
    done
}
android() {
    if [ -z "${E2E_ANDROID_APK:-}" ]; then
        E2E_ANDROID_APK="$(release_asset moonlight-android -nonRoot-debug.apk)" || return 1
    fi
    export E2E_ANDROID_APK
    tools/e2e/android-remote.sh
}

rc=0
if desktop 2>&1 | tee "$out/desktop.log"; then
    echo "PASS desktop" >"$out/summary"
else
    echo "FAIL desktop" >"$out/summary"
    rc=1
fi
if android 2>&1 | tee "$out/android.log"; then
    echo "PASS android" >>"$out/summary"
else
    echo "FAIL android" >>"$out/summary"
    rc=1
fi
cat "$out/summary"
exit "$rc"
