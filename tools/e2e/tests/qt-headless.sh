# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# desc: real moonlight-qt binary (tools/build-qt.sh output), headless: `pair` with a PIN, `list`, `stream <host> Desktop` ~12 s with software decode, SIGTERM -> clean quit, `quit`; asserted from Qt's --debug log. SKIP without a Qt build
#
# The Qt build under test is $E2E_QT_BUILD (default build/qt-moonlight-qt, what
# `tools/build-qt.sh` writes for mine/moonlight-qt). It runs in its own container
# (tools/e2e/qt.Containerfile = the Qt build image + Xvfb) with QT_QPA_PLATFORM=offscreen,
# SDL video on that container's Xvfb (SDL_VIDEODRIVER=x11) and SDL_AUDIODRIVER=dummy.
# E2E_QT_SDL_VIDEODRIVER=dummy reproduces the crash noted below (and shows the failure output).
# Logs: $E2E_ART/qt-{version,pair,list,stream,quit}.log (+ qt-crash-backtrace.log after a crash).
#
# Known moonlight-qt bugs this test reports as "xfail" instead of failing (docs/backlog.md):
#   qt-debug-heartbeat-received   heartbeat says "received +0 ... no video from host" on a healthy stream
#   qt-cli-quit-hang              `moonlight quit <host>` cancels the app but may never exit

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

# qt_xfail BUG DESC CMD...: a check that is expected to fail because of a known product bug.
qt_xfail() {
    local bug="$1" desc="$2"; shift 2
    if "$@" >/dev/null 2>&1; then
        echo "      ok   $desc (backlog $bug looks fixed: make this a hard check)" >&2
    else
        echo "      xfail $desc (known bug, backlog $bug)" >&2
    fi
}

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

# Enter the PIN in the host's web UI, like a person would (runs in the host container, which
# has curl + jq). Newer Sunshine wants the id of the pending pairing; Vibeshine takes {pin,name}.
qt_submit_pin() {
    # shellcheck disable=SC2016  # expanded by the container shell
    "$E2E_ENGINE" exec -e PIN="$2" "$1" sh -c '
        api=https://localhost:47990/api/pin; auth="${E2E_USER:-e2e}:${E2E_PASS:-e2e}"; i=0
        while [ $i -lt 80 ]; do
            i=$((i + 1))
            body="{\"pin\":\"$PIN\",\"name\":\"qt\"}"
            code=$(curl -sk -u "$auth" -o /tmp/qt-pin.json -w "%{http_code}" "$api")
            if [ "$code" = 200 ]; then
                body=$(jq -c --arg pin "$PIN" "select((.pairings // []) | length > 0) | {pin:\$pin, name:\"qt\", pairing_id:.pairings[-1].id}" /tmp/qt-pin.json 2>/dev/null)
                [ -n "$body" ] || { sleep 0.3; continue; }
            fi
            r=$(curl -sk -u "$auth" -H "Content-Type: application/json" -d "$body" "$api")
            echo "$r" | jq -e ".status == true or .status == \"true\"" >/dev/null 2>&1 && exit 0
            sleep 0.5
        done
        exit 1'
}

qt_host_currentgame() {
    e2e_client "$1" serverinfo --https 2>/dev/null | sed -n 's/.*"currentgame": *"\([0-9]*\)".*/\1/p'
}

