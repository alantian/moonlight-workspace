# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: the netem-reorder profile, checked for audio: common-c's audio RTP queue must wait for reordered packets across FEC blocks instead of concealing or skipping them (commonc-audio-reorder-tolerance)
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    local gaps
    netem_stream_test "delay 20ms 10ms distribution normal rate 1gbit reorder 25% gap 5" "delay 10ms 5ms rate 1gbit" 15
    netem_summary reorder-audio
    netem_expect_alive
    # Measured 2026-12-18 (4 runs per host): 5-9 audio FEC blocks given up, 0-2 gaps in the decoded
    # audio sequence beyond those, 165-188 shards recovered by FEC. Before the fix (vibe 76c028a,
    # upstream master): 214-253 blocks given up, 262-287 gaps (whole 20 ms blocks were also skipped).
    netem_expect audio -ge 2000 "audio packets"
    netem_expect audio_fec_failed -le 40 "audio FEC blocks given up"
    netem_expect audio_fec_recovered -ge 50 "audio shards recovered by FEC"
    # One line per gap in the sequence handed to the decoder: blocks given up (concealed) and blocks skipped
    gaps="$(grep -c 'Network dropped audio data' "$E2E_ART/stream.stderr" 2>/dev/null || true)"
    e2e_expect_int "gaps in the decoded audio sequence" "${gaps:-0}" -le 50
    netem_done
}
