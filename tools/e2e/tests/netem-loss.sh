# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem 5 % random packet loss each way, 10 s 720p60: video FEC recovers the lost packets (frames recovered > 0, unrecoverable / IDR requests <= 5), 60 fps holds, no termination
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    netem_stream_test "loss 5%" "loss 5%" 10
    netem_summary loss5
    netem_expect_alive
    netem_expect down_dropped -ge 100 "netem dropped host->client packets (impairment active)"
    netem_expect frames -ge 570 "video frames in 10 s (60 fps = 600)"
    netem_expect fps_min -ge 50 "slowest second (frames)"
    netem_expect fec_recovered_frames -ge 5 "frames repaired by video FEC"
    netem_expect unrecoverable_frames -le 5 "unrecoverable frames"
    netem_expect net_dropped_frames -le 10 "frames lost before the depacketizer"
    netem_expect idr_requests -le 5 "IDR requests"
    netem_expect gap_p99_ms -le 34 "99th percentile frame gap (ms)"
    netem_expect audio -ge 1200 "audio packets"
    netem_done
}
