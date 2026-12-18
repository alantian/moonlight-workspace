# shellcheck shell=bash
# hosts: vibeshine
# tags: slow
# groups: timing
# shared-host: no
# client: qt
# desc: "Wait through network dropouts" in the real moonlight-qt: networkdropgrace=30 saved in Moonlight.conf, Vibeshine with ping_timeout and control_peer_timeout = 40000, then netem drops 100 % both ways for 15 s (longer than common-c's default 10 s control peer timeout) mid-stream; the stream must ride it out in the same session (no termination, no reconnect, frames decoded again afterwards, 1 x CLIENT CONNECTED on the host). SKIP without a Qt build, netem, or with a build that lacks the setting
#
# Backlog network-drop-grace (Port of RamazanKara/nightjar@d6e6c7d5f + its common-c patch
# 1daaa7254, LiSetNetworkGracePeriodMs()). Client: the Qt container of tests/qt-headless.sh. Host: a
# dedicated one (the impairment, lib/netem.sh, lives in its network namespace) with ping_timeout and
# control_peer_timeout raised: otherwise the host's own timeouts end the session first (adds-doc says
# so). Left at its default, Vibeshine's ENet control peer drops a silent client after ENet's 5 s
# minimum (seen here: CLIENT DISCONNECTED 5 s into the outage). Vibeshine only: the e2e Sunshine
# release (hosts.conf) predates Sunshine #6136 (v2026.1214), which applies ping_timeout to the ENet
# peer; before it, Sunshine also drops the client after ~5 s, whatever ping_timeout says.
# E2E_NETWORK_GRACE_S=0 runs the same flow with the setting Off: the stream must then end (the test
# FAILs), which shows the test tells the two apart. E2E_NETWORK_GRACE_OUTAGE_S changes the outage.
# Logs: $E2E_ART/qt-{version,pair,stream}.log, netem-tc.log.

# shellcheck source=qt-headless.sh
. "$E2E_DIR/tests/qt-headless.sh"

eval "qt_pair_plain() $(declare -f qt_pair | tail -n +2)"

QT_GRACE_S="${E2E_NETWORK_GRACE_S:-30}"

# Pair as usual, then save the setting (the app is not running; QSettings reads it at stream start)
qt_pair() {
    qt_pair_plain "$@"
    # shellcheck disable=SC2016
    qt_exec sh -c 'c="$1"; v="$2"; mkdir -p "$(dirname "$c")"; touch "$c"
        if grep -q "^\[General\]" "$c"; then awk -v v="$v" "{print} /^\\[General\\]/{print \"networkdropgrace=\" v}" "$c" >"$c.tmp" && mv "$c.tmp" "$c"
        else printf "\n[General]\nnetworkdropgrace=%s\n" "$v" >>"$c"; fi' sh "$QT_CONF" "$QT_GRACE_S"
    e2e_expect "setting: networkdropgrace=$QT_GRACE_S saved" qt_exec grep -q "^networkdropgrace=$QT_GRACE_S\$" "$QT_CONF"
}

# qt_heartbeats_wait N PID LOG: until LOG has N debug heartbeats (or PID ended / 90 s passed)
qt_heartbeats_wait() {
    local n=0
    while [ "$(grep -c '\[debug\] heartbeat t=' "$3")" -lt "$1" ] && kill -0 "$2" 2>/dev/null && [ $n -lt 180 ]; do
        sleep 0.5; n=$((n + 1))
    done
}

e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    local h pid rc gone log why hb out="${E2E_NETWORK_GRACE_OUTAGE_S:-15}"
    local bin="${E2E_QT_BUILD:-$WS_ROOT/build/qt-moonlight-qt}/app/moonlight"
    # a build from before the setting (e.g. a vibe without it) has nothing to test
    if [ -x "$bin" ] && ! grep -aq 'Wait through network dropouts: %d s' "$bin"; then
        e2e_skip "this moonlight-qt build has no \"Wait through network dropouts\" (feat/network-drop-grace)"
    fi
    qt_container_start
    NETEM_HOST="$(e2e_host_start "$E2E_HOST" "" "EXTRA_CONF=ping_timeout = 40000
control_peer_timeout = 40000")" || { e2e_expect "dedicated host started" false; e2e_done; }
    h="$NETEM_HOST"
    qt_pair "$h"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; netem_done; fi
    if ! why="$(netem_probe "$h")"; then e2e_host_stop "$h"; e2e_skip "$why"; fi
    e2e_pattern_start "$h" || true
    e2e_expect "netem plumbing set (no impairment yet)" netem_set "$h" "" ""

    log="$E2E_ART/qt-stream.log"
    qt_exec /opt/moonlight --debug stream "$h" Desktop --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after >"$log" 2>&1 &
    pid=$!
    qt_heartbeats_wait 1 $pid "$log"
    e2e_expect "stream: running before the outage" kill -0 $pid
    e2e_expect "outage set (100 % loss both ways, ${out} s)" netem_set "$h" "loss 100%" "loss 100%"
    sleep "$out"
    netem_counters "$h"
    netem_clear "$h"
    # two more 5 s heartbeats after the network came back
    hb="$(grep -c '\[debug\] heartbeat t=' "$log")"
    qt_heartbeats_wait $((hb + 2)) $pid "$log"
    e2e_expect "stream: still running after the outage" kill -0 $pid
    qt_term
    gone=1; qt_wait_exit $pid 20 || { gone=0; qt_exec pkill -KILL -x moonlight || true; }
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_expect_int "stream: exits within 20 s of SIGTERM" "$gone" -eq 1
    e2e_expect_int "stream: exit code" "$rc" -eq 0

    e2e_expect "stream: setting read at connection start" grep -q "Wait through network dropouts: $QT_GRACE_S s" "$log"
    e2e_expect "common-c: control peer timeout raised" grep -q "Control peer timeout: $((QT_GRACE_S * 1000)) ms (network grace period)" "$log"
    e2e_expect_int "stream: no reconnect attempt" "$(grep -c 'Reconnect attempt' "$log")" -eq 0
    e2e_expect_int "stream: heartbeat after the outage decoded frames" \
        "$(grep '\[debug\] heartbeat t=' "$log" | tail -1 | grep -c 'decoded +0 ')" -eq 0
    e2e_expect "stream: left on request, not by an unexpected termination" grep -q 'Quit path: leaving stream (exit app afterwards: yes, unexpected termination: no' "$log"
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 30

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    NETEM_HOST=""
    e2e_host_stop "$h"
    e2e_expect "host saw a single session (1 x CLIENT CONNECTED)" test "$(grep -c 'CLIENT CONNECTED' "$E2E_ART/$h.log")" = 1
    netem_done
}
