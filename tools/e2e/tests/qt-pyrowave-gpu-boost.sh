# shellcheck shell=bash
# hosts: vibeshine
# tags: quick
# groups: lavapipe
# shared-host: no
# client: qt
# desc: "PyroWave GPU boost" in the real moonlight-qt: the qt-pyrowave flow (lavapipe Vibeshine, Qt decodes PyroWave on lavapipe) with the setting pyrowavegpuboost=true saved in Moonlight.conf; the keep-warm thread must start, submit pyrowave_device_keep_warm jobs between decodes without a failure, and the stream must pass every qt-pyrowave check. SKIP without a Qt build or with one that lacks the setting
#
# The keep-warm jobs share the decoder's Vulkan device (the renderer's libplacebo device, under its
# queue lock) and run on their own thread: this checks the setting is read at stream start, the
# thread starts and stops with the decoder, its jobs succeed on a real device and the decoded,
# rendered picture is unchanged (qt-pyrowave's screen checks). At 30 fps on lavapipe a frame arrives
# every ~33 ms, so several 5 ms keep-warm jobs are due in each gap. SKIPs with a Qt build that has no
# such setting (any build before feat/pyrowave-device-keep-warm).
# Logs: as qt-pyrowave ($E2E_ART/qt-stream.log has the "PyroWave GPU boost:" lines).

# shellcheck source=qt-pyrowave.sh
. "$E2E_DIR/tests/qt-pyrowave.sh"

# qt-pyrowave's flow, renamed; this file's e2e_test wraps it
eval "qt_pyrowave_flow() $(declare -f e2e_test | tail -n +2)"
eval "qt_pair_plain() $(declare -f qt_pair | tail -n +2)"
eval "e2e_done_plain() $(declare -f e2e_done | tail -n +2)"

# Pair as usual, then save the setting (the app is not running; QSettings keeps the key at the
# next save, and unsaved keys are read at stream start)
qt_pair() {
    qt_pair_plain "$@"
    # shellcheck disable=SC2016
    qt_exec sh -c 'c="$1"; mkdir -p "$(dirname "$c")"; touch "$c"
        if grep -q "^\[General\]" "$c"; then sed "/^\[General\]/a pyrowavegpuboost=true" "$c" >"$c.new" && mv "$c.new" "$c"
        else printf "\n[General]\npyrowavegpuboost=true\n" >>"$c"; fi' sh "$QT_CONF"
    e2e_expect "setting: pyrowavegpuboost=true saved" qt_exec grep -q '^pyrowavegpuboost=true' "$QT_CONF"
}

# Runs once at the end of qt-pyrowave's flow (or an earlier exit) with the stream log in place
e2e_done() {
    local log="$E2E_ART/qt-stream.log" totals jobs decodes
    if [ -s "$log" ]; then
        e2e_expect "boost: keep-warm thread started (4 MiB job after 5000 us idle)" \
            grep -q 'PyroWave GPU boost: a 4194304 byte keep-warm job after 5000 us without a submission' "$log"
        e2e_expect_int "boost: failed keep-warm jobs" "$(grep -c 'PyroWave GPU boost: keep-warm job failed' "$log")" -eq 0
        totals="$(grep 'PyroWave GPU boost: [0-9]* keep-warm jobs alongside' "$log" | tail -1)"
        jobs="$(echo "$totals" | sed -n 's/.*GPU boost: \([0-9]*\) keep-warm jobs.*/\1/p')"
        decodes="$(echo "$totals" | sed -n 's/.* alongside \([0-9]*\) decodes.*/\1/p')"
        e2e_log "boost: ${jobs:-?} keep-warm jobs alongside ${decodes:-?} decodes"
        e2e_expect_int "boost: keep-warm jobs submitted (thread stopped with the decoder)" "${jobs:-0}" -ge 10
        e2e_expect_int "boost: decodes counted by the boost" "${decodes:-0}" -ge 10
    fi
    e2e_done_plain
}

e2e_test() {
    local bin="${E2E_QT_BUILD:-$WS_ROOT/build/qt-moonlight-qt}/app/moonlight"
    # a build from before the setting (e.g. a vibe without it) has nothing to test
    if [ -x "$bin" ] && ! grep -aq 'PyroWave GPU boost: a ' "$bin"; then
        e2e_skip "this moonlight-qt build has no \"PyroWave GPU boost\" (feat/pyrowave-device-keep-warm)"
    fi
    qt_pyrowave_flow
}
