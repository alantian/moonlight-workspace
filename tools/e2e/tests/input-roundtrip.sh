# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# proven: protocol
# shared-host: no
# desc: input: keyboard, mouse (relative/absolute/button/scroll), text and controller packets sent through common-c arrive at the host with the same values (host verbose log; no uinput, so OS injection is not covered)
e2e_test() {
    local f="$E2E_ART/stream.json" h log rc=0
    h="$(e2e_host_start "$E2E_HOST" "" LOG_LEVEL=verbose)" || { e2e_expect "verbose-log host started" false; e2e_done; }
    e2e_expect "paired with the verbose-log host" e2e_pair "$h"
    # 3 s: the inputs go out 1.0-1.9 s after connect; with 2 s the last ones (text, pad) sometimes
    # raced the end of the session on a busy machine (2026-12-03, parallel runs)
    e2e_stream "$h" stream -- --formats 0x1 --seconds 3 --min-frames 30 \
        --input "key:0x41,key:0x5A:0x1,rel:37:-11,abs:321:123:1280:720,btn:1,btn:3,scroll:240,hscroll:-120,text:e2eInput,pad:0:0x1000" || rc=$?
    e2e_host_stop "$h"; log="$E2E_ART/$h.log"
    e2e_expect_int "e2e-stream exit code" "$rc" -eq 0
    [ -s "$f" ] || e2e_done
    e2e_expect_int "input operations sent" "$(e2e_json "$f" 'd["stream"].get("input_sent","")')" -eq 10
    e2e_expect_int "input send errors" "$(e2e_json "$f" 'd["stream"].get("input_errors","")')" -eq 0
    # pkt TYPE 'field [value]'...: a "--begin TYPE packet--" block in the host log with all these fields
    pkt() {
        local type="$1"; shift
        awk -v type="$type" -v want="$(printf '%s\n' "$@")" '
            BEGIN { n = split(want, w, "\n") }
            index($0, "--begin " type " packet--") { inb = 1; for (i = 1; i <= n; i++) seen[i] = 0; next }
            inb && index($0, "--end " type " packet--") { ok = 1; for (i = 1; i <= n; i++) if (!seen[i]) ok = 0; if (ok) found = 1; inb = 0; next }
            inb { for (i = 1; i <= n; i++) if (index($0, w[i]) == 1) seen[i] = 1 }
            END { exit found ? 0 : 1 }' "$log"
    }
    e2e_expect "host got key A down (VK 0x41)"        pkt keyboard 'keyAction [00000003]' 'keyCode [8041]' 'modifiers [00]'
    e2e_expect "host got key A up"                    pkt keyboard 'keyAction [00000004]' 'keyCode [8041]' 'modifiers [00]'
    e2e_expect "host got Shift+Z down (VK 0x5A, modifiers 0x01)" pkt keyboard 'keyAction [00000003]' 'keyCode [805A]' 'modifiers [01]'
    e2e_expect "host got relative mouse move 37,-11"  pkt "relative mouse move" 'deltaX [37]' 'deltaY [-11]'
    e2e_expect "host got absolute mouse 321,123 of 1280x720" pkt "absolute mouse move" 'x      [321]' 'y      [123]' 'width  [1279]' 'height [719]'
    e2e_expect "host got left button press"           pkt "mouse button" 'action [00000008]' 'button [01]'
    e2e_expect "host got left button release"         pkt "mouse button" 'action [00000009]' 'button [01]'
    e2e_expect "host got right button press"          pkt "mouse button" 'action [00000008]' 'button [03]'
    e2e_expect "host got vertical scroll 240"         pkt "mouse scroll" 'scrollAmt1 [240]'
    e2e_expect "host got horizontal scroll -120"      pkt "mouse hscroll" 'scrollAmount [-120]'
    e2e_expect "host got text 'e2eInput'"             pkt unicode 'text [e2eInput]'
    e2e_expect "host got controller 0 arrival (Xbox)" pkt "controller arrival" 'controllerNumber [0]' 'type [01]'
    e2e_expect "host got controller 0 state with A held (0x1000)" pkt controller 'controllerNumber [0]' 'buttonFlags [00001000]'
    e2e_log "host input backend: $(grep -i -m3 -E 'uinput|virtual (keyboard|mouse|input)|inputtino|virtualhid' "$log" | cut -c1-160 | tr '\n' ';')"
    e2e_done
}
