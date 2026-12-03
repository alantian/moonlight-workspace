# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# proven: protocol
# groups: timing
# shared-host: no
# desc: 4 s network outage mid-stream (network disconnect/connect of the host container): frames stop, then flow again in the same session, no termination
e2e_test() {
    local h a="$E2E_ART/blip.json" pid rc t_d t_c f0 f1 f2 f3
    h="$(e2e_host_start "$E2E_HOST")" || { e2e_expect "dedicated host started" false; e2e_done; }
    e2e_expect "paired with the dedicated host" e2e_pair "$h"
    e2e_stream "$h" blip -- --formats 0x1 --seconds 13 --min-frames 100 & pid=$!
    e2e_expect "stream running (3 ticks)" e2e_wait_for 30 grep "E2E tick t=3 " "$E2E_ART/blip.stderr"
    t_d="$(e2e_now_ms)"
    e2e_expect "network disconnected" e2e_net_disconnect "$h"
    sleep "${E2E_OUTAGE_SECONDS:-4}"
    t_c="$(e2e_now_ms)"      # taken before the reconnect: frames may flow again as soon as it returns
    e2e_expect "network reconnected" e2e_net_connect "$h"
    rc=0; wait "$pid" || rc=$?
    e2e_expect_int "e2e-stream exit code (ran to the end)" "$rc" -eq 0
    [ -s "$a" ] || { e2e_host_stop "$h"; e2e_done; }
    f0="$(e2e_frames_at "$a" "$t_d")"; f1="$(e2e_frames_at "$a" $((t_d + 2500)))"; f2="$(e2e_frames_at "$a" "$t_c")"
    f3="$(e2e_json "$a" 'd["stream"].get("frames","")')"
    e2e_log "frames: before the outage $f0, 2.5 s into it $f1, just before reconnect $f2, at the end $f3; idr=$(e2e_json "$a" 'd["stream"].get("idr")')"
    e2e_expect_int "frames flowed before the outage" "$f0" -ge 60
    e2e_expect_int "no frames arrived during the outage" $((f2 - f1)) -le 5
    e2e_expect_int "the outage really cost frames (13 s at 60 fps = 780 without it)" "$f3" -le 630
    e2e_expect_int "frames flow again after reconnect, same session" $((f3 - f2)) -ge 100
    e2e_expect "session not terminated by the outage" test "$(e2e_json "$a" 'd["stream"].get("terminated")')" = 0
    e2e_host_stop "$h"
    e2e_expect "host saw a single session (1 x CLIENT CONNECTED)" test "$(grep -c 'CLIENT CONNECTED' "$E2E_ART/$h.log")" = 1
    e2e_done
}
