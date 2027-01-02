# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# client: qt
# desc: real moonlight-qt binary (tools/build-qt.sh output), headless: `pair` with a PIN, `list`, `stream <host> Desktop` ~12 s with software decode, SIGTERM -> clean quit, `quit`; asserted from Qt's --debug log. SKIP without a Qt build
#
# The Qt build under test is $E2E_QT_BUILD (default build/qt-moonlight-qt, what
# `tools/build-qt.sh` writes for mine/moonlight-qt). It runs in its own container
# (tools/e2e/qt.Containerfile = the Qt build image + Xvfb) with QT_QPA_PLATFORM=offscreen,
# SDL video on that container's Xvfb (SDL_VIDEODRIVER=x11) and SDL_AUDIODRIVER=dummy.
# E2E_QT_SDL_VIDEODRIVER=dummy shows the failure output (no renderer works on SDL's dummy driver;
# before backlog qt-plvk-novulkan-crash it was a SIGSEGV in PlVkRenderer::initialize).
# Logs: $E2E_ART/qt-{version,pair,list,stream,quit}.log (+ qt-crash-backtrace.log after a crash,
# qt-pair-diag.log when pairing saved no server certificate).
# Regression checks for bugs this test found (docs/backlog.md): qt-debug-heartbeat-received
# (heartbeat "received +0 ... no video from host"), qt-cli-quit-hang (`quit` never exited).

QT_HOME=/tmp/qt-home
QT_CONF="$QT_HOME/.config/Moonlight Game Streaming Project/Moonlight.conf"
QT_CTR=""

qt_exec() {
    "$E2E_ENGINE" exec -e HOME="$QT_HOME" -e XDG_RUNTIME_DIR=/tmp/xdg -e DISPLAY=:99 \
        -e QT_QPA_PLATFORM=offscreen -e SDL_VIDEODRIVER="${E2E_QT_SDL_VIDEODRIVER:-x11}" -e SDL_AUDIODRIVER=dummy \
        -e LIBGL_ALWAYS_SOFTWARE=1 "$QT_CTR" "$@"
}

# qt_tail FILE: the end of a Qt log without the per-port wake-on-LAN noise
qt_tail() { grep -v 'Sent WoL packet' "$1" 2>/dev/null | tail -"${2:-15}" | cut -c1-300 | sed 's/^/        | /' >&2; }

# qt_wait_exit PID SECONDS: 0 once the background job PID has ended
qt_wait_exit() {
    local n=$(( $2 * 2 ))
    while [ "$n" -gt 0 ]; do
        kill -0 "$1" 2>/dev/null || return 0
        sleep 0.5; n=$((n - 1))
    done
    return 1
}

qt_term() { qt_exec pkill -TERM -x moonlight >/dev/null 2>&1 || true; }

qt_submit_pin() { e2e_web_pin "$1" "$2" qt; }

qt_host_currentgame() {
    e2e_client "$1" serverinfo --https 2>/dev/null | sed -n 's/.*"currentgame": *"\([0-9]*\)".*/\1/p'
}

