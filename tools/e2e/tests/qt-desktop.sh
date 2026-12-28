# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: explicit
# shared-host: no
# groups: desktop
# client: qt
# timeout: 300
# desc: release AppImage in a real Linux X11 desktop session via SSH (explicit --test only)
. "$E2E_DIR/tests/qt-headless.sh"

desktop_ssh() {
    ssh -T -o BatchMode=yes -o ConnectTimeout=10 -o ServerAliveInterval=10 -o ServerAliveCountMax=3 -- "$DESKTOP_VM_SSH" "$@"
}

desktop_cleanup() {
    if [ -n "${E2E_PUBLISHED_HOST:-}" ]; then e2e_host_stop "$E2E_PUBLISHED_HOST"; fi
    if [[ "${DESKTOP_JOB:-}" =~ ^/tmp/moonlight-e2e\.[a-zA-Z0-9]{8}$ ]]; then
        desktop_ssh "rm -rf -- '$DESKTOP_JOB'" </dev/null || true
    fi
}

e2e_test() {
    local addr pin pid rc=0 log="$E2E_ART/qt-stream.log"
    [ -n "${DESKTOP_VM_SSH:-}" ] || e2e_skip "set DESKTOP_VM_SSH to the graphical test account"
    [ -s "${QT_VM_APPIMAGE:-}" ] || e2e_skip "set QT_VM_APPIMAGE to a trusted Moonlight AppImage"
    # shellcheck disable=SC2016  # SSH_CONNECTION belongs to the guest.
    addr="$(desktop_ssh 'echo "${SSH_CONNECTION%% *}"' </dev/null)" || exit 1
    DESKTOP_JOB="$(desktop_ssh 'mktemp -d /tmp/moonlight-e2e.XXXXXXXX' </dev/null)" || exit 1
    [[ "$DESKTOP_JOB" =~ ^/tmp/moonlight-e2e\.[a-zA-Z0-9]{8}$ ]] || exit 1
    trap desktop_cleanup EXIT
    desktop_ssh "cat >'$DESKTOP_JOB/app'" <"$QT_VM_APPIMAGE" || exit 1
    e2e_publish_host "$addr" || exit 1
    e2e_pair "$E2E_PUBLISHED_HOST" || exit 1
    pin="$(printf '%04d' $(( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 10000 )))"
    desktop_ssh "timeout -k 5 180 bash -s -- '$DESKTOP_JOB' '$addr:$E2E_HOST_PORT' '$pin'" \
        <"$E2E_DIR/lib/desktop-session.sh" >"$log" 2>"$E2E_ART/desktop.log" &
    pid=$!
    e2e_expect "desktop pairing PIN accepted" e2e_web_pin "$E2E_PUBLISHED_HOST" "$pin" qt-desktop $((E2E_HOST_PORT + 1))
    wait "$pid" || rc=$?
    e2e_expect_int "desktop pair/list/stream/quit" "$rc" -eq 0
    qt_stream_checks "$log" yes
    e2e_expect "host reports no running app" test "$(qt_host_currentgame "$E2E_PUBLISHED_HOST")" = 0
    e2e_done
}
