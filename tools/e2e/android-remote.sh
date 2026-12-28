#!/usr/bin/env bash
# Run the standard Android stream checks on a Linux Docker/KVM guest.
# ANDROID_VM_SSH=user@host [E2E_ANDROID_APK=...] tools/e2e/android-remote.sh
set -euo pipefail
# shellcheck source=../lib/common.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../lib/common.sh"
: "${ANDROID_VM_SSH:?set ANDROID_VM_SSH to the Android runner SSH destination}"
apk="${E2E_ANDROID_APK:-$WS_ROOT/mine/moonlight-android/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk}"
[ -s "$apk" ] || die "missing debug APK: $apk"
remote() { ssh -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=15 -- "$ANDROID_VM_SSH" "$@"; }

umask 077
mkdir -p "$WS_ROOT/build/e2e"
out="$(mktemp -d "$WS_ROOT/build/e2e/android-remote.XXXXXXXX")"
echo "Android runner artifacts: $out"
dir="$(remote 'mktemp -d /tmp/moonlight-android.XXXXXXXX')"
[[ "$dir" =~ ^/tmp/moonlight-android\.[a-zA-Z0-9]{8}$ ]] || die "unexpected temporary directory"
trap 'remote "rm -rf -- $dir" || echo "Unable to remove remote $dir" >&2' EXIT
# Transfer only the harness, common-c (with submodules), and the selected APK.
# No workspace settings, .git directories, cached keys or previous results.
(
    cd "$WS_ROOT"
    git ls-files -z tools/lib/common.sh tools/e2e | tar -czf - --null -T -
) | remote "tar xzf - -C $dir"
git -C "$WS_ROOT/mine/moonlight-common-c" ls-files -z --recurse-submodules |
    tar -C "$WS_ROOT/mine/moonlight-common-c" -czf - --null -T - |
    remote "mkdir -p $dir/mine/moonlight-common-c && tar xzf - -C $dir/mine/moonlight-common-c"
remote "cat >$dir/app.apk" <"$apk"

rc=0
remote "cd $dir && bash -s" <<'RUN' 2>&1 | tee "$out/run.log" || rc=$?
set -eo pipefail
if [ -f "$HOME/Android/env.sh" ]; then . "$HOME/Android/env.sh"; fi
export CONTAINER_ENGINE=docker E2E_ANDROID_APK="$PWD/app.apk"
exec 9>"$HOME/.moonlight-android.lock"
flock -w 600 9 || { echo "Android runner busy" >&2; exit 1; }
sha256sum app.apk
# Docker owns the client build and pairing keys. Reclaim only this run's
# private output tree for cleanup after the harness has stopped containers.
reclaim() {
    if [ -f build/e2e/runs/*/image-sunshine ]; then
        docker run --rm --user 0 --network none --entrypoint chown -v "$PWD/build:/out" \
            "$(cat build/e2e/runs/*/image-sunshine)" -Rh "$(id -u):$(id -g)" /out
    fi
}
trap reclaim EXIT
tools/e2e/run.sh -j1 --test android-headless
RUN
remote "cd $dir && tar czf - --exclude=client-build --exclude=state-client build/e2e/runs" |
    tar xzf - -C "$out"
[ "$rc" = 0 ] || exit "$rc"
for kind in sunshine vibeshine; do
    grep -E "^PASS  $kind  android-headless " "$out"/build/e2e/runs/*/"$kind"/android-headless/.status >/dev/null \
        || die "Android $kind stream did not pass"
done
