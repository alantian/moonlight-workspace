# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# skip-proven: never
# desc: H.264 session 10 s: video frames + Opus audio arrive, negotiated format/size match
e2e_test() {
    local f="$E2E_ART/stream.json" rc=0
    e2e_stream "$E2E_HOST_NAME" stream --width 1280 --height 720 --fps 60 \
        -- --formats 0x1 --seconds 10 --min-frames 200 --min-audio 100 || rc=$?
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$f" ] || e2e_done
    e2e_expect_int "video frames in 10 s" "$(e2e_json "$f" 'd["stream"].get("frames","")')" -ge 200
    e2e_expect_int "audio packets in 10 s" "$(e2e_json "$f" 'd["stream"].get("audio","")')" -ge 100
    e2e_expect_int "IDR frames" "$(e2e_json "$f" 'd["stream"].get("idr","")')" -ge 1
    e2e_expect "negotiated H.264 (0x1)" test "$(e2e_json "$f" 'd["stream"].get("negotiated_format")')" = 0x1
    e2e_expect "decoder setup 1280x720" test "$(e2e_json "$f" 'd["stream"].get("setup_size")')" = 1280x720
    e2e_expect "no early termination" test "$(e2e_json "$f" 'd["stream"].get("terminated")')" = 0
    e2e_done
}
