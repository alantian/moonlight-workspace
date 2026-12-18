# shellcheck shell=bash
# hosts: vibeshine
# tags: quick
# proven: protocol
# groups: solo lavapipe
# shared-host: no
# desc: Vibeshine PyroWave positive path on Mesa lavapipe (CPU Vulkan, test-only layer): PyroWave negotiated, record-framed frames reassembled by common-c, clean stop
e2e_test() {
    local h f="$E2E_ART/stream.json" rc=0 fmt frames fps="${E2E_PYROWAVE_FPS:-30}" secs=8 c0 c1 h0 h1 cn hn lost tailf tailb interiorb logged otherp allowed
    # VIBESHINE_E2E_ALLOW_CPU_VULKAN=1: host/e2e-lavapipe-layer.c lets Vibeshine's PyroWave encoder use
    # lavapipe; frames come from the x11 (RAM) capture and are uploaded to the Vulkan device.
    h="$(e2e_host_start vibeshine "" VIBESHINE_E2E_ALLOW_CPU_VULKAN=1)" || { e2e_expect "lavapipe host starts" false; e2e_done; }
    e2e_pair "$h" || { e2e_expect "pair lavapipe host" false; e2e_done; }
    # the picture must be up before the stream starts: without it the host encodes the entrypoint's
    # changing root colours (5-9 kB frames instead of about 90 kB)
    e2e_expect "test picture shown on the host screen" e2e_pattern_start "$h"
    # packet-drop counters of both network namespaces around the stream (see the loss checks below)
    c0="$(e2e_netcounters "$E2E_CLIENT")"; h0="$(e2e_netcounters "$h")"
    e2e_stream "$h" stream --width 1280 --height 720 --fps "$fps" \
        -- --formats 0x01000001 --bitrate 100000 --pyrowave-fallback-bitrate 8000 \
        --seconds "$secs" --min-frames 1 --verbose || rc=$?
    c1="$(e2e_netcounters "$E2E_CLIENT")"; h1="$(e2e_netcounters "$h")"
    e2e_expect "test picture still on the screen after the stream ($(e2e_pattern_state "$h"))" \
        e2e_host_exec "$h" sh -c 'ps -o stat= -C e2e-xapp | grep -v Z'
    cn="$(e2e_netcounters_diff "$c0" "$c1")"; hn="$(e2e_netcounters_diff "$h0" "$h1")"
    e2e_log "client net: $cn"
    e2e_log "host net:   $hn"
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
    e2e_log "PyroWave: $frames frames in ${secs}s ($(( frames / secs )) fps), $(e2e_json "$f" '"%s..%s bytes/frame, %s record starts, %s lost buffers" % tuple(d["stream"].get(k) for k in ("min_frame_bytes", "max_frame_bytes", "record_starts", "lost_buffers"))'), late tails $(e2e_json "$f" 'd["stream"].get("lost_tail_frames")')/$(e2e_json "$f" 'd["stream"].get("lost_tail_buffers")'), interior $(e2e_json "$f" 'd["stream"].get("lost_interior_buffers")'), logged other $(e2e_json "$f" 'd["stream"].get("partial_other_packets")')"
    e2e_expect_int "video frames (>= half of ${fps} fps for ${secs} s)" "$frames" -ge $(( fps * secs / 2 ))
    e2e_expect_int "every PyroWave frame is independent (frame type IDR)" "$(e2e_json "$f" 'd["stream"].get("idr","")')" -eq "$frames"
    e2e_expect_int "every frame announces its critical packets (Vibeshine frame header)" "$(e2e_json "$f" 'd["stream"].get("critical_frames","")')" -eq "$frames"
    e2e_expect_int "record framing: record-start buffers (>= 1 per frame)" "$(e2e_json "$f" 'd["stream"].get("record_starts","")')" -ge "$frames"
    e2e_expect_int "smallest frame (bytes; a real 720p wavelet frame, not an empty one)" "$(e2e_json "$f" 'd["stream"].get("min_frame_bytes","")')" -ge 20000
    # Loss. Every frame is about 65 UDP packets without FEC, so any lost packet shows. A frame whose last
    # packets have not arrived 3 ms after the previous one is delivered without them ("tail silence",
    # common-c's PYROWAVE_TAIL_SILENCE_US) and those packets are discarded silently when they come. On
    # this CPU-only host Vibeshine's 1 ms pacing sleeps overshoot that on a busy machine (it can't raise
    # its thread priority in the container): packet captures showed every such "loss" to be late packets
    # of whole 10-packet pacing groups, with no drop anywhere in the kernel (docs/E2E.md).
    # What the checks cover: any kernel drop; any hole that is not one run of LOST buffers at the very
    # end of a frame (e2e-stream looks at each frame's buffer list, not at common-c's log reason, which
    # says "tail" whenever the last packet is missing); holes common-c delivered at the next block/frame
    # boundary; and late tails on more than max(2, 5 %) of the frames (a systematic tail cut, e.g. every
    # frame). common-c has no record of the late packets it discards, so a tail that was really lost
    # in the network looks the same as a late one: a regression cutting a few % of tails is not caught.
    lost="$(e2e_json "$f" 'd["stream"].get("lost_buffers","")')"
    tailf="$(e2e_json "$f" 'd["stream"].get("lost_tail_frames","")')"
    tailb="$(e2e_json "$f" 'd["stream"].get("lost_tail_buffers","")')"
    interiorb="$(e2e_json "$f" 'd["stream"].get("lost_interior_buffers","")')"
    logged="$(e2e_json "$f" 'int(d["stream"].get("partial_tail_packets",0)) + int(d["stream"].get("partial_other_packets",0))')"
    otherp="$(e2e_json "$f" 'd["stream"].get("partial_other_packets","")')"
    allowed=$(( frames / 20 )); [ "$allowed" -ge 2 ] || allowed=2
    e2e_expect_int "no packet dropped by the kernel (client: $cn; host: $hn)" "$(e2e_netcounters_drops "$cn $hn")" -eq 0
    e2e_expect_int "no lost packets inside a frame (LOST buffers not in one run at the frame's end)" "$interiorb" -eq 0
    e2e_expect_int "no holes delivered at the next block / frame boundary (common-c log)" "$otherp" -eq 0
    e2e_expect "every lost buffer is in a frame tail and logged by common-c ($lost lost, $tailb in tails, $logged logged)" \
        sh -c "test '$lost' = '$tailb' && test '$lost' = '$logged'"
    e2e_expect_int "frames delivered without a late tail (host pacing stall > 3 ms; at most max(2, 5 % of $frames))" "${tailf:-x}" -le "$allowed"
    e2e_expect_int "audio packets" "$(e2e_json "$f" 'd["stream"].get("audio","")')" -ge 100
    # clean stop: no early termination, the host saw the client leave and ended the session
    e2e_expect_int "no early termination" "$(e2e_json "$f" 'd["stream"].get("terminated","")')" -eq 0
    e2e_expect "host: client disconnected and session ended" sh -c "grep -q 'CLIENT DISCONNECTED' '$E2E_ART/$h.log' && grep -q 'Session ended' '$E2E_ART/$h.log'"
    e2e_done
}