# qt_container_start: SKIP without a usable Qt build; else build the runtime image and start the
# Qt container (QT_CTR, Xvfb inside) on the run's network. Also used by tests/qt-pyrowave.sh.
qt_container_start() {
    local build="${E2E_QT_BUILD:-$WS_ROOT/build/qt-moonlight-qt}" base="localhost/moonlight-qt-build:latest"
    local bin img n
    bin="$build/app/moonlight"
    [ -x "$bin" ] || e2e_skip "no moonlight-qt build at $build (run tools/build-qt.sh, or set E2E_QT_BUILD)"
    [ "$(cat "$build/.build-mode" 2>/dev/null)" = container ] \
        || e2e_skip "$build is not a container-mode Linux build (tools/build-qt.sh with BUILD_MODE=container)"
    "$E2E_ENGINE" image inspect "$base" >/dev/null 2>&1 || e2e_skip "image $base is missing (tools/build-qt.sh builds it)"

    img="localhost/e2e-qt:$( { cat "$E2E_DIR/qt.Containerfile"; "$E2E_ENGINE" image inspect -f '{{.Id}}' "$base"; } | cksum | cut -d' ' -f1)"
    # (several Qt tests of a run may start at once: one builds, the others wait for it)
    e2e_lock qt-image || { e2e_expect "image build lock" false; e2e_done; }
    if ! "$E2E_ENGINE" image inspect "$img" >/dev/null 2>&1; then
        e2e_log "building $img"
        "$E2E_ENGINE" build -q -t "$img" --build-arg "BASE=$base" -f "$E2E_DIR/qt.Containerfile" "$E2E_DIR/tests" \
            >"$E2E_ART/build-qt-image.log" 2>&1 || { tail -20 "$E2E_ART/build-qt-image.log" >&2; e2e_unlock qt-image; e2e_expect "build $img" false; e2e_done; }
    fi
    e2e_unlock qt-image
    QT_CTR="e2e-$E2E_RUN_ID-qt-$E2E_HOST-$(basename "$E2E_ART")"
    # (SYS_PTRACE: gdb may attach to a hung moonlight, qt_pair_diag)
    # shellcheck disable=SC2086  # E2E_LOG_ARGS (lib/e2e.sh) is a word list
    "$E2E_ENGINE" run -d --name "$QT_CTR" --label "e2e.run=$E2E_RUN_ID" --network "$E2E_NET" --cap-add SYS_PTRACE $E2E_LOG_ARGS \
        -v "$bin:/opt/moonlight:ro,z" "$img" \
        sh -c 'mkdir -p /tmp/xdg /tmp/qt-home && chmod 700 /tmp/xdg && exec Xvfb :99 -screen 0 1280x720x24 -nolisten tcp' \
        >/dev/null || { e2e_expect "start Qt container" false; e2e_done; }
    n=0; while ! qt_exec xdpyinfo >/dev/null 2>&1 && [ $n -lt 50 ]; do sleep 0.2; n=$((n + 1)); done
    qt_exec /opt/moonlight --version >"$E2E_ART/qt-version.log" 2>&1 || true
    e2e_log "moonlight-qt: $(grep -v '^$' "$E2E_ART/qt-version.log" | tail -1) ($build)"
}

