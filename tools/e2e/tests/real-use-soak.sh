# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# desc: 2 min soak with the animated test picture: no second without video or audio, full frame count, no termination, host and client memory do not grow
e2e_test() {
    local f="$E2E_ART/soak.json" secs="${E2E_SOAK_SECONDS:-120}" pid rc=0 h1 h2 c1 c2 n
    host_rss() { e2e_host_exec "$E2E_HOST_NAME" ps -o rss= -C "$E2E_HOST" | sort -n | tail -1 | tr -d ' '; }
    # this test's own e2e-stream (other tests of a parallel run stream from the same client container)
    client_rss() { "$E2E_ENGINE" exec "$E2E_CLIENT" ps -o rss=,args= -C e2e-stream | awk -v h="--address $E2E_HOST_NAME " 'index($0 " ", h) { print $1 }' | sort -n | tail -1; }
    e2e_expect "test picture shown on the host screen" e2e_pattern_start "$E2E_HOST_NAME"
    e2e_stream "$E2E_HOST_NAME" soak -- --formats 0x1 --seconds "$secs" --min-frames 100 & pid=$!
    e2e_expect "stream running (20 ticks)" e2e_wait_for 60 grep "E2E tick t=20 " "$E2E_ART/soak.stderr"
    h1="$(host_rss)"; c1="$(client_rss)"
    e2e_expect "stream near its end" e2e_wait_for $((secs + 30)) grep "E2E tick t=$((secs - 3)) " "$E2E_ART/soak.stderr"
    h2="$(host_rss)"; c2="$(client_rss)"
    wait "$pid" || rc=$?
    e2e_pattern_stop "$E2E_HOST_NAME"
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$f" ] || e2e_done
    e2e_expect "no termination" test "$(e2e_json "$f" 'd["stream"].get("terminated")')" = 0
    n="$(e2e_json "$f" 'd["stream"].get("frames","")')"
    e2e_expect_int "frames: at least 95 % of ${secs} s x 60 fps" "$n" -ge $((secs * 57))
    # per-second deltas between tick lines (after the first second)
    e2e_expect_int "worst second: video frames" "$(e2e_json "$f" '(lambda t: min(b - a for a, b in zip(t[1:], t[2:])))([int(dict(kv.split("=", 1) for kv in l.split()[1:])["frames"]) for l in d["stream"]["lines"] if l.startswith("tick ")])')" -ge 30
    e2e_expect_int "worst second: audio packets (after the 4 s audio start-up)" "$(e2e_json "$f" '(lambda t: min(b - a for a, b in zip(t[4:], t[5:])))([int(dict(kv.split("=", 1) for kv in l.split()[1:])["audio"]) for l in d["stream"]["lines"] if l.startswith("tick ")])')" -ge 100
    e2e_log "RSS kB at 20 s -> at $((secs - 3)) s: host $h1 -> $h2, e2e-stream $c1 -> $c2"
    e2e_expect_int "host memory growth below 64 MB (kB)" $(( ${h2:-999999999} - ${h1:-0} )) -le 65536
    e2e_expect_int "client memory growth below 16 MB (kB)" $(( ${c2:-999999999} - ${c1:-0} )) -le 16384
    e2e_done
}
