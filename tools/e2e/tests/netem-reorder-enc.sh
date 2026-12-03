# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem-reorder with video encryption (ENCFLG_ALL, what moonlight-qt uses): common-c must still notice the out-of-order packets, which it drops before decryption unless they belong to a skipped frame (commonc-reorder-followup)
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    # The hosts only offer video encryption to LAN clients with lan_encryption_mode >= 1
    # shellcheck disable=SC2034  # read by lib/netem.sh
    NETEM_HOST_ENV="EXTRA_CONF=lan_encryption_mode = 1"
    netem_stream_test "delay 20ms 10ms distribution normal rate 1gbit reorder 25% gap 5" "delay 10ms 5ms rate 1gbit" 15 --encryption all
    netem_summary reorder-enc
    netem_expect_alive
    netem_expect video_encrypted -eq 1 "video encryption negotiated"
    # Same limits as netem-reorder; measured values in docs/E2E.md.
    netem_expect frames -ge 850 "video frames in 15 s"
    netem_expect fps_min -ge 50 "frames in the slowest second"
    netem_expect stall_s -eq 0 "seconds with fewer than 10 frames"
    netem_expect unrecoverable_frames -le 6 "unrecoverable frames"
    netem_expect net_dropped_frames -le 10 "frames lost before the depacketizer"
    netem_expect idr_requests -le 8 "IDR requests"
    netem_expect gap_p99_ms -le 80 "p99 frame gap (ms)"
    netem_expect audio -ge 2000 "audio packets"
    netem_done
}
