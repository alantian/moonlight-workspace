# shellcheck shell=bash
# Network impairment (tc/netem) helpers for tools/e2e/tests/netem-*.sh. Sourced by those tests
# after lib/e2e.sh. bash 3.2-safe. docs/E2E.md "Network impairment (netem)".
#
# The impairment is set inside the network namespace of a dedicated host container, by short-lived
# helper containers (client image, `--network container:<host> --cap-add NET_ADMIN`). Nothing on the
# machine itself changes; the namespace (and every qdisc in it) goes away with the host container.
#   down (host -> client: video, audio, control replies): netem as the root qdisc of the host's
#        interface (egress).
#   up   (client -> host: control stream, IDR/RFI requests, input, pings): the host's ingress is
#        redirected to an ifb device in the same namespace, which carries the netem qdisc.
# The kernel loads sch_netem / ifb / act_mirred / cls_matchall on demand; if it can't (modules
# missing), the tests SKIP.
#
#   netem_run HOST SCRIPT            run sh SCRIPT in HOST's network namespace ($IF = its interface)
#   netem_set HOST DOWN [UP]         replace the impairment: DOWN / UP are netem arguments
#                                    ("delay 50ms 10ms", "loss 5%", ...); "" = none in that direction
#   netem_clear HOST                 remove all impairment
#   netem_probe HOST                 succeeds if netem (both directions) can be used; else prints why
#   netem_stream_test DOWN UP SECONDS [e2e-stream opts...]
#                                    dedicated host + pattern, impairment set before connecting,
#                                    SECONDS of 720p60 H.264; writes $E2E_ART/stream.json and the stats
#                                    file read by netem_stat; sets NETEM_HOST (stop it with netem_done)
#                                    NETEM_HOST_ENV="KEY=VALUE" is passed to the host container (e.g.
#                                    "EXTRA_CONF=lan_encryption_mode = 1" so the host offers video encryption)
#   netem_stat KEY                   one value of the last stream (e2e-stream fields incl. the
#                                    "netstats" line, plus fps_min / fps_avg = per-second video frames
#                                    from tick 2 on, and stall_s = seconds with fewer than 10 frames)
#   netem_summary LABEL              log the key numbers (also appended to $E2E_ART/summary.txt)
#   netem_expect KEY OP LIMIT [DESC]  e2e_expect_int on a netem_stat value
#   netem_expect_alive               the stream ran to the end (e2e-stream exit 0) without termination
#   netem_done                       stop NETEM_HOST, then e2e_done
# E2E_NETEM_DOWN / E2E_NETEM_UP override a test's profile (e.g. to check that it fails at 40 % loss).

netem_image() {
    "$E2E_ENGINE" inspect -f '{{.Config.Image}}' "$E2E_CLIENT" 2>/dev/null
}

netem_run() {
    local host="$1" script="$2" img
    img="$(netem_image)" || return 1
    # shellcheck disable=SC2016  # $IF is expanded by the helper's shell
    "$E2E_ENGINE" run --rm --network "container:$host" --cap-add NET_ADMIN --label "e2e.run=$E2E_RUN_ID" "$img" \
        sh -ec 'IF=$(ip -o -4 route show default | awk "{print \$5; exit}"); [ -n "$IF" ] || IF=eth0; '"$script"
}

netem_set() {
    local host="$1" down="$2" up="${3:-}" s="ip link show ifbs >/dev/null 2>&1 || {
          ip link add ifbs type ifb; ip link set ifbs gso_max_segs 1; ip link set ifbs up;
          ip link add ifb0 type ifb; ip link set ifb0 up;
          tc qdisc add dev \$IF clsact;
          tc filter add dev \$IF egress matchall action mirred egress redirect dev ifbs;
          tc filter add dev \$IF ingress matchall action mirred egress redirect dev ifb0; };"
    if [ -n "$down" ]; then s="$s tc qdisc replace dev \$IF root netem $down;"
    else s="$s tc qdisc del dev \$IF root 2>/dev/null || true;"; fi
    if [ -n "$up" ]; then s="$s tc qdisc replace dev ifb0 root netem $up;"
    else s="$s tc qdisc del dev ifb0 root 2>/dev/null || true;"; fi
    netem_run "$host" "$s tc qdisc show dev \$IF; tc qdisc show dev ifb0" >>"$E2E_ART/netem-tc.log" 2>&1
}

netem_clear() {
    # shellcheck disable=SC2016  # $IF is expanded by the helper's shell
    netem_run "$1" 'tc qdisc del dev $IF root 2>/dev/null || true; tc qdisc del dev $IF clsact 2>/dev/null || true;
                    ip link del ifb0 2>/dev/null || true; ip link del ifbs 2>/dev/null || true' >>"$E2E_ART/netem-tc.log" 2>&1
}

