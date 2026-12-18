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
#                                    dedicated host + pattern, a 720p60 H.264 stream of SECONDS + 6 s;
#                                    the impairment is set only once frames flow (after launch + RTSP
#                                    setup, which it would otherwise time out) and cleared after SECONDS
#                                    of 1 s ticks, before the stream ends (so the end-of-stream /cancel
#                                    is clean too); frames / audio / fps_* / stall_s / rtt_ms describe
#                                    exactly those SECONDS ticks (netstats counters are whole-stream,
#                                    the unimpaired seconds add ~0 to them). Writes $E2E_ART/stream.json
#                                    and the stats file read by netem_stat; sets NETEM_HOST (stop it with
#                                    netem_done)
#                                    NETEM_HOST_ENV="KEY=VALUE" is passed to the host container (e.g.
#                                    "EXTRA_CONF=lan_encryption_mode = 1" so the host offers video encryption)
#   netem_stat KEY                   one value of the last stream (e2e-stream fields incl. the
#                                    "netstats" line, plus fps_min / fps_avg = per-second video frames
#                                    and stall_s = seconds with fewer than 10 frames, over the impaired
#                                    window or, without one (netem_load_stats), from tick 2 on;
#                                    stream_frames / stream_audio / stream_rtt_ms = whole-stream values)
#   netem_load_stats [W0 W1]         (re)compute the stats file; W0 W1 = impaired window = ticks W0+1..W1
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
    # shellcheck disable=SC2086  # E2E_LOG_ARGS (lib/e2e.sh): a word list
    "$E2E_ENGINE" run --rm --network "container:$host" --cap-add NET_ADMIN --label "e2e.run=$E2E_RUN_ID" $E2E_LOG_ARGS "$img" \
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

netem_last_tick() {  # number of the last "E2E tick" of the running stream, 0 before the first
    local t
    t="$(sed -n 's/^E2E tick t=\([0-9][0-9]*\) .*/\1/p' "$E2E_ART/stream.stderr" 2>/dev/null | tail -1)"
    echo "${t:-0}"
}

netem_wait_tick() {  # N TIMEOUT_S PID: until tick N is printed; 1 on timeout or when PID has exited
    local n=$(( $2 * 5 ))
    while [ "$n" -gt 0 ]; do
        [ "$(netem_last_tick)" -ge "$1" ] && return 0
        kill -0 "$3" 2>/dev/null || { [ "$(netem_last_tick)" -ge "$1" ]; return; }
        sleep 0.2; n=$((n - 1))
    done
    return 1
}

netem_stream_test() {
    local down="${E2E_NETEM_DOWN-$1}" up="${E2E_NETEM_UP-$2}" secs="$3" why pid w0="" w1=""
    shift 3
    mkdir -p "$E2E_ART"
    NETEM_HOST="$(e2e_host_start "$E2E_HOST" "" ${NETEM_HOST_ENV:+"$NETEM_HOST_ENV"})" || { e2e_expect "dedicated host started" false; e2e_done; }
    e2e_expect "paired with the dedicated host" e2e_pair "$NETEM_HOST"
    if ! why="$(netem_probe "$NETEM_HOST")"; then e2e_host_stop "$NETEM_HOST"; e2e_skip "$why"; fi
    e2e_pattern_start "$NETEM_HOST" || e2e_log "test picture did not start (root window only)"
    e2e_log "netem down=[$down] up=[$up] for ${secs} s, set once frames flow (stream $((secs + 6)) s)"
    e2e_expect "netem plumbing set (no impairment yet)" netem_set "$NETEM_HOST" "" ""
    e2e_stream "$NETEM_HOST" stream --width 1280 --height 720 --fps 60 \
        -- --formats 0x1 --seconds $((secs + 6)) --min-frames 1 --verbose "$@" & pid=$!  # checked via netem_stat rc
    if netem_wait_tick 1 60 "$pid"; then
        e2e_expect "impairment set (stream running)" netem_set "$NETEM_HOST" "$down" "$up"
        w0="$(netem_last_tick)"
        netem_wait_tick $((w0 + secs)) $((secs + 30)) "$pid" || e2e_log "stream ended before the impaired window was complete"
        w1="$(netem_last_tick)"
        netem_counters "$NETEM_HOST"
        netem_clear "$NETEM_HOST"
        e2e_log "impaired window: ticks $((w0 + 1))..$w1"
    else
        e2e_expect "stream running (first tick)" false
    fi
    wait "$pid" || true
    if [ -z "$w0" ]; then netem_counters "$NETEM_HOST"; netem_clear "$NETEM_HOST"; fi
    netem_load_stats "$w0" "$w1"
}

netem_load_stats() {
    local raw="$E2E_ART/stream-items.txt"
    : >"$E2E_ART/stats.txt"
    [ -s "$E2E_ART/stream.json" ] || return 0
    e2e_json "$E2E_ART/stream.json" '"\n".join(["%s=%s" % kv for kv in d["stream"].items() if kv[0] != "lines"] + ["@ " + l for l in d["stream"]["lines"] if l.startswith("tick ")])' \
        >"$raw" || return 0
    awk -v w0="${1:-}" -v w1="${2:-}" '
        /^@ tick / { v["rtt"] = ""
                     for (i = 3; i <= NF; i++) { split($i, kv, "="); v[kv[1]] = kv[2] }
                     t = v["t"] + 0; F[t] = v["frames"] + 0; A[t] = v["audio"] + 0; R[t] = v["rtt"]
                     if (t > last) last = t
                     next }
        /^@ / { next }
        { i = index($0, "="); k = substr($0, 1, i - 1); S[k] = substr($0, i + 1); K[++n] = k }
        END {
            win = (w0 != "" && w1 != "")
            if (win) { lo = w0 + 0; hi = w1 + 0 } else { lo = 1; hi = last }
            c = 0; sum = 0; mn = 0; st = 0
            for (t = lo + 1; t <= hi; t++) {
                d = F[t] - F[t - 1]; sum += d; c++
                if (c == 1 || d < mn) mn = d
                if (d < 10) st++
            }
            for (j = 1; j <= n; j++) {
                k = K[j]
                if (win && (k == "frames" || k == "audio" || k == "rtt_ms")) print "stream_" k "=" S[k]
                else print k "=" S[k]
            }
            if (win) {
                print "frames=" (F[hi] - F[lo]); print "audio=" (A[hi] - A[lo])
                print "rtt_ms=" (R[hi] != "" ? R[hi] : S["rtt_ms"])
                print "window_ticks=" (lo + 1) "-" hi
            }
            print "fps_min=" mn; print "fps_avg=" (c ? int(sum / c) : 0); print "stall_s=" st
        }' "$raw" >"$E2E_ART/stats.txt" || true
}

netem_stat() { cat "$E2E_ART/stats.txt" "$E2E_ART/netem-counters.txt" 2>/dev/null | sed -n "s/^$1=//p" | head -1; }

netem_summary() {
    local line k
    line="$1:"
    for k in rc video_encrypted window_ticks frames fps_min fps_avg stall_s idr idr_requests rfi_requests fec_recovered_frames fec_recovered_shards \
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
