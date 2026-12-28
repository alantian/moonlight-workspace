# shellcheck shell=bash
# Helper API for tools/e2e tests (sourced by run.sh and by every tests/*.sh run).
# bash 3.2-safe. See docs/E2E.md "Writing a test" for the contract.
#
# Environment provided by run.sh to each test:
#   E2E_HOST       host kind under test (sunshine | vibeshine)
#   E2E_HOST_NAME  container name of the shared, already-paired host of that kind
#   E2E_ART        per-test artifact dir (host path, under $E2E_RUN_DIR)
#   E2E_RUN_DIR    per-run dir (build/e2e/runs/<id>), mounted as /out in the client container
#   E2E_RUN_ID, E2E_NET, E2E_CLIENT (client container name), E2E_ENGINE (podman|docker)
#
# Functions (all return non-zero on failure; checks never exit the test early):
#   e2e_log MSG...                       progress line on stderr
#   e2e_client HOSTNAME ARGS...          run tools/e2e/client/e2e_client.py in the client container
#                                        (E2E_HOST_PORT: the host's base port if not 47989)
#   e2e_host_start KIND [NAME] [K=V...]  start an extra host container (env K=V passed to the
#                                        entrypoint, e.g. EXTRA_CONF=..., RES=1920x1080), wait until
#                                        serverinfo answers and its X screen is up (deadline
#                                        E2E_HOST_READY_S, default 60 s); prints NAME.
#                                        Removed at end of run.
#                                        E2E_HOST_RUN_ARGS (word-split) adds container run options,
#                                        e.g. published ports (tests/qt-windows.sh).
#   e2e_host_stop NAME                   stop/remove an extra host (saves its log first)
#   e2e_pair HOSTNAME                    pair the client identity with HOSTNAME (PIN via web API)
#   e2e_stream HOSTNAME OUT [stream opts] [-- e2e-stream opts]
#                                        launch + stream + cancel; writes $E2E_ART/OUT.json
#                                        (serverinfo, launch response, stream counters). Returns the
#                                        e2e-stream exit code (0 ok, 2 connect fail, 3 threshold).
#   e2e_json FILE EXPR                   print a Python expression over the JSON in FILE (as `d`),
#                                        e.g. e2e_json "$f" 'd["stream"]["frames"]'
#   e2e_expect DESC CMD...               record a check: runs CMD, prints ok/FAIL DESC
#   e2e_expect_int DESC VALUE OP LIMIT   integer check (OP: -ge -gt -eq -ne -le -lt)
#   e2e_host_logs NAME                   save container log to $E2E_ART/NAME.log
#   e2e_host_exec NAME CMD...            run CMD inside a host container (DISPLAY set to the Xvfb screen)
#   e2e_host_spawn NAME CMD...           same, detached (returns at once; the process keeps running)
#   e2e_pattern_start NAME / _stop NAME  show / remove the known test picture (colour bars + moving
#                                        marker, tools/e2e/host/e2e-xapp.c) on the host's screen; start
#                                        returns once the picture is drawn (up to 3 tries, else non-zero)
#   e2e_pattern_state NAME               one line: e2e-xapp's pid/state/age and its output (diagnostics)
#   e2e_net_disconnect NAME              take a container off the run's network (packets are dropped both ways)
#   e2e_net_connect NAME                 put it back with the same IP address (and refresh the client's ARP entry)
#   e2e_now_ms                           wall clock in ms (same clock as the "ms=" of e2e-stream tick lines)
#   e2e_wait_for SECONDS CMD...          poll CMD (every 0.2 s) until it succeeds; non-zero on timeout
#   e2e_frames_at FILE MS                video frame count at the last tick at or before MS (0 if none) of a stream JSON
#   e2e_video_check DUMP OUT [opts]      decode an `e2e-stream --dump-video` file with FFmpeg and check it
#                                        shows that picture (client/e2e_video_check.py); writes
#                                        $E2E_ART/OUT.json, PNGs to $E2E_ART/OUT-png/ on failure
#   e2e_netcounters NAME                 one line of a container's packet-drop counters (its own network
#                                        namespace): udp_in, udp_out, udp_noports, udp_rcvbuf_err, udp_in_err, udp_sndbuf_err, udp_mem_err,
#                                        eth_rx_drop, eth_tx_drop, softnet_drop (machine-wide) (diff two of them with e2e_netcounters_diff)
#   e2e_netcounters_diff BEFORE AFTER    "k=after-before ..." for the counters of two e2e_netcounters lines
#   e2e_netcounters_drops DIFF...        sum of the drop / error counters (not softnet_drop) in such diffs
#   e2e_host_bitrate LOGFILE             last "Streaming bitrate is N" (bps) in a saved host log
#   e2e_web_pin HOSTNAME PIN [NAME] [WEBPORT]  enter a client's pairing PIN in the host's web UI API, like
#                                        a person would (retries until the host has the pending pairing);
#                                        WEBPORT: the host's web UI port (default 47990 = base port + 1)
#   e2e_lock NAME / e2e_unlock NAME      run-wide mutex (tests of one run may execute in parallel,
#                                        run.sh -j): e.g. around building an image several tests need
#   e2e_skip REASON                      mark test skipped (exit 77)
#   e2e_done                             end of test: exit 1 if any e2e_expect failed, else 0

