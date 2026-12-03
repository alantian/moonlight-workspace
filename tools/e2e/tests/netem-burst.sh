# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem burst outage: 100 % loss both ways for 3 s (well below common-c's ~10 s termination) in a 12 s stream: frames stop, then flow again in the same session, no termination
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    local a="$E2E_ART/stream.json" pid rc=0 why t_d t_c f0 f1 f2 f3 out="${E2E_NETEM_OUTAGE_S:-3}"
    NETEM_HOST="$(e2e_host_start "$E2E_HOST")" || { e2e_expect "dedicated host started" false; e2e_done; }
    e2e_expect "paired with the dedicated host" e2e_pair "$NETEM_HOST"
    if ! why="$(netem_probe "$NETEM_HOST")"; then e2e_host_stop "$NETEM_HOST"; e2e_skip "$why"; fi
    e2e_pattern_start "$NETEM_HOST" || e2e_log "test picture did not start (root window only)"
    e2e_expect "netem plumbing set (no impairment yet)" netem_set "$NETEM_HOST" "" ""
    e2e_stream "$NETEM_HOST" stream --width 1280 --height 720 --fps 60 -- --formats 0x1 --seconds 12 --min-frames 1 & pid=$!
    e2e_expect "stream running (3 ticks)" e2e_wait_for 30 grep "E2E tick t=3 " "$E2E_ART/stream.stderr"
    t_d="$(e2e_now_ms)"
    e2e_expect "outage set (100 % loss both ways)" netem_set "$NETEM_HOST" "loss 100%" "loss 100%"
    sleep "$out"
    t_c="$(e2e_now_ms)"
    netem_counters "$NETEM_HOST"
    netem_clear "$NETEM_HOST"
    wait "$pid" || rc=$?
    netem_load_stats
    netem_summary burst
    e2e_expect_int "e2e-stream exit code (ran to the end)" "$rc" -eq 0
    netem_expect idr_requests -le 3 "IDR requests (one recovery)"
    netem_expect gap_max_ms -le $((out * 1000 + 1500)) "longest frame gap (ms) <= outage + 1.5 s (tc apply/remove timing adds up to ~0.1 s)"
    [ -s "$a" ] || netem_done
    f0="$(e2e_frames_at "$a" "$t_d")"; f1="$(e2e_frames_at "$a" $((t_d + 1500)))"; f2="$(e2e_frames_at "$a" "$t_c")"
    f3="$(netem_stat frames)"
    e2e_log "frames: before the outage $f0, 1.5 s into it $f1, at its end $f2, at the end of the stream $f3"
    e2e_expect_int "frames flowed before the outage" "$f0" -ge 100
    e2e_expect_int "no frames arrived during the outage (after 1.5 s)" $((f2 - f1)) -le 5
    e2e_expect_int "frames flow again after the outage, same session" $((f3 - f2)) -ge 150
    e2e_expect "session not terminated by the outage" test "$(netem_stat terminated)" = 0
    local h="$NETEM_HOST"; NETEM_HOST=""
    e2e_host_stop "$h"
    e2e_expect "host saw a single session (1 x CLIENT CONNECTED)" test "$(grep -c 'CLIENT CONNECTED' "$E2E_ART/$h.log")" = 1
    netem_done
}
