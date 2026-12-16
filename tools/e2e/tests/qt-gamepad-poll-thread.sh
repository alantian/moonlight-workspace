# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# client: qt
# desc: the real moonlight-qt streams with --gamepad-poll-thread ("Read controllers on their own thread"): the thread must start (sdl2-compat in the image), the stream must run like qt-headless (two heartbeats with frames, audio, status ok) and SIGTERM must still end it cleanly within 20 s (backlog qt-gamepad-poll-thread). SKIP without a Qt build
#
# Reuses the container and helpers of tests/qt-headless.sh. The container has no gamepads, so this
# covers the thread's idle pacing and its lock hand-off with the main loop (waiting with
# SDL_WaitEventTimeout(NULL), taking SDL_LockJoysticks() to dequeue, releasing it to render and on
# exit), not pad reading itself. A deadlock in that hand-off shows as a stalled heartbeat or a
# stream that does not exit after SIGTERM.
# Logs: $E2E_ART/qt-{version,pair,stream}.log.

. "$E2E_DIR/tests/qt-headless.sh"

e2e_test() {
    local pid rc n log gone
    qt_container_start
    qt_pair "$E2E_HOST_NAME"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; e2e_done; fi

    log="$E2E_ART/qt-stream.log"
    qt_exec /opt/moonlight --debug stream "$E2E_HOST_NAME" Desktop --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after \
        --gamepad-poll-thread >"$log" 2>&1 &
    pid=$!
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt 2 ] && kill -0 $pid 2>/dev/null && [ $n -lt 90 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "stream: still running after two heartbeats" kill -0 $pid
    qt_term
    gone=1; qt_wait_exit $pid 20 || { gone=0; qt_exec pkill -KILL -x moonlight || true; }
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_expect_int "stream: exits within 20 s of SIGTERM" "$gone" -eq 1
    e2e_expect_int "stream: exit code" "$rc" -eq 0

    e2e_expect "poll thread: started (sdl2-compat detected)" grep -q 'Reading gamepads on their own thread, every 250 us' "$log"
    e2e_expect_int "poll thread: not refused" "$(grep -c 'Reading gamepads on their own thread needs sdl2-compat' "$log")" -eq 0
    qt_stream_checks "$log" yes
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 25

    # the host app is still running (--no-quit-after): end it so the next test starts clean
    qt_exec timeout 30 /opt/moonlight quit "$E2E_HOST_NAME" >"$E2E_ART/qt-quit.log" 2>&1 || true

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    e2e_done
}
