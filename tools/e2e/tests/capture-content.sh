# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# proven: protocol
# groups: timing
# desc: picture content: host screen shows colour bars + a moving marker; the H.264 stream decoded with FFmpeg shows the same colours and the marker moving at the right speed
e2e_test() {
    local v="$E2E_ART/video.json" dump="$E2E_ART/video.h264" rc=0 vrc=0 k
    e2e_expect "test picture shown on the host screen" e2e_pattern_start "$E2E_HOST_NAME"
    e2e_stream "$E2E_HOST_NAME" stream --width 1280 --height 720 --fps 60 \
        -- --formats 0x1 --seconds 6 --min-frames 100 --dump-video "$(_e2e_cpath "$dump")" || rc=$?
    e2e_pattern_stop "$E2E_HOST_NAME"
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$dump" ] || { e2e_expect "video dump written" false; e2e_done; }
    e2e_video_check "$dump" video --fps 60 --tolerance "${E2E_COLOUR_TOLERANCE:-16}" || vrc=$?
    [ -s "$v" ] || { e2e_expect "video check ran (rc=$vrc)" false; e2e_done; }
    e2e_log "video: $(e2e_json "$v" '{k: d.get(k) for k in ("frames_decoded", "max_bar_error", "marker_positions", "marker_travel_widths", "marker_expected_widths")}')"
    e2e_expect "decoded size 1280x720" test "$(e2e_json "$v" '"%sx%s" % (d.get("width"), d.get("height"))')" = 1280x720
    for k in decoded_frames bar_colours marker_visible marker_moves marker_moves_forward marker_speed; do
        e2e_expect "picture check: $k" test "$(e2e_json "$v" "d['checks'].get('$k')")" = True
    done
    e2e_expect_int "e2e_video_check exit code" "$vrc" -eq 0
    [ "$E2E_FAILS" -ne 0 ] || rm -f "$dump"     # keep the dump (and the PNGs) only on failure
    e2e_done
}
