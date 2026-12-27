# shellcheck shell=bash
# hosts: vibeshine
# tags: quick
# groups: lavapipe
# shared-host: no
# client: qt
# desc: real moonlight-qt decodes PyroWave: dedicated Vibeshine on lavapipe (test-only layer), Qt `stream --video-codec PyroWave` with its Vulkan (libplacebo) renderer on lavapipe (PLVK_ALLOW_SOFTWARE=1); heartbeats must decode + render. SKIP without a Qt build
#
# Host: like tests/pyrowave-stream.sh (VIBESHINE_E2E_ALLOW_CPU_VULKAN=1, host/e2e-lavapipe-layer.c).
# Client: the Qt container of tests/qt-headless.sh (whose helpers this file reuses) with Mesa lavapipe;
# moonlight-qt's own PLVK_ALLOW_SOFTWARE=1 lets its Vulkan renderer use a CPU device.
# Mode: 1280x720 at $E2E_PYROWAVE_FPS (default 30), the rate lavapipe sustains on both ends.
# Logs: $E2E_ART/qt-{version,pair,stream}.log, the host log.

# shellcheck source=qt-headless.sh
. "$E2E_DIR/tests/qt-headless.sh"

e2e_test() {
    local h pid rc n log totals decoded rendered gone win fps="${E2E_PYROWAVE_FPS:-30}" min
    qt_container_start
    h="$(e2e_host_start vibeshine "" VIBESHINE_E2E_ALLOW_CPU_VULKAN=1)" || { e2e_expect "lavapipe host starts" false; e2e_done; }
    qt_pair "$h"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; e2e_done; fi
    e2e_pattern_start "$h" || true

    log="$E2E_ART/qt-stream.log"
    # explicit bitrate: Qt's PyroWave default for 720p30 is far above what the host's budget uses anyway
    set -- /opt/moonlight --debug stream "$h" Desktop --720 --fps "$fps" --bitrate 100000 \
        --video-codec PyroWave --display-mode windowed --no-vsync --no-quit-after
    # Use the X screen dimensions. Xvfb can expose a 1280x1024 RandR mode on a
    # 1280x720 screen, placing the centred SDL window partly below the grab.
    "$E2E_ENGINE" exec -e SDL_VIDEO_X11_XRANDR=0 -e PLVK_ALLOW_SOFTWARE=1 -e HOME="$QT_HOME" -e XDG_RUNTIME_DIR=/tmp/xdg -e DISPLAY=:99 \
        -e QT_QPA_PLATFORM=offscreen -e SDL_VIDEODRIVER=x11 -e SDL_AUDIODRIVER=dummy "$QT_CTR" "$@" >"$log" 2>&1 &
    pid=$!
    # Once the first heartbeat is in, record 4 s of the Qt window (what Qt decoded and rendered).
    # Without a window manager SDL keeps the window centred at the size of the renderer's output
    # (1024x576 on this 1280x720 screen); the "render formats" log line gives that size.
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt 1 ] && kill -0 $pid 2>/dev/null && [ $n -lt 60 ]; do sleep 0.5; n=$((n + 1)); done
    win="$(sed -n 's/.*PyroWave render formats: .* output [a-z0-9]* \([0-9]*x[0-9]*\) .*/\1/p' "$log" | tail -1)"
    if [ -n "$win" ]; then
        # Raw H.264 has no capture timestamps. Pin the output rate to the
        # checker’s sampling rate instead of letting FFmpeg estimate it.
        qt_exec ffmpeg -nostdin -loglevel error -y -f x11grab -framerate "$fps" -video_size "$win" \
            -i ":99+$(( (1280 - ${win%x*}) / 2 )),$(( (720 - ${win#*x}) / 2 ))" -t 4 \
            -r "$fps" -fps_mode cfr -c:v libx264 -preset ultrafast -qp 0 -pix_fmt yuv444p -f h264 /tmp/screen.h264 >"$E2E_ART/qt-grab.log" 2>&1 || true
        "$E2E_ENGINE" cp "$QT_CTR:/tmp/screen.h264" "$E2E_ART/qt-screen.h264" >/dev/null 2>&1 || true
    fi
    n=0; while [ "$(grep -c '\[debug\] heartbeat t=' "$log")" -lt 2 ] && kill -0 $pid 2>/dev/null && [ $n -lt 90 ]; do sleep 0.5; n=$((n + 1)); done
    e2e_expect "stream: still running after two heartbeats" kill -0 $pid
    qt_term
    gone=1; qt_wait_exit $pid 20 || { gone=0; qt_exec pkill -KILL -x moonlight || true; }
    rc=0; wait $pid 2>/dev/null || rc=$?
    e2e_host_stop "$h"
    e2e_expect_int "stream: exits within 20 s of SIGTERM" "$gone" -eq 1
    e2e_expect_int "stream: exit code" "$rc" -eq 0
    e2e_log "stream: $(grep -o "Renderer '[^']*' chosen" "$log" | tail -1); $(grep '\[debug\] heartbeat t=' "$log" | tail -1 | cut -c1-200)"

    e2e_expect "host: PyroWave encoder ready on Vulkan (lavapipe)" grep -F "PyroWave encoder ready (Linux Vulkan)" "$E2E_ART/$h.log"
    e2e_expect "stream: connection started (1280x720x$fps PyroWave 0x1000000)" grep -q "Video stream is 1280x720x$fps (format 0x1000000)" "$log"
    e2e_expect "stream: PyroWave renderer chosen" grep -qi "Renderer '[^']*' chosen" "$log"
    e2e_expect_int "stream: heartbeats" "$(grep -c '\[debug\] heartbeat t=' "$log")" -ge 2
    e2e_expect_int "stream: heartbeat intervals without decoded frames" "$(grep '\[debug\] heartbeat t=' "$log" | grep -c 'decoded +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals without rendered frames" "$(grep '\[debug\] heartbeat t=' "$log" | grep -c 'rendered +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals not reporting status ok" "$(grep '\[debug\] heartbeat t=' "$log" | grep -vc 'status: ok$')" -eq 0
    totals="$(grep '\[debug\] Streaming heartbeat stopped' "$log" | tail -1)"
    decoded="$(echo "$totals" | sed -n 's/.* decoded \([0-9]*\),.*/\1/p')"
    rendered="$(echo "$totals" | sed -n 's/.* rendered \([0-9]*\),.*/\1/p')"
    min=$(( fps * 10 / 4 ))   # 10 s at a quarter of the requested rate
    e2e_expect_int "stream: frames decoded" "$decoded" -ge "$min"
    e2e_expect_int "stream: frames rendered" "$rendered" -ge "$min"
    e2e_expect "stream: left on request, not by an unexpected termination" grep -q 'Quit path: leaving stream (exit app afterwards: yes, unexpected termination: no' "$log"
    e2e_expect "stream: connection stopped cleanly" grep -q '\[debug\] Connection stopped in' "$log"
    e2e_expect_int "stream: Qt Critical lines in the log" "$(grep -c 'Qt Critical' "$log")" -eq 0
    # the picture Qt decoded and rendered is the host's test pattern (bars within 16/255, marker visible,
    # moving forward at the right speed)
    if [ -s "$E2E_ART/qt-screen.h264" ]; then
        e2e_video_check "$E2E_ART/qt-screen.h264" qt-screen-check --fps "$fps" --skip 0 --min-frames $(( fps * 3 )) || true
        e2e_log "screen: $(e2e_json "$E2E_ART/qt-screen-check.json" '"%d frames, bar error %s, marker %s/%s widths" % (d.get("frames_decoded", 0), d.get("max_bar_error"), d.get("marker_travel_widths"), d.get("marker_expected_widths"))' 2>/dev/null)"
        for c in decoded_frames bar_colours marker_visible marker_moves marker_moves_forward marker_speed; do
            e2e_expect "screen: $c" test "$(e2e_json "$E2E_ART/qt-screen-check.json" "d['checks'].get('$c')" 2>/dev/null)" = True
        done
    else
        e2e_expect "screen: recorded the Qt window (size from the 'render formats' log line; see qt-grab.log)" false
    fi
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 30

    "$E2E_ENGINE" logs "$QT_CTR" >"$E2E_ART/qt-container.log" 2>&1 || true
    "$E2E_ENGINE" rm -f -t 2 "$QT_CTR" >/dev/null 2>&1 || true
    e2e_done
}
