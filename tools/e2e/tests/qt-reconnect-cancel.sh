# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# shared-host: no
# groups: timing
# client: qt
# desc: the real moonlight-qt with --auto-reconnect: (1) a 12 s network outage ends the connection, Qt must /resume it and stream again; (2) a second, lasting outage: while the reconnect loop waits on the unreachable host, SIGTERM must cancel it promptly and Qt must exit 0 without an error (backlog qt-reconnect-cancel-keys). SKIP without a Qt build
#
# Qt's own reconnect loop (Session::tryReconnect) is not covered by e2e-stream, which has none. Part 1
# covers the accept path (ReconnectState Attempt -> Inactive): the outage lasts past common-c's ~10 s
# termination, Qt logs "Connection interrupted (error -1)", the network returns, a /resume attempt
# must succeed ("Reconnected") and later heartbeats must decode frames again. Part 2: the network
# goes away for good; once a reconnect attempt is running, SIGTERM (Session::interrupt(): SDL_QUIT,
# what a window close does) must cancel it: "Reconnect ended: user cancelled", no "Error code:", exit 0
# within 3 s (ReconnectBudget ends the pending /resume within ~25 ms; before it, a cancel waited for
# the request to fail, up to its 5 s connect timeout).
# Logs: $E2E_ART/qt-{version,pair,stream}.log.

. "$E2E_DIR/tests/qt-headless.sh"

e2e_test() {
    local h pid rc n log t0 t1 gone hb
    qt_container_start
    h="$(e2e_host_start "$E2E_HOST")" || { e2e_expect "dedicated host started" false; e2e_done; }
    e2e_expect "harness client paired with the dedicated host (for its serverinfo)" e2e_pair "$h"
    qt_pair "$h"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; e2e_host_stop "$h"; e2e_done; fi

    log="$E2E_ART/qt-stream.log"
    qt_exec /opt/moonlight --debug stream "$h" Desktop --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after \
        --auto-reconnect >"$log" 2>&1 &
    pid=$!
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt 2 ] && kill -0 $pid 2>/dev/null && [ $n -lt 90 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "stream: running after two heartbeats" kill -0 $pid
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$log" 30; qt_term; qt_wait_exit $pid 10 || qt_exec pkill -KILL -x moonlight || true; e2e_host_stop "$h"; e2e_done; fi

    # --- 1: outage past common-c's termination, then the network returns: Qt must reconnect ------
    e2e_expect "network disconnected (outage 1)" e2e_net_disconnect "$h"
    e2e_expect "Qt detects the dropped connection and starts reconnecting" \
        e2e_wait_for 30 grep -q 'Connection interrupted (error' "$log"
    e2e_expect "network reconnected" e2e_net_connect "$h"
    e2e_expect "Qt reconnected within 60 s" e2e_wait_for 60 grep -q ': Reconnected' "$log"
    hb="$(grep -c '\[debug\] heartbeat t=' "$log")"
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt $((hb + 2)) ] && kill -0 $pid 2>/dev/null && [ $n -lt 40 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "stream: still running two heartbeats after the reconnect" kill -0 $pid
    e2e_expect "stream: the last heartbeat decoded frames again" \
        sh -c "grep '\[debug\] heartbeat t=' '$log' | tail -1 | grep -v 'decoded +0 ' | grep -q 'status: ok'"
    e2e_expect "no 'Connection terminated' error shown after outage 1" sh -c "! grep -q 'Error code:' '$log'"

    # --- 2: lasting outage; cancel the reconnect while an attempt waits for the host --------------
    n="$(grep -c 'Reconnect attempt [0-9]* of' "$log")"
    e2e_expect "network disconnected (outage 2)" e2e_net_disconnect "$h"
    e2e_expect "Qt starts a new reconnect attempt" \
        e2e_wait_for 30 sh -c "[ \$(grep -c 'Reconnect attempt [0-9]* of' '$log') -gt $n ]"
    sleep 1   # the attempt's /resume is now pending on the unreachable host
    t0="$(date +%s%N)"
    qt_term
    gone=1; qt_wait_exit $pid 10 || { gone=0; qt_exec pkill -KILL -x moonlight || true; }
    t1="$(date +%s%N)"
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_expect_int "Qt exits after the cancel" "$gone" -eq 1
    e2e_expect_int "exit within 3 s of the cancel (ms)" "$(( (t1 - t0) / 1000000 ))" -le 3000
    e2e_expect_int "exit code" "$rc" -eq 0
    e2e_expect "the reconnect ended as cancelled by the user" grep -q 'Reconnect ended: user cancelled' "$log"
    e2e_expect "no 'Connection terminated' error shown on cancel" sh -c "! grep -q 'Error code:' '$log'"
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 40

    e2e_net_connect "$h" >/dev/null 2>&1 || true
    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    e2e_host_stop "$h"
    e2e_done
}
