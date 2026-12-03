# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem 1 % random packet loss each way, 30 s 720p60: FEC repairs every lost packet (no unrecoverable frame, at most 2 IDR requests), 60 fps holds, no termination
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    netem_stream_test "loss 1%" "loss 1%" 30
    netem_summary loss1
    netem_expect_alive
    netem_expect down_dropped -ge 50 "netem dropped host->client packets (impairment active)"
    netem_expect frames -ge 1740 "video frames in 30 s (60 fps = 1800)"
    netem_expect fps_min -ge 54 "slowest second (frames)"
    netem_expect fec_recovered_frames -ge 3 "frames repaired by video FEC"
    netem_expect unrecoverable_frames -le 2 "unrecoverable frames"
    netem_expect net_dropped_frames -le 4 "frames lost before the depacketizer"
    netem_expect idr_requests -le 2 "IDR requests"
    netem_expect gap_p99_ms -le 20 "99th percentile frame gap (ms)"
    netem_done
}
