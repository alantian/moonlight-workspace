# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# shared-host: no
# client: qt
# desc: real moonlight-qt with "Adaptive audio buffer" (--adaptive-audio-buffer) while netem delivers the host's packets in 100 ms slots (Wi-Fi-like bursts): the audio queue runs dry once, Qt pauses and refills to gap + 60 ms (90..180 ms), resumes playing after every refill, and the stream keeps decoding; asserted from Qt's --debug log. SKIP without a Qt build or netem
#
# Backlog qt-audio-jitter-buffer (re-implementation of alantian/moonlight-ios PR #1). Client: the Qt
# container of tests/qt-headless.sh (helpers reused; SDL_AUDIODRIVER=dummy drains SDL's audio queue in
# real time, so a delivery gap empties it as on a real device). Host: a dedicated one, because the
# impairment (lib/netem.sh) is set in its network namespace: down = `slot 100ms 100ms` (packets held
# and released every 100 ms), set once the stream runs and cleared before it ends.
# Logs: $E2E_ART/qt-{version,pair,stream}.log, netem-tc.log.

# shellcheck source=qt-headless.sh
. "$E2E_DIR/tests/qt-headless.sh"

# qt_heartbeats_wait N PID LOG: until LOG has N debug heartbeats (or PID ended / 60 s passed)
qt_heartbeats_wait() {
    local n=0
    while [ "$(grep -c '\[debug\] heartbeat t=' "$3")" -lt "$1" ] && kill -0 "$2" 2>/dev/null && [ $n -lt 120 ]; do
        sleep 0.5; n=$((n + 1))
    done
}

e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    local h pid rc gone log why refills playing tmin tmax profile="${E2E_NETEM_DOWN:-slot 100ms 100ms}"
    qt_container_start
    NETEM_HOST="$(e2e_host_start "$E2E_HOST")" || { e2e_expect "dedicated host started" false; e2e_done; }
    h="$NETEM_HOST"
    qt_pair "$h"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; netem_done; fi
    if ! why="$(netem_probe "$h")"; then e2e_host_stop "$h"; e2e_skip "$why"; fi
    e2e_pattern_start "$h" || true
    e2e_expect "netem plumbing set (no impairment yet)" netem_set "$h" "" ""

    log="$E2E_ART/qt-stream.log"
    qt_exec /opt/moonlight --debug stream "$h" Desktop --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after \
        --adaptive-audio-buffer >"$log" 2>&1 &
    pid=$!
    qt_heartbeats_wait 1 $pid "$log"
    e2e_expect "bursty delivery set ($profile)" netem_set "$h" "$profile" ""
    qt_heartbeats_wait 3 $pid "$log"   # ~10 s of bursts
    netem_counters "$h"
    netem_clear "$h"
    qt_heartbeats_wait 4 $pid "$log"
    e2e_expect "stream: still running after the bursts" kill -0 $pid
    qt_term
    gone=1; qt_wait_exit $pid 20 || { gone=0; qt_exec pkill -KILL -x moonlight || true; }
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_expect_int "stream: exits within 20 s of SIGTERM" "$gone" -eq 1
    e2e_expect_int "stream: exit code" "$rc" -eq 0

    refills="$(grep -c 'Adaptive audio buffer refill: gap' "$log")"
    playing="$(grep -c 'Adaptive audio buffer playing:' "$log")"
    tmin="$(sed -n 's/.*Adaptive audio buffer refill: gap [0-9]* ms, target \([0-9]*\) ms.*/\1/p' "$log" | sort -n | head -1)"
    tmax="$(sed -n 's/.*Adaptive audio buffer refill: gap [0-9]* ms, target \([0-9]*\) ms.*/\1/p' "$log" | sort -n | tail -1)"
    e2e_log "audio: $refills refills (targets ${tmin:-none}..${tmax:-none} ms), $playing starts; $(grep -o 'Adaptive audio buffer: .*' "$log" | tail -1)"
    e2e_expect "stream: adaptive audio buffer enabled on the SDL renderer" grep -q 'Adaptive audio buffer enabled: priming 20 ms' "$log"
    e2e_expect "stream: audio arrived" grep -q 'Received first audio packet' "$log"
    e2e_expect_int "audio: refills after delivery gaps" "$refills" -ge 1
    e2e_expect_int "audio: smallest refill target (ms) >= 30 + 60" "${tmin:-0}" -ge 90
    e2e_expect_int "audio: largest refill target (ms) <= 180" "${tmax:-999}" -le 180
    # the initial priming + one start per refill: playback always resumed (audio kept playing)
    e2e_expect_int "audio: playback resumed after every refill" "$playing" -ge $((refills + 1))
    e2e_expect "audio: summary at the end of the stream" grep -q 'Adaptive audio buffer: [0-9]* refills, final target' "$log"
    e2e_expect_int "audio: renderer never reinitialized" "$(grep -c 'Reinitializing audio renderer' "$log")" -eq 0
    e2e_expect_int "stream: heartbeat intervals without decoded frames" "$(grep '\[debug\] heartbeat t=' "$log" | grep -c 'decoded +0 ')" -eq 0
    e2e_expect "stream: left on request, not by an unexpected termination" grep -q 'Quit path: leaving stream (exit app afterwards: yes, unexpected termination: no' "$log"
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 30

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    netem_done
}
