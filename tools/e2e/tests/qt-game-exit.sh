# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# shared-host: no
# client: qt
# desc: the game exits on the host while the real moonlight-qt streams it: Qt must leave the stream by itself like a normal game exit (no "Connection terminated" error, no auto-reconnect) and exit 0 (backlog vibeshine-game-exit-disconnect). SKIP without a Qt build
#
# A dedicated host with apps.json "E2E Pattern" = e2e-xapp. Qt (the container of tests/qt-headless.sh,
# whose helpers this file reuses) streams that app; after two heartbeats the app process is killed on
# the host (SIGKILL), as when the user quits the game from inside it. The host then ends the session: either with
# its termination message (common-c: graceful), or, when that message and the ENet disconnect land in
# one ENet service round, with a bare -1, which Qt resolves by asking /serverinfo for the current game
# (Session::hostHasNoRunningGame). Both must end without an error dialog: a CLI stream with an error
# keeps its window and dialog open, so "exits by itself" is the check. Which path ran is logged.
# Logs: $E2E_ART/qt-{version,pair,stream}.log.

. "$E2E_DIR/tests/qt-headless.sh"

e2e_test() {
    local h pid rc n log gone code
    local apps='{"env":{},"apps":[{"name":"Desktop"},{"name":"E2E Pattern","cmd":"e2e-xapp"}]}'
    qt_container_start
    h="$(e2e_host_start "$E2E_HOST" "" "APPS_JSON=$apps")" || { e2e_expect "host with the test app started" false; e2e_done; }
    e2e_expect "harness client paired with the dedicated host (for its serverinfo)" e2e_pair "$h"
    qt_pair "$h"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; e2e_host_stop "$h"; e2e_done; fi

    log="$E2E_ART/qt-stream.log"
    qt_exec /opt/moonlight --debug stream "$h" "E2E Pattern" --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after \
        --auto-reconnect >"$log" 2>&1 &
    pid=$!
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt 2 ] && kill -0 $pid 2>/dev/null && [ $n -lt 90 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "stream: running after two heartbeats" kill -0 $pid
    e2e_expect "stream: the test app runs on the host" e2e_host_exec "$h" pgrep -x e2e-xapp

    # --- the game exits on the host --------------------------------------------------------------
    # (SIGKILL: Vibeshine's children inherit its blocked SIGTERM, so a plain pkill leaves the app running)
    e2e_host_exec "$h" pkill -KILL -x e2e-xapp >/dev/null 2>&1 || true
    gone=1; qt_wait_exit $pid 30 || { gone=0; qt_term; qt_wait_exit $pid 10 || qt_exec pkill -KILL -x moonlight || true; }
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_expect_int "Qt leaves the stream and exits by itself within 30 s of the game exit" "$gone" -eq 1
    e2e_expect_int "exit code" "$rc" -eq 0
    # (a -1 after video goes to the auto-reconnect path first, which logs "Connection interrupted")
    code="$(sed -n -e 's/.*Connection terminated: \(-\{0,1\}[0-9]*\).*/\1/p' -e 's/.*Connection interrupted (error \(-\{0,1\}[0-9]*\)).*/\1/p' "$log" | tail -1)"
    case "$code" in
        0)  e2e_log "host ended the session with its termination message (graceful)" ;;
        -1) e2e_log "host's termination was lost (-1); Qt asked /serverinfo: $(grep -o 'Connection dropped (-1)[^"]*' "$log" | tail -1)"
            e2e_expect "-1 resolved as a game exit by the serverinfo check" grep -q 'the game ended on the host' "$log" ;;
        *)  e2e_log "termination code: ${code:-none logged}" ;;
    esac
    e2e_expect "no auto-reconnect attempt against the ended game" sh -c "! grep -q 'Reconnect attempt' '$log'"
    e2e_expect "no 'Connection terminated' error shown" sh -c "! grep -q 'Error code:' '$log'"
    e2e_expect "host reports no running app" test "$(qt_host_currentgame "$h")" = 0
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 30

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    e2e_host_stop "$h"
    e2e_done
}
