# shellcheck shell=bash
# hosts: sunshine
# tags: quick
# shared-host: no
# proven: protocol
# desc: Sunshine compact profile on HTTP 50005, HTTPS 50004, RTSP 50003 and UDP 50000-50002
e2e_test() {
    local h ip6 phase rc f E2E_HOST_PORT=50005
    h="$(e2e_host_start sunshine "" $'EXTRA_CONF=port = 50005\nport_profile = compact\naddress_family = both')" || { e2e_expect "compact host starts" false; e2e_done; }
    if [ "${E2E_IPV6:-0}" = 1 ]; then
        ip6="$("$E2E_ENGINE" exec "$E2E_CLIENT" python3 -c 'import socket,sys; print(socket.getaddrinfo(sys.argv[1], None, socket.AF_INET6)[0][4][0])' "$h")"
        e2e_expect "host has an IPv6 address" test -n "$ip6"
        [ -n "$ip6" ] || e2e_done
        h="$ip6"
    fi
    e2e_expect "pair on compact HTTPS port" e2e_pair "$h"
    for phase in launch resume; do
        set -- --no-cancel --width 1280 --height 720 --fps 60
        if [ "$phase" = resume ]; then set -- "$@" --resume; fi
        rc=0
        e2e_stream "$h" "$phase" "$@" -- --formats 0x1 --seconds 4 --min-frames 90 --min-audio 50 || rc=$?
        e2e_expect_int "$phase: audio and video received" "$rc" -eq 0
        f="$E2E_ART/$phase.json"
        [ -s "$f" ] || e2e_done
        e2e_expect "advertised compact HTTPS port" test "$(e2e_json "$f" 'd["serverinfo"].get("HttpsPort")')" = 50004
        e2e_expect "$phase: negotiated compact RTSP port" test "$(e2e_json "$f" 'd["launch"].get("sessionUrl0","").split("/")[-1].endswith(":50003")')" = True
        if [ "$phase" = resume ]; then
            e2e_expect "app resumed" test "$(e2e_json "$f" 'd["launch"].get("resume")')" = 1
        fi
    done
    e2e_client "$h" cancel >"$E2E_ART/cancel.json" || true
    e2e_expect "app cancelled" test "$(e2e_json "$E2E_ART/cancel.json" 'd.get("cancel")')" = 1
    e2e_done
}