# packets sent / dropped by netem per direction -> $E2E_ART/netem-counters.txt (down_sent= down_dropped= up_...)
netem_counters() {
    # shellcheck disable=SC2016  # expanded by the helper's shell
    netem_run "$1" 'for d in $IF ifb0; do
            ip link show $d >/dev/null 2>&1 || continue
            tc -s qdisc show dev $d | awk -v d=$( [ $d = ifb0 ] && echo up || echo down ) \
                "/qdisc netem/ {n=1} n && / Sent / {print d \"_sent=\" \$4; print d \"_bytes=\" \$2; print d \"_dropped=\" \$7+0; n=0}"
        done' >"$E2E_ART/netem-counters.txt" 2>>"$E2E_ART/netem-tc.log" || true
}

netem_probe() {
    if ! netem_set "$1" "delay 1ms" "delay 1ms"; then
        echo "tc netem / ifb not usable in a rootless container namespace on this machine (kernel modules sch_netem, ifb, act_mirred, cls_matchall): $(tail -1 "$E2E_ART/netem-tc.log")"
        return 1
    fi
    netem_clear "$1"
}

netem_stream_test() {
    local down="${E2E_NETEM_DOWN-$1}" up="${E2E_NETEM_UP-$2}" secs="$3" why
    shift 3
    mkdir -p "$E2E_ART"
    NETEM_HOST="$(e2e_host_start "$E2E_HOST" "" ${NETEM_HOST_ENV:+"$NETEM_HOST_ENV"})" || { e2e_expect "dedicated host started" false; e2e_done; }
    e2e_expect "paired with the dedicated host" e2e_pair "$NETEM_HOST"
    if ! why="$(netem_probe "$NETEM_HOST")"; then e2e_host_stop "$NETEM_HOST"; e2e_skip "$why"; fi
    e2e_pattern_start "$NETEM_HOST" || e2e_log "test picture did not start (root window only)"
    e2e_log "netem down=[$down] up=[$up], ${secs} s stream"
    e2e_expect "impairment set" netem_set "$NETEM_HOST" "$down" "$up"
    e2e_stream "$NETEM_HOST" stream --width 1280 --height 720 --fps 60 \
        -- --formats 0x1 --seconds "$secs" --min-frames 1 --verbose "$@" || true  # checked via netem_stat rc
    netem_counters "$NETEM_HOST"
    netem_clear "$NETEM_HOST"
    netem_load_stats
}

netem_load_stats() {
    : >"$E2E_ART/stats.txt"
    [ -s "$E2E_ART/stream.json" ] || return 0
    e2e_json "$E2E_ART/stream.json" '"\n".join(["%s=%s" % kv for kv in d["stream"].items() if kv[0] != "lines"] + (lambda f: ["fps_min=%d" % min(f[1:] or [0]), "fps_avg=%d" % (sum(f[1:]) // max(1, len(f) - 1)), "stall_s=%d" % sum(1 for x in f[1:] if x < 10)])([b - a for a, b in zip([0] + [int(t["frames"]) for t in (dict(kv.split("=", 1) for kv in l.split()[1:]) for l in d["stream"]["lines"] if l.startswith("tick "))], [int(t["frames"]) for t in (dict(kv.split("=", 1) for kv in l.split()[1:]) for l in d["stream"]["lines"] if l.startswith("tick "))])]))' \
        >"$E2E_ART/stats.txt" || true
}

netem_stat() { cat "$E2E_ART/stats.txt" "$E2E_ART/netem-counters.txt" 2>/dev/null | sed -n "s/^$1=//p" | head -1; }

netem_summary() {
    local line k
    line="$1:"
    for k in rc video_encrypted frames fps_min fps_avg stall_s idr idr_requests rfi_requests fec_recovered_frames fec_recovered_shards \
             unrecoverable_frames net_dropped_frames status_poor terminated rtt_ms gap_p50_ms gap_p99_ms gap_max_ms \
             gaps_over_50ms gaps_over_100ms audio audio_fec_recovered audio_fec_failed down_sent down_dropped up_sent up_dropped; do
        line="$line $k=$(netem_stat "$k")"
    done
    e2e_log "$line"
    echo "$E2E_HOST $line" >>"$E2E_ART/summary.txt"
}

netem_expect() { e2e_expect_int "${4:-$1}" "$(netem_stat "$1")" "$2" "$3"; }

netem_expect_alive() {
    netem_expect rc -eq 0 "e2e-stream ran to the end (exit 0)"
    netem_expect terminated -eq 0 "session not terminated"
}

netem_done() {
    [ -z "${NETEM_HOST:-}" ] || e2e_host_stop "$NETEM_HOST"
    e2e_done
}
