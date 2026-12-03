# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem jitter, in order (down 20±10 ms, up 10±5 ms), 15 s 720p60: frame pacing within bounds (p99 gap <= 60 ms), 60 fps holds, no termination
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    netem_stream_test "delay 20ms 10ms distribution normal rate 1gbit" "delay 10ms 5ms rate 1gbit" 15
    netem_summary jitter
    netem_expect_alive
    netem_expect rtt_ms -ge 20 "common-c RTT estimate (ms) shows the delay"
    netem_expect frames -ge 870 "video frames in 15 s (60 fps = 900)"
    netem_expect fps_min -ge 54 "slowest second (frames)"
    netem_expect unrecoverable_frames -le 2 "unrecoverable frames"
    netem_expect idr_requests -le 2 "IDR requests"
    netem_expect gap_p99_ms -le 60 "99th percentile frame gap (ms)"
    netem_expect gap_max_ms -le 100 "longest frame gap (ms)"
    netem_done
}
