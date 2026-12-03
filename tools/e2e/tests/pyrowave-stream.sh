# shellcheck shell=bash
# hosts: vibeshine
# tags: quick
# proven: protocol
# groups: solo lavapipe
# shared-host: no
# desc: Vibeshine PyroWave positive path on Mesa lavapipe (CPU Vulkan, test-only layer): PyroWave negotiated, record-framed frames reassembled by common-c, clean stop
e2e_test() {
    local h f="$E2E_ART/stream.json" rc=0 fmt frames fps="${E2E_PYROWAVE_FPS:-30}" secs=8
    # VIBESHINE_E2E_ALLOW_CPU_VULKAN=1: host/e2e-lavapipe-layer.c lets Vibeshine's PyroWave encoder use
    # lavapipe; frames come from the x11 (RAM) capture and are uploaded to the Vulkan device.
    h="$(e2e_host_start vibeshine "" VIBESHINE_E2E_ALLOW_CPU_VULKAN=1)" || { e2e_expect "lavapipe host starts" false; e2e_done; }
    e2e_pair "$h" || { e2e_expect "pair lavapipe host" false; e2e_done; }
    e2e_pattern_start "$h" || true
    e2e_stream "$h" stream --width 1280 --height 720 --fps "$fps" \
        -- --formats 0x01000001 --bitrate 100000 --pyrowave-fallback-bitrate 8000 \
        --seconds "$secs" --min-frames 1 || rc=$?
    e2e_host_stop "$h"
    e2e_expect "host probe found PyroWave on lavapipe" grep -F "Found PyroWave encoder [Vulkan]" "$E2E_ART/$h.log"
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$f" ] || e2e_done
    e2e_expect "serverinfo advertises SCM_PYROWAVE (0x00800000)" sh -c \
        "test \$(( $(e2e_json "$f" 'd["serverinfo"].get("ServerCodecModeSupport","0")') & 0x00800000 )) -ne 0"
    fmt="$(e2e_json "$f" 'd["stream"].get("negotiated_format","")')"
    e2e_expect "negotiated PyroWave 4:2:0 8-bit (0x1000000), not the H.264 fallback (got $fmt)" test "$fmt" = 0x1000000
    e2e_expect "decoder set up for PyroWave 1280x720" test \
        "$(e2e_json "$f" 'd["stream"].get("setup_format","")') $(e2e_json "$f" 'd["stream"].get("setup_size","")')" = "0x1000000 1280x720"
    e2e_expect "host encoder ready on Vulkan" grep -F "PyroWave encoder ready (Linux Vulkan)" "$E2E_ART/$h.log"
    e2e_expect "no host PyroWave errors" sh -c "! grep -E 'Error: PyroWave' '$E2E_ART/$h.log'"
    # frames reassembled by common-c (lavapipe sustains 30 fps at 720p on the devbox; ask for half)
    frames="$(e2e_json "$f" 'd["stream"].get("frames","")')"
    e2e_log "PyroWave: $frames frames in ${secs}s ($(( frames / secs )) fps), $(e2e_json "$f" '"%s..%s bytes/frame, %s record starts, %s lost buffers" % tuple(d["stream"].get(k) for k in ("min_frame_bytes", "max_frame_bytes", "record_starts", "lost_buffers"))')"
    e2e_expect_int "video frames (>= half of ${fps} fps for ${secs} s)" "$frames" -ge $(( fps * secs / 2 ))
    e2e_expect_int "every PyroWave frame is independent (frame type IDR)" "$(e2e_json "$f" 'd["stream"].get("idr","")')" -eq "$frames"
    e2e_expect_int "every frame announces its critical packets (Vibeshine frame header)" "$(e2e_json "$f" 'd["stream"].get("critical_frames","")')" -eq "$frames"
    e2e_expect_int "record framing: record-start buffers (>= 1 per frame)" "$(e2e_json "$f" 'd["stream"].get("record_starts","")')" -ge "$frames"
    e2e_expect_int "smallest frame (bytes; a real 720p wavelet frame, not an empty one)" "$(e2e_json "$f" 'd["stream"].get("min_frame_bytes","")')" -ge 20000
    e2e_expect_int "no lost packets on the local network (BUFFER_TYPE_LOST buffers)" "$(e2e_json "$f" 'd["stream"].get("lost_buffers","")')" -eq 0
    e2e_expect_int "audio packets" "$(e2e_json "$f" 'd["stream"].get("audio","")')" -ge 100
    # clean stop: no early termination, the host saw the client leave and ended the session
    e2e_expect_int "no early termination" "$(e2e_json "$f" 'd["stream"].get("terminated","")')" -eq 0
    e2e_expect "host: client disconnected and session ended" sh -c "grep -q 'CLIENT DISCONNECTED' '$E2E_ART/$h.log' && grep -q 'Session ended' '$E2E_ART/$h.log'"
    e2e_done
}
