# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# desc: netem reordering (down 20±10 ms, every 5th packet sent at once with 25 % chance = ~5 % of packets ~20 ms early), 15 s: no termination, frames every second. Records common-c's frame drops on reordering (backlog commonc-reorder-tolerance)
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    netem_stream_test "delay 20ms 10ms distribution normal rate 1gbit reorder 25% gap 5" "delay 10ms 5ms rate 1gbit" 15
    netem_summary reorder
    netem_expect_alive
    # Measured 2026-12-02: ~370-390 of 900 frames, 80-95 unrecoverable frames, 220-240 IDR requests on both
    # hosts: common-c gives up a frame as soon as a packet of the next one arrives. These limits only
    # guard against getting worse; tighten them when commonc-reorder-tolerance lands.
    netem_expect frames -ge 250 "video frames in 15 s"
    netem_expect stall_s -eq 0 "seconds with fewer than 10 frames"
    netem_expect unrecoverable_frames -le 200 "unrecoverable frames"
    netem_expect idr_requests -le 400 "IDR requests"
    netem_expect audio -ge 2000 "audio packets"
    netem_done
}