e2e_test() {
    local build="${E2E_QT_BUILD:-$WS_ROOT/build/qt-moonlight-qt}" base="localhost/moonlight-qt-build:latest"
    local bin img pid rc n pin log totals decoded rendered t0 gone
    bin="$build/app/moonlight"
    [ -x "$bin" ] || e2e_skip "no moonlight-qt build at $build (run tools/build-qt.sh, or set E2E_QT_BUILD)"
    [ "$(cat "$build/.build-mode" 2>/dev/null)" = container ] \
        || e2e_skip "$build is not a container-mode Linux build (tools/build-qt.sh with BUILD_MODE=container)"
    "$E2E_ENGINE" image inspect "$base" >/dev/null 2>&1 || e2e_skip "image $base is missing (tools/build-qt.sh builds it)"

    # --- runtime image + container ---------------------------------------------------------
    img="localhost/e2e-qt:$( { cat "$E2E_DIR/qt.Containerfile"; "$E2E_ENGINE" image inspect -f '{{.Id}}' "$base"; } | cksum | cut -d' ' -f1)"
    if ! "$E2E_ENGINE" image inspect "$img" >/dev/null 2>&1; then
        e2e_log "building $img"
        "$E2E_ENGINE" build -q -t "$img" --build-arg "BASE=$base" -f "$E2E_DIR/qt.Containerfile" "$E2E_DIR/tests" \
            >"$E2E_ART/build-qt-image.log" 2>&1 || { tail -20 "$E2E_ART/build-qt-image.log" >&2; e2e_expect "build $img" false; e2e_done; }
    fi
    QT_CTR="e2e-$E2E_RUN_ID-qt-$E2E_HOST"
    "$E2E_ENGINE" run -d --name "$QT_CTR" --label "e2e.run=$E2E_RUN_ID" --network "$E2E_NET" \
        -v "$bin:/opt/moonlight:ro,z" "$img" \
        sh -c 'mkdir -p /tmp/xdg /tmp/qt-home && chmod 700 /tmp/xdg && exec Xvfb :99 -screen 0 1280x720x24 -nolisten tcp' \
        >/dev/null || { e2e_expect "start Qt container" false; e2e_done; }
    n=0; while ! qt_exec xdpyinfo >/dev/null 2>&1 && [ $n -lt 50 ]; do sleep 0.2; n=$((n + 1)); done
    qt_exec /opt/moonlight --version >"$E2E_ART/qt-version.log" 2>&1 || true
    e2e_log "moonlight-qt: $(grep -v '^$' "$E2E_ART/qt-version.log" | tail -1) ($build)"

    # --- pair: Qt's own pairing code, PIN entered through the host's web API ------------------
    log="$E2E_ART/qt-pair.log"
    pin="$(printf '%04d' $(( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 10000 )))"
    qt_exec /opt/moonlight --debug pair "$E2E_HOST_NAME" --pin "$pin" >"$log" 2>&1 &
    pid=$!
    e2e_expect "PIN accepted by the host's web API" qt_submit_pin "$E2E_HOST_NAME" "$pin"
    # CliPair shows a "paired" dialog and waits for the user; the saved host entry is the result
    n=0; while ! qt_exec grep -q 'srvcert=@ByteArray(-----BEGIN' "$QT_CONF" 2>/dev/null && [ $n -lt 40 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "pair: Qt saved the host with its pinned server certificate" qt_exec grep -q 'srvcert=@ByteArray(-----BEGIN' "$QT_CONF"
    e2e_expect "pair: final HTTPS pairchallenge sent" grep -q 'phrase=pairchallenge' "$log"
    qt_term; qt_wait_exit $pid 15 || qt_exec pkill -KILL -x moonlight || true
    wait $pid 2>/dev/null || true
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$log"; e2e_done; fi

    # --- list: paired HTTPS applist through NvHTTP ------------------------------------------
    rc=0; qt_exec timeout 30 /opt/moonlight list "$E2E_HOST_NAME" >"$E2E_ART/qt-list.log" 2>"$E2E_ART/qt-list.stderr" || rc=$?
    e2e_expect_int "list: exit code" "$rc" -eq 0
    e2e_expect "list: Desktop is in the app list" grep -qx 'Desktop' "$E2E_ART/qt-list.log"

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
    e2e_expect "stream: left on request, not by an unexpected termination" grep -q 'Quit path: leaving stream (exit app afterwards: yes, unexpected termination: no' "$log"
    e2e_expect "stream: connection stopped cleanly" grep -q '\[debug\] Connection stopped in' "$log"
    e2e_expect "stream: Qt application quit" grep -q 'Application is quitting' "$log"
    e2e_expect_int "stream: Qt Critical lines in the log" "$(grep -c 'Qt Critical' "$log")" -eq 0
    qt_xfail qt-debug-heartbeat-received "stream: heartbeat counts received frames / reports status ok" \
        sh -c "grep '\[debug\] heartbeat t=' '$log' | tail -1 | grep -q 'status: ok'"
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 25

    # --- quit: the host app is still running (no --quit-after); end it with Qt's quit command --
    log="$E2E_ART/qt-quit.log"
    qt_exec /opt/moonlight --debug quit "$E2E_HOST_NAME" >"$log" 2>&1 &
    pid=$!
    n=0; while ! grep -q 'Quit response' "$log" && kill -0 $pid 2>/dev/null && [ $n -lt 40 ]; do sleep 0.5; n=$((n + 1)); done
    # Qt only sends /cancel when its own serverinfo poll showed a running app
    e2e_expect "quit: Qt saw the app still running and the host accepted /cancel" grep -q 'Quit response: .*<cancel>1</cancel>' "$log"
    e2e_expect "quit: host reports no running app" test "$(qt_host_currentgame "$E2E_HOST_NAME")" = 0
    gone=1; qt_wait_exit $pid 5 || gone=0
    qt_xfail qt-cli-quit-hang "quit: moonlight exits by itself after the app quit" test "$gone" -eq 1
    if [ "$gone" -eq 0 ]; then qt_term; qt_wait_exit $pid 10 || qt_exec pkill -KILL -x moonlight || true; fi
    wait $pid 2>/dev/null || true
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log"

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    e2e_done
}
