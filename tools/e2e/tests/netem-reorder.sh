# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: slow
# proven: protocol
# groups: timing
# shared-host: no
# desc: netem reordering (down 20±10 ms, every 5th packet sent at once with 25 % chance = ~5 % of packets ~20 ms early), 15 s: common-c holds the early packets until the frame before them is complete (commonc-reorder-tolerance), so nearly every frame arrives
e2e_test() {
    # shellcheck disable=SC1091  # lib/netem.sh, checked on its own
    . "$E2E_DIR/lib/netem.sh"
    netem_stream_test "delay 20ms 10ms distribution normal rate 1gbit reorder 25% gap 5" "delay 10ms 5ms rate 1gbit" 15
    netem_summary reorder
    netem_expect_alive
    # Measured 2026-12-02 with commonc-reorder-tolerance + commonc-reorder-followup (exact 50 ms deferral
    # time; 4 runs per host): 898-900 of 900 frames, slowest second 57-59, 0-2 unrecoverable frames, 1-2 IDR
    # requests, 1-3 frames lost before the depacketizer, p99 frame gap 51-54 ms (the netem delay itself).
    # What is still lost: the first frame or two until common-c has seen out-of-order data. With an exact
    # 25 ms deferral time: 862-879 frames, 6-10 IDR requests. Before the fix: 354-422 frames, 64-97
    # unrecoverable, 218-248 IDR requests.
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
