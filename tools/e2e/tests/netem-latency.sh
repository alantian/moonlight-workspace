# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem 50±10 ms each way, in order (RTT ~110 ms), 10 s 720p60: common-c sees the RTT, 60 fps and frame pacing hold, no loss recovery needed, no termination
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    # "rate 1gbit" keeps the jittered packets in order (without a rate netem reorders them, see netem-reorder)
    netem_stream_test "delay 50ms 10ms distribution normal rate 1gbit" "delay 50ms 10ms distribution normal rate 1gbit" 10
    netem_summary latency
    netem_expect_alive
    netem_expect rtt_ms -ge 90 "common-c RTT estimate (ms) shows the delay"
    netem_expect rtt_ms -le 160 "common-c RTT estimate (ms)"
    netem_expect frames -ge 570 "video frames in 10 s (60 fps = 600)"
    netem_expect fps_min -ge 54 "slowest second (frames)"
    netem_expect unrecoverable_frames -le 2 "unrecoverable frames"
    netem_expect idr_requests -le 2 "IDR requests"
    netem_expect gap_p99_ms -le 60 "99th percentile frame gap (ms)"
    netem_expect gap_max_ms -le 100 "longest frame gap (ms)"
    netem_done
}
