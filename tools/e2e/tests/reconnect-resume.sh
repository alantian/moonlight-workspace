# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: long network outage mid-stream: the client reports termination, the host times the session out, the app stays running; after the network returns /resume brings frames back
e2e_test() {
    local h b="$E2E_ART/outage.json" c="$E2E_ART/resumed.json" pid rc game
    h="$(e2e_host_start "$E2E_HOST")" || { e2e_expect "dedicated host started" false; e2e_done; }
    e2e_expect "paired with the dedicated host" e2e_pair "$h"
    e2e_stream "$h" outage --no-cancel -- --formats 0x1 --seconds 60 --min-frames 100 & pid=$!
    e2e_expect "stream running (3 ticks)" e2e_wait_for 30 grep "E2E tick t=3 " "$E2E_ART/outage.stderr"
    e2e_expect "network disconnected" e2e_net_disconnect "$h"
    rc=0; wait "$pid" || rc=$?
    [ -s "$b" ] || { e2e_expect "stream result (rc=$rc)" false; e2e_host_stop "$h"; e2e_done; }
    e2e_expect "client: connection terminated by the outage" test "$(e2e_json "$b" 'd["stream"].get("terminated")')" = 1
    e2e_expect "client: termination carries an error code" test "$(e2e_json "$b" 'd["stream"].get("term_code")')" != 0
    e2e_expect_int "client: termination within 30 s" "$(e2e_json "$b" 'len([l for l in d["stream"]["lines"] if l.startswith("tick ")])')" -le 30
    e2e_log "client: term_code=$(e2e_json "$b" 'd["stream"].get("term_code")') after $(e2e_json "$b" 'len([l for l in d["stream"]["lines"] if l.startswith("tick ")])') s of stream"
    host_gone() { "$E2E_ENGINE" logs "$h" 2>&1 | grep 'CLIENT DISCONNECTED' >/dev/null; }
    e2e_expect "host: session timed out (CLIENT DISCONNECTED)" e2e_wait_for 40 host_gone
    e2e_expect "network reconnected" e2e_net_connect "$h"
    e2e_expect "host answers again" e2e_wait_for 20 e2e_client "$h" serverinfo
    e2e_client "$h" serverinfo --https >"$E2E_ART/serverinfo.json" 2>/dev/null || true
    game="$(e2e_json "$E2E_ART/serverinfo.json" 'd.get("currentgame")' 2>/dev/null)"
    e2e_expect "app still running on the host (currentgame=$game)" test "${game:-0}" != 0
    rc=0; e2e_stream "$h" resumed --resume -- --formats 0x1 --seconds 5 --min-frames 100 || rc=$?
    e2e_expect_int "resumed stream exit code" "$rc" -eq 0
    [ -s "$c" ] && e2e_expect_int "frames after resume" "$(e2e_json "$c" 'd["stream"].get("frames","")')" -ge 100
    [ -s "$c" ] && e2e_expect "resumed session not terminated" test "$(e2e_json "$c" 'd["stream"].get("terminated")')" = 0
    e2e_host_stop "$h"
    e2e_done
}