E2E_FAILS=${E2E_FAILS:-0}

# Container logs go to a file per container, not to journald (podman's default here). journald
# rate-limits per systemd unit, and every rootless container of the user shares one, user@<uid>.service:
# 10000 lines per 30 s (scaled up with free disk space: 22500 here on 2026-12-18) for ALL of them.
# Two runs at once (two merge gates, verbose hosts, an emulator) went over it, and journald dropped whole stretches of host logs, so checks on `podman logs`
# failed ("host saw 4 sessions" with 2-3 in the log, 2026-12-03). E2E_LOG_ARGS: word list for `run`.
case "$(basename "${E2E_ENGINE:-podman}")" in
    podman*) E2E_LOG_ARGS="--log-driver k8s-file" ;;
    docker*) E2E_LOG_ARGS="--log-driver json-file" ;;
    *) E2E_LOG_ARGS="" ;;
esac

e2e_log() { echo "    [$(date +%H:%M:%S)] $*" >&2; }

_e2e_cpath() {  # host path under $E2E_RUN_DIR -> path inside the client container
    case "$1" in
        "$E2E_RUN_DIR"/*) echo "/out/${1#"$E2E_RUN_DIR"/}" ;;
        *) echo "$1" ;;
    esac
}

e2e_client() {
    local host="$1"; shift
    "$E2E_ENGINE" exec -e E2E_STATE=/out/state-client -e E2E_STREAM_BIN=/out/client-build/e2e-stream \
        -e E2E_HTTP_PORT="${E2E_HOST_PORT:-47989}" \
        "$E2E_CLIENT" python3 /opt/e2e-client/e2e_client.py --host "$host" "$@"
}

e2e_host_start() {
    local kind="$1" name="${2:-}" envs=() line bin img
    shift; [ $# -gt 0 ] && shift
    [ -n "$name" ] || name="e2e-$E2E_RUN_ID-$kind-$(od -An -N3 -tx1 /dev/urandom | tr -d ' \n')"
    line="$(grep "^$kind|" "$E2E_DIR/hosts.conf")" || { echo "unknown host kind $kind" >&2; return 2; }
    bin="$(echo "$line" | cut -d'|' -f6)"
    img="$(cat "$E2E_RUN_DIR/image-$kind")" || return 2
    for kv in "$@"; do envs+=(-e "$kv"); done
    # shellcheck disable=SC2086  # E2E_HOST_RUN_ARGS and E2E_LOG_ARGS are word lists on purpose
    "$E2E_ENGINE" run -d --name "$name" --label "e2e.run=$E2E_RUN_ID" --network "$E2E_NET" $E2E_LOG_ARGS \
        ${E2E_HOST_RUN_ARGS:-} -e HOST_BIN="$bin" ${envs[@]+"${envs[@]}"} "$img" >/dev/null || return 1
    # ready = serverinfo answers and the X screen it captures is up (the entrypoint waits only 5 s
    # for Xvfb; on a busy machine it can take longer, and a session started before it fails)
    local deadline=$(( $(date +%s) + ${E2E_HOST_READY_S:-60} ))
    while [ "$(date +%s)" -lt "$deadline" ]; do
        if run_with_timeout 10 "$E2E_ENGINE" exec "$name" xdpyinfo -display :99 >/dev/null 2>&1 \
            && e2e_client "$name" serverinfo >/dev/null 2>&1; then   # (its requests time out after 10 s)
            echo "$name"; return 0
        fi
        sleep 0.5
    done
    echo "host $name did not become ready" >&2
    "$E2E_ENGINE" logs "$name" 2>&1 | tail -20 >&2
    return 1
}

# Publish only streaming ports on the devbox interface facing the guest. The
# web API stays inside the container. Sets E2E_HOST_PORT and E2E_PUBLISHED_HOST.
e2e_publish_host() {
    local addr="$1" base h E2E_HOST_RUN_ARGS
    E2E_PUBLISHED_HOST=""
    case "$addr" in ''|*[!0-9.]*|0.0.0.0) return 1 ;; esac
    for _ in 1 2 3; do
        base=$(( 40000 + ( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 280 ) * 20 + 5 ))
        E2E_HOST_PORT=$base
        E2E_HOST_RUN_ARGS="-p $addr:$((base - 5)):$((base - 5))/tcp -p $addr:$base:$base/tcp -p $addr:$((base + 21)):$((base + 21))/tcp -p $addr:$((base + 9))-$((base + 13)):$((base + 9))-$((base + 13))/udp"
        export E2E_HOST_PORT E2E_HOST_RUN_ARGS
        h="$(e2e_host_start "$E2E_HOST" "" "EXTRA_CONF=port = $base")" && break
        h=""
    done
    E2E_PUBLISHED_HOST="$h"
    [ -n "$h" ]
}

e2e_host_logs() {
    mkdir -p "$E2E_ART"
    "$E2E_ENGINE" logs "$1" >"$E2E_ART/$1.log" 2>&1 || true
}

e2e_host_exec() { local n="$1"; shift; "$E2E_ENGINE" exec -e DISPLAY=:99 "$n" "$@"; }
e2e_host_spawn() { local n="$1"; shift; "$E2E_ENGINE" exec -d -e DISPLAY=:99 "$n" "$@"; }

e2e_pattern_start() {
    # Wait for the picture, not just for a process, and retry. e2e-xapp used to exit at once now and
    # then ("cannot open display" while Xvfb reset itself: entrypoint.sh, now -noreset); the old start
    # waited only for pgrep, and several tests ignored its result, so they streamed the entrypoint's
    # xsetroot colours (5-9 kB PyroWave frames, bar colour checks failing). e2e-xapp prints "drawn"
    # once its first full picture has reached the X server; the wait runs inside the container (one
    # exec, not one per poll), its output is kept in /tmp/e2e-xapp.log (e2e_pattern_state).
    local try
    for try in 1 2 3; do
        # (a retry first removes what the previous try left)
        [ "$try" -eq 1 ] || e2e_host_exec "$1" pkill -x e2e-xapp >/dev/null 2>&1 || true
        e2e_host_exec "$1" rm -f /tmp/e2e-xapp.log >/dev/null 2>&1 || true
        if e2e_host_spawn "$1" sh -c 'e2e-xapp >/tmp/e2e-xapp.log 2>&1' >/dev/null \
            && e2e_host_exec "$1" sh -c 'i=0; while [ $i -lt 100 ]; do
                    grep -q "^e2e-xapp: drawn" /tmp/e2e-xapp.log 2>/dev/null && exit 0; i=$((i + 1)); sleep 0.1; done; exit 1' \
                >/dev/null 2>&1; then
            return 0
        fi
        e2e_log "test picture not drawn (try $try): $(e2e_pattern_state "$1")"
    done
    return 1
}
e2e_pattern_state() {
    e2e_host_exec "$1" sh -c 'ps -o pid=,stat=,etime= -C e2e-xapp; echo "output: $(cat /tmp/e2e-xapp.log 2>&1)"' 2>&1 | tr '\n' ' '
    echo
}
e2e_pattern_stop() { e2e_host_exec "$1" pkill -x e2e-xapp >/dev/null 2>&1 || true; }

# Docker releases a detached endpoint's IP immediately. Another parallel test
# can take it before reconnect, breaking both streams. Toggle the dedicated
# host's interface inside its namespace so its address and MAC remain reserved.
e2e_docker_link() {
    local img
    img="$("$E2E_ENGINE" inspect -f '{{.Config.Image}}' "$E2E_CLIENT")" || return 1
    "$E2E_ENGINE" run --rm --network "container:$1" --cap-add NET_ADMIN \
        --label "e2e.run=$E2E_RUN_ID" "$img" ip link set dev eth0 "$2"
}

e2e_net_disconnect() {
    case "$(basename "$E2E_ENGINE")" in docker*) e2e_docker_link "$1" down; return $? ;; esac
    "$E2E_ENGINE" inspect -f "{{(index .NetworkSettings.Networks \"$E2E_NET\").IPAddress}}" "$1" >"$E2E_RUN_DIR/ip-$1" || return 1
    "$E2E_ENGINE" network disconnect "$E2E_NET" "$1"
}
e2e_net_connect() {
    case "$(basename "$E2E_ENGINE")" in docker*) e2e_docker_link "$1" up; return $? ;; esac
    local ip; ip="$(cat "$E2E_RUN_DIR/ip-$1" 2>/dev/null)"
    # docker refuses --ip on a network without a user-configured subnet: then let it pick (usually the same one)
    { [ -n "$ip" ] && "$E2E_ENGINE" network connect --ip "$ip" "$E2E_NET" "$1" 2>/dev/null; } \
        || "$E2E_ENGINE" network connect "$E2E_NET" "$1" || return 1
    # The container comes back with a new MAC address. Make it talk to the client once so the client's
    # neighbour cache learns it now (otherwise the client's next connection can hang for up to ~40 s).
    [ "$1" = "$E2E_CLIENT" ] || "$E2E_ENGINE" exec "$1" bash -c "echo >/dev/tcp/$E2E_CLIENT/9" 2>/dev/null || true
}

e2e_now_ms() { "$E2E_ENGINE" exec "$E2E_CLIENT" date +%s%3N; }

e2e_wait_for() {
    local n=$(( $1 * 5 )); shift
    while [ "$n" -gt 0 ]; do
        "$@" >/dev/null 2>&1 && return 0
        sleep 0.2; n=$((n - 1))
    done
    return 1
}

e2e_frames_at() {
    e2e_json "$1" "max([0] + [int(t['frames']) for t in (dict(kv.split('=', 1) for kv in l.split()[1:]) for l in d['stream']['lines'] if l.startswith('tick ')) if int(t['ms']) <= $2])"
}

e2e_video_check() {
    local dump="$1" out="$2"; shift 2
    "$E2E_ENGINE" exec "$E2E_CLIENT" python3 /opt/e2e-client/e2e_video_check.py "$(_e2e_cpath "$dump")" \
        --png-dir "$(_e2e_cpath "$E2E_ART/$out-png")" "$@" >"$E2E_ART/$out.json"
}

e2e_host_stop() {
    e2e_host_logs "$1"
    "$E2E_ENGINE" rm -f "$1" >/dev/null 2>&1 || true
}

e2e_pair() {
    local n; n="$(od -An -N2 -tu2 /dev/urandom | tr -d ' ')"
    e2e_client "$1" pair --pin "$(printf '%04d' $((n % 10000)))" >/dev/null
}

e2e_stream() {
    local host="$1" out="$2" rc=0; shift 2
    mkdir -p "$E2E_ART"
    e2e_client "$host" stream "$@" >"$E2E_ART/$out.json" 2>"$E2E_ART/$out.stderr" || rc=$?
    if [ $rc -ne 0 ] || [ ! -s "$E2E_ART/$out.json" ]; then
        e2e_log "stream $out: e2e_client failed (rc=$rc), see $E2E_ART/$out.stderr"
        tail -5 "$E2E_ART/$out.stderr" >&2
        return 2
    fi
    rc="$(e2e_json "$E2E_ART/$out.json" 'd["stream"]["rc"]')"
    e2e_log "stream $out: $(e2e_json "$E2E_ART/$out.json" '" ".join(d["stream"]["lines"][-1:])')"
    return "$rc"
}

# EXPR is evaluated by Python: it comes from our own test files (trusted), never from host data.
e2e_json() {
    "$E2E_ENGINE" exec "$E2E_CLIENT" python3 -c \
        'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$(_e2e_cpath "$1")" "$2"
}

e2e_expect() {
    local desc="$1"; shift
    if "$@" >/dev/null 2>&1; then
        echo "      ok   $desc" >&2
    else
        echo "      FAIL $desc" >&2
        E2E_FAILS=$((E2E_FAILS + 1))
    fi
}

e2e_expect_int() {
    local desc="$1" v="$2" op="$3" lim="$4"
    case "$v" in ''|*[!0-9-]*) echo "      FAIL $desc (value '$v' not an integer)" >&2; E2E_FAILS=$((E2E_FAILS + 1)); return ;; esac
    if test "$v" "$op" "$lim"; then
        echo "      ok   $desc ($v $op $lim)" >&2
    else
        echo "      FAIL $desc ($v $op $lim)" >&2
        E2E_FAILS=$((E2E_FAILS + 1))
    fi
}

# Runs in the host container (it has curl + jq). Newer Sunshine wants the id of the pending
# pairing from GET /api/pin; Vibeshine takes {pin,name}.
e2e_web_pin() {
    # shellcheck disable=SC2016  # expanded by the container shell
    "$E2E_ENGINE" exec -e PIN="$2" -e NAME="${3:-e2e}" -e WEBPORT="${4:-47990}" "$1" sh -c '
        api=https://localhost:$WEBPORT/api/pin; auth="${E2E_USER:-e2e}:${E2E_PASS:-e2e}"; i=0
        while [ $i -lt 80 ]; do
            i=$((i + 1))
            body=$(jq -nc --arg pin "$PIN" --arg name "$NAME" "{pin:\$pin, name:\$name}")
            code=$(curl -sk -u "$auth" -o /tmp/e2e-pin.json -w "%{http_code}" "$api")
            if [ "$code" = 200 ]; then
                body=$(jq -c --arg pin "$PIN" --arg name "$NAME" "select((.pairings // []) | length > 0) | {pin:\$pin, name:\$name, pairing_id:.pairings[-1].id}" /tmp/e2e-pin.json 2>/dev/null)
                [ -n "$body" ] || { sleep 0.3; continue; }
            fi
            r=$(curl -sk -u "$auth" -H "Content-Type: application/json" -d "$body" "$api")
            echo "$r" | jq -e ".status == true or .status == \"true\"" >/dev/null 2>&1 && exit 0
            sleep 0.5
        done
        exit 1'
}

e2e_netcounters() {
    # softnet_stat is machine-wide (per CPU; column 2 = backlog drops, hex)
    "$E2E_ENGINE" exec "$1" cat /proc/net/snmp /proc/net/dev /proc/net/softnet_stat 2>/dev/null | awk '
        function hex(s,   i, v) { v = 0; for (i = 1; i <= length(s); i++) v = v * 16 + index("0123456789abcdef", substr(s, i, 1)) - 1; return v }
        NF >= 9 && $1 ~ /^[0-9a-f]+$/ && length($1) == 8 { sd += hex($2); next }
        $1 == "Udp:" && !h { for (i = 2; i <= NF; i++) k[i] = $i; h = 1; next }
        $1 == "Udp:" && h  { for (i = 2; i <= NF; i++) u[k[i]] = $i }
        $1 == "eth0:"      { rxd = $5; txd = $13 }
        END { printf "udp_in=%d udp_out=%d udp_noports=%d udp_rcvbuf_err=%d udp_in_err=%d udp_sndbuf_err=%d udp_mem_err=%d eth_rx_drop=%d eth_tx_drop=%d softnet_drop=%d\n",
                     u["InDatagrams"], u["OutDatagrams"], u["NoPorts"], u["RcvbufErrors"], u["InErrors"], u["SndbufErrors"], u["MemErrors"], rxd, txd, sd }'
}
e2e_netcounters_diff() {
    awk -v a="$1" -v b="$2" 'BEGIN { n = split(a, x, " "); split(b, y, " ")
        for (i = 1; i <= n; i++) { split(x[i], p, "="); split(y[i], q, "="); printf "%s%s=%d", (i > 1 ? " " : ""), p[1], q[2] - p[2] }
        print "" }'
}

e2e_netcounters_drops() {
    echo "$*" | tr ' ' '\n' | awk -F= '$1 ~ /^(udp_rcvbuf_err|udp_in_err|udp_sndbuf_err|udp_mem_err|eth_rx_drop|eth_tx_drop)$/ { n += $2 } END { print n + 0 }'
}

e2e_host_bitrate() { awk '/Streaming bitrate is/ {v=$NF} END {print v}' "$1"; }

e2e_lock() {
    local d="$E2E_RUN_DIR/locks/$1" n=0 pid
    mkdir -p "$E2E_RUN_DIR/locks"
    until mkdir "$d" 2>/dev/null; do
        pid="$(cat "$d/pid" 2>/dev/null || true)"
        if [ -n "$pid" ] && ! kill -0 "$pid" 2>/dev/null; then rm -rf "$d"; continue; fi
        n=$((n + 1)); [ $n -lt 3000 ] || { echo "e2e_lock $1: held by pid ${pid:-?} for 600 s" >&2; return 1; }
        sleep 0.2
    done
    echo "$$" >"$d/pid"
}
e2e_unlock() { rm -rf "$E2E_RUN_DIR/locks/$1"; }

e2e_skip() { echo "      skip: $*" >&2; echo "$*" >"$E2E_ART/SKIPPED"; exit 77; }

e2e_done() { [ "$E2E_FAILS" -eq 0 ] && exit 0; exit 1; }
