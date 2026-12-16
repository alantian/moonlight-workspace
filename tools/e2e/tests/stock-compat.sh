# shellcheck shell=bash
# hosts: sunshine
# tags: quick
# proven: protocol
# desc: stock Sunshine: a client offering every Vibeshine extension (PyroWave, Dolby audio) still gets plain H.264 + Opus; no SCM_MPEG2/PyroWave mixup
e2e_test() {
    local f="$E2E_ART/stream.json" rc=0 scm
    # H.264 | all PyroWave formats; PyroWave bitrate 200 Mbps, standard-codec fallback 8 Mbps;
    # AC3|EAC3 audio + AUDIO_CODEC_FLAG_DOLBY_HIGH_QUALITY (0x100, ignored by common-c without it)
    e2e_stream "$E2E_HOST_NAME" stream -- --formats 0x0F000001 --bitrate 200000 --pyrowave-fallback-bitrate 8000 \
        --audio-codecs 0x103 --seconds 6 --min-frames 100 --min-audio 50 || rc=$?
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$f" ] || e2e_done
    scm="$(e2e_json "$f" 'd["serverinfo"].get("ServerCodecModeSupport","0")')"
    e2e_log "stock ServerCodecModeSupport=$scm ($(printf '0x%x' "$scm"))"
    e2e_expect "negotiated H.264 (not MPEG-2 0x10000 / PyroWave)" test "$(e2e_json "$f" 'd["stream"].get("negotiated_format")')" = 0x1
    e2e_expect "decoder set up for H.264" test "$(e2e_json "$f" 'd["stream"].get("setup_format")')" = 0x1
    e2e_expect "audio stays Opus (0)" test "$(e2e_json "$f" 'd["stream"].get("negotiated_audio_codec")')" = 0
    e2e_expect_int "video frames" "$(e2e_json "$f" 'd["stream"].get("frames","")')" -ge 100
    e2e_host_logs "$E2E_HOST_NAME"
    # the host must have been asked for the standard-codec fallback bitrate, not the PyroWave one
    e2e_expect_int "host session bitrate is the 8 Mbps fallback, not 200 Mbps" "$(e2e_host_bitrate "$E2E_ART/$E2E_HOST_NAME.log")" -le 8000000
    e2e_done
}
