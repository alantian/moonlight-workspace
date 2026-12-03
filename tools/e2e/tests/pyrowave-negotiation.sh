# shellcheck shell=bash
# hosts: vibeshine
# tags: quick
# proven: protocol
# desc: Vibeshine: PyroWave offered -> PyroWave negotiated if the host advertises it, else clean H.264 fallback (fallback bitrate); positive path skipped without a GPU render node (lavapipe positive path: pyrowave-stream)
e2e_test() {
    local f="$E2E_ART/stream.json" rc=0 scm adv
    e2e_stream "$E2E_HOST_NAME" stream -- --formats 0x0F000001 --bitrate 200000 --pyrowave-fallback-bitrate 8000 \
        --seconds 6 --min-frames 100 || rc=$?
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$f" ] || e2e_done
    scm="$(e2e_json "$f" 'd["serverinfo"].get("ServerCodecModeSupport","0")')"
    adv=$(( scm & 0x05800000 ))   # SCM_PYROWAVE | _444 | _HDR10_444 (0x02000000 is ambiguous with SCM_H263P)
    if [ "$adv" -eq 0 ]; then
        e2e_expect "no PyroWave advertised -> negotiated H.264" test "$(e2e_json "$f" 'd["stream"].get("negotiated_format")')" = 0x1
        e2e_expect_int "video frames" "$(e2e_json "$f" 'd["stream"].get("frames","")')" -ge 100
        e2e_host_logs "$E2E_HOST_NAME"
        e2e_expect_int "host session bitrate is the 8 Mbps fallback, not 200 Mbps" "$(e2e_host_bitrate "$E2E_ART/$E2E_HOST_NAME.log")" -le 8000000
        [ "$E2E_FAILS" -eq 0 ] || e2e_done
        e2e_skip "H.264 fallback ok; PyroWave itself unavailable on host ($(grep -o 'PyroWave is unavailable: [^]]*' "$E2E_ART/$E2E_HOST_NAME.log" | head -1)) - needs a GPU render node (Vibeshine rejects CPU/lavapipe Vulkan devices; the lavapipe positive path is tests/pyrowave-stream.sh)"
    fi
    e2e_expect "PyroWave negotiated" sh -c "test \$(( $(e2e_json "$f" 'int(d["stream"].get("negotiated_format","0"),16)') & 0x0F000000 )) -ne 0"
    e2e_expect_int "video frames" "$(e2e_json "$f" 'd["stream"].get("frames","")')" -ge 100
    e2e_done
}