# qt_pair HOST: Qt's own pairing code, PIN entered through the host's web API (records checks)
qt_pair() {
    local log="$E2E_ART/qt-pair.log" pin pid n rc=0
    pin="$(printf '%04d' $(( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 10000 )))"
    qt_exec /opt/moonlight --debug pair "$1" --pin "$pin" >"$log" 2>&1 &
    pid=$!
    e2e_expect "PIN accepted by the host's web API" qt_submit_pin "$1" "$pin"
    # CliPair shows a "paired" dialog and waits for the user; the saved host entry is the result
    n=0; while ! qt_exec grep -q 'srvcert=@ByteArray(-----BEGIN' "$QT_CONF" 2>/dev/null && [ $n -lt 40 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "pair: Qt saved the host with its pinned server certificate" qt_exec grep -q 'srvcert=@ByteArray(-----BEGIN' "$QT_CONF"
    qt_exec grep -q 'srvcert=@ByteArray(-----BEGIN' "$QT_CONF" 2>/dev/null || qt_pair_diag "$log"
    e2e_expect "pair: final HTTPS challenge accepted" grep -Eq 'Pairing finished with result paired|phrase=pairchallenge' "$log"
    qt_term; qt_wait_exit $pid 15 || qt_exec pkill -KILL -x moonlight || true
    wait $pid 2>/dev/null || rc=$?
    [ "$rc" -eq 0 ] || e2e_log "pair: moonlight exited with status $rc"
}

# qt_pair_diag LOG: the pinned certificate never reached Moonlight.conf (rare flake, backlog
# qt-pair-flake-diagnostics). While moonlight still runs, write $E2E_ART/qt-pair-diag.log: its
# Moonlight.conf (without the client identity), per-thread state/wchan and a gdb backtrace of every
# thread (needs the container's SYS_PTRACE capability), and print the pairing lines of LOG.
qt_pair_diag() {
    local diag="$E2E_ART/qt-pair-diag.log" mpid
    mpid="$(qt_exec pgrep -x moonlight 2>/dev/null | head -1)"
    {
        echo "== moonlight pid: ${mpid:-not running}"
        echo "== Moonlight.conf (client certificate/key/uniqueid omitted)"
        qt_exec sh -c 'grep -vE "^(certificate|key|uniqueid)=" "$1" 2>&1' sh "$QT_CONF" | cut -c1-300
        if [ -n "$mpid" ]; then
            echo "== threads (tid comm state wchan)"
            qt_exec sh -c 'for t in /proc/$1/task/*; do echo "$(basename "$t") $(cat "$t/comm") $(sed -n "s/^State:[[:space:]]*//p" "$t/status") $(cat "$t/wchan" 2>/dev/null)"; done' sh "$mpid"
            echo "== gdb: thread apply all bt"
            qt_exec timeout 90 gdb -q -batch -p "$mpid" -ex 'thread apply all bt' 2>&1
        fi
    } >"$diag" 2>&1
    e2e_log "pair: no pinned certificate saved; diagnostics in $diag"
    grep -E 'Pairing|pairing|host list|phrase=pairchallenge' "$1" | cut -c1-300 | sed 's/^/        | /' >&2
}

# qt_stream_checks LOG EXIT_APP: the assertions on the --debug log of
# `stream <host> Desktop --720 --fps 60 --video-codec H.264 --video-decoder software` that ran for two
# heartbeats and was then asked to quit. EXIT_APP: the expected "exit app afterwards" of the quit
# path (yes after SIGTERM; no after a window close, tests/qt-windows.sh). Also used by qt-windows.sh.
qt_stream_checks() {
    local log="$1" totals decoded rendered
    e2e_expect "stream: connection started (1280x720x60 H.264)" grep -q 'Video stream is 1280x720x60 (format 0x1)' "$log"
    e2e_expect "stream: software decoder in use" grep -q '\[debug\] stream: .*decoder software' "$log"
    e2e_expect "stream: a renderer was chosen" grep -q "Renderer '[^']*' chosen" "$log"
    e2e_expect "stream: audio arrived" grep -q 'Received first audio packet' "$log"
    # every heartbeat interval decoded and rendered frames (the stream never stalled)
    e2e_expect_int "stream: heartbeats" "$(grep -c '\[debug\] heartbeat t=' "$log")" -ge 2
    e2e_expect_int "stream: heartbeat intervals without decoded frames" "$(grep '\[debug\] heartbeat t=' "$log" | grep -c 'decoded +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals without rendered frames" "$(grep '\[debug\] heartbeat t=' "$log" | grep -c 'rendered +0 ')" -eq 0
    totals="$(grep '\[debug\] Streaming heartbeat stopped' "$log" | tail -1)"
    decoded="$(echo "$totals" | sed -n 's/.* decoded \([0-9]*\),.*/\1/p')"
    rendered="$(echo "$totals" | sed -n 's/.* rendered \([0-9]*\),.*/\1/p')"
    e2e_expect_int "stream: frames decoded" "$decoded" -ge 300
    e2e_expect_int "stream: frames rendered" "$rendered" -ge 200
    e2e_expect "stream: left on request, not by an unexpected termination" grep -q "Quit path: leaving stream (exit app afterwards: $2, unexpected termination: no" "$log"
    e2e_expect "stream: connection stopped cleanly" grep -q '\[debug\] Connection stopped in' "$log"
    e2e_expect "stream: Qt application quit" grep -q 'Application is quitting' "$log"
    e2e_expect_int "stream: Qt Critical lines in the log" "$(grep -c 'Qt Critical' "$log")" -eq 0
    # every heartbeat interval counted received frames and ended "status: ok" (qt-debug-heartbeat-received)
    e2e_expect_int "stream: heartbeat intervals without received frames" "$(grep '\[debug\] heartbeat t=' "$log" | grep -c 'received +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals not reporting status ok" "$(grep '\[debug\] heartbeat t=' "$log" | grep -vc 'status: ok$')" -eq 0
}

e2e_test() { qt_headless_session; }

qt_headless_session() {
    local pid rc n log t0 gone
    qt_container_start

    # --- pair ------------------------------------------------------------------------------
    qt_pair "$E2E_HOST_NAME"
    log="$E2E_ART/qt-pair.log"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$log"; e2e_done; fi

    # --- list: paired HTTPS applist through NvHTTP ------------------------------------------
    rc=0; qt_exec timeout 30 /opt/moonlight list "$E2E_HOST_NAME" >"$E2E_ART/qt-list.log" 2>"$E2E_ART/qt-list.stderr" || rc=$?
    e2e_expect_int "list: exit code" "$rc" -eq 0
    e2e_expect "list: Desktop is in the app list" grep -qx 'Desktop' "$E2E_ART/qt-list.log"

    # Keep stdout machine-readable even when progress messages are requested.
    rc=0
    qt_exec timeout 30 /opt/moonlight list --verbose --json "$E2E_HOST_NAME" \
        >"$E2E_ART/qt-list.json" 2>"$E2E_ART/qt-list-json.stderr" || rc=$?
    e2e_expect_int "list --json: exit code" "$rc" -eq 0
    e2e_expect "list --json: one host and Desktop in a single JSON line" python3 -c '
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    line, = f
data = json.loads(line)
host = data["host"]
desktop = any(a["name"] == "Desktop" and type(a["id"]) is int for a in data["apps"])
sys.exit(0 if data["schema"] == 1 and host["uuid"] and host["name"] and desktop else 1)
' "$E2E_ART/qt-list.json"

    # --- stream ---------------------------------------------------------------------------
    log="$E2E_ART/qt-stream.log"
    set -- /opt/moonlight --debug stream "$E2E_HOST_NAME" Desktop --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after
    qt_exec "$@" >"$log" 2>&1 &
    pid=$!
    # two 5 s heartbeats = at least 10 s of streaming
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt 2 ] && kill -0 $pid 2>/dev/null && [ $n -lt 90 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "stream: still running after two heartbeats" kill -0 $pid
    t0=$(date +%s); qt_term
    gone=1; qt_wait_exit $pid 20 || { gone=0; qt_exec pkill -KILL -x moonlight || true; }
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_expect_int "stream: exits within 20 s of SIGTERM" "$gone" -eq 1
    e2e_expect_int "stream: exit code" "$rc" -eq 0
    e2e_log "stream: quit took $(( $(date +%s) - t0 ))s; $(grep -o "Renderer '[^']*' chosen" "$log" | tail -1); $(grep -o 'Rendering frame rate: .*' "$log" | tail -1)"
    case $rc in 134|139)  # SIGABRT / SIGSEGV: run it again under gdb for a backtrace
        qt_exec timeout 90 gdb -q -batch -ex run -ex bt --args "$@" >"$E2E_ART/qt-crash-backtrace.log" 2>&1 || true
        sed -n '/received signal/,$p' "$E2E_ART/qt-crash-backtrace.log" | head -12 | cut -c1-300 | sed 's/^/        | /' >&2 ;;
    esac

    qt_stream_checks "$log" yes
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 25

    # --- quit: the host app is still running (no --quit-after); end it with Qt's quit command --
    log="$E2E_ART/qt-quit.log"
    qt_exec /opt/moonlight --debug quit "$E2E_HOST_NAME" >"$log" 2>&1 &
    pid=$!
    n=0; while ! grep -q 'Quit response' "$log" && kill -0 $pid 2>/dev/null && [ $n -lt 40 ]; do sleep 0.5; n=$((n + 1)); done
    # Qt only sends /cancel when its own serverinfo poll showed a running app
    e2e_expect "quit: Qt saw the app still running and the host accepted /cancel" grep -Eq 'Executing request: "/cancel"|Quit response: .*<cancel>1</cancel>' "$log"
    e2e_expect "quit: host reports no running app" test "$(qt_host_currentgame "$E2E_HOST_NAME")" = 0
    gone=1; qt_wait_exit $pid 5 || gone=0
    e2e_expect_int "quit: moonlight exits by itself after the app quit (qt-cli-quit-hang)" "$gone" -eq 1
    if [ "$gone" -eq 0 ]; then qt_term; qt_wait_exit $pid 10 || qt_exec pkill -KILL -x moonlight || true; fi
    wait $pid 2>/dev/null || true
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log"

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f "$QT_CTR" >/dev/null 2>&1 || true
    e2e_done
}
