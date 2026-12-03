# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# proven: protocol
# groups: timing
# shared-host: no
# desc: real use: an app from apps.json (animated X program) is launched and seen in the picture, survives the client quitting, is resumed at another resolution/fps, is ended by /cancel; then Desktop sessions with the Vibeshine launch parameters (virtualDisplay, clientName, scaleFactor)
e2e_test() {
    local h s1="$E2E_ART/launch.json" s2="$E2E_ART/resume.json" s3="$E2E_ART/desktop.json" rc pid1 pid2 appid game k t0 dt nsess
    local apps='{"env":{},"apps":[{"name":"Desktop"},{"name":"E2E Pattern","cmd":"e2e-xapp"}]}'
    h="$(e2e_host_start "$E2E_HOST" "" "APPS_JSON=$apps")" || { e2e_expect "host with the test app started" false; e2e_done; }
    e2e_expect "paired with the dedicated host" e2e_pair "$h"
    # pid of the live test app; a zombie (killed, not yet reaped by the host) does not count
    xapp_pid() { e2e_host_exec "$h" ps -o pid=,stat= -C e2e-xapp | awk '$2 !~ /^Z/ { print $1; exit }'; }
    current_game() { e2e_client "$h" serverinfo --https 2>/dev/null >"$E2E_ART/serverinfo.json"; e2e_json "$E2E_ART/serverinfo.json" 'd.get("currentgame")'; }
    picture() {  # OUT FPS SIZE: the dump of stream OUT shows the test picture at SIZE
        local v="$E2E_ART/$1-video.json" vrc=0
        e2e_video_check "$E2E_ART/$1.h264" "$1-video" --fps "$2" || vrc=$?
        [ -s "$v" ] || { e2e_expect "$1: video check ran" false; return; }
        e2e_expect "$1: decoded size $3" test "$(e2e_json "$v" '"%sx%s" % (d.get("width"), d.get("height"))')" = "$3"
        e2e_expect "$1: picture is the test app (bars + moving marker): $(e2e_json "$v" '[k for k, ok in d["checks"].items() if not ok]')" test "$vrc" -eq 0
        [ "$vrc" -ne 0 ] || rm -f "$E2E_ART/$1.h264"
    }

    # --- 1: launch the app from apps.json ----------------------------------------------------------
    e2e_client "$h" applist >"$E2E_ART/applist.json" 2>/dev/null || true
    # (Vibeshine adds built-in entries of its own, so only these two are required)
    e2e_expect "applist has Desktop and the test app" test "$(e2e_json "$E2E_ART/applist.json" '{"Desktop", "E2E Pattern"} <= {a["title"] for a in d}')" = True
    e2e_expect "test app not running before launch" test -z "$(xapp_pid)"
    rc=0; e2e_stream "$h" launch --app "E2E Pattern" --no-cancel --width 1280 --height 720 --fps 60 \
        -- --formats 0x1 --seconds 4 --min-frames 100 --dump-video "$(_e2e_cpath "$E2E_ART/launch.h264")" || rc=$?
    e2e_expect_int "session 1 (launch) exit code" "$rc" -eq 0
    [ -s "$s1" ] || { e2e_host_stop "$h"; e2e_done; }
    appid="$(e2e_json "$s1" 'd["launch"].get("gamesession")')"
    e2e_expect "launch accepted (gamesession=1)" test "$appid" = 1
    picture launch 60 1280x720

    # --- 2: the client quit, the app keeps running; resume at another resolution and frame rate ---
    pid1="$(xapp_pid)"; game="$(current_game)"
    e2e_expect "app process still running after the client quit (pid $pid1)" test -n "$pid1"
    e2e_expect "host reports a running app (currentgame=$game)" test "${game:-0}" != 0
    rc=0; e2e_stream "$h" resume --app "E2E Pattern" --resume --no-cancel --width 960 --height 540 --fps 30 \
        -- --formats 0x1 --seconds 4 --min-frames 60 --dump-video "$(_e2e_cpath "$E2E_ART/resume.h264")" || rc=$?
    e2e_expect_int "session 2 (resume at 960x540@30) exit code" "$rc" -eq 0
    if [ -s "$s2" ]; then
        e2e_expect "resume accepted (resume=1)" test "$(e2e_json "$s2" 'd["launch"].get("resume")')" = 1
        e2e_expect "decoder set up at 960x540" test "$(e2e_json "$s2" 'd["stream"].get("setup_size")')" = 960x540
        e2e_expect "decoder set up at 30 fps" test "$(e2e_json "$s2" 'd["stream"].get("setup_fps")')" = 30
        k="$(e2e_json "$s2" 'd["stream"].get("frames","")')"
        e2e_expect_int "about 30 fps: at least 90 frames in 4 s" "$k" -ge 90
        e2e_expect_int "about 30 fps: at most 150 frames in 4 s" "$k" -le 150
        picture resume 30 960x540
    fi
    pid2="$(xapp_pid)"
    e2e_expect "resume did not restart the app (pid $pid1 -> $pid2)" test "$pid1" = "$pid2"

    # --- 3: /cancel ends the app ----------------------------------------------------------------------
    t0="$(e2e_now_ms)"
    e2e_client "$h" cancel >"$E2E_ART/cancel.json" 2>/dev/null || true
    dt=$(( $(e2e_now_ms) - t0 ))
    e2e_expect "cancel accepted (cancel=1)" test "$(e2e_json "$E2E_ART/cancel.json" 'd.get("cancel")')" = 1
    app_gone() { [ -z "$(xapp_pid)" ]; }
    e2e_expect "app process ended by /cancel" e2e_wait_for 5 app_gone
    e2e_expect_int "/cancel answered within 20 s (ms)" "$dt" -le 20000
    e2e_expect "host reports no running app" test "$(current_game)" = 0

    # --- 4: virtualDisplay=1 (what our clients send when the user asks for a virtual display) ------
    # Stock Sunshine must ignore it. Vibeshine honours it: this host has no private display to
    # give, so it must refuse the launch cleanly (HTTP 503 with a reason) and stay usable.
    rc=0; e2e_stream "$h" vdisplay --app Desktop --launch-extra "&virtualDisplay=1" -- --formats 0x1 --seconds 2 --min-frames 60 || rc=$?
    if [ "$E2E_HOST" = vibeshine ]; then
        e2e_expect "Vibeshine refuses virtualDisplay=1 with a 503 and a reason" grep -E "launch failed: 503 .*display" "$E2E_ART/vdisplay.stderr"
        e2e_log "Vibeshine: $(grep -o 'launch failed: .*' "$E2E_ART/vdisplay.stderr" | head -1)"
        nsess=3
    else
        e2e_expect_int "stock Sunshine ignores virtualDisplay=1: session exit code" "$rc" -eq 0
        nsess=4
    fi

    # --- 5: a new session right after, with the other launch parameters our clients send -------------
    # (stock Sunshine must ignore them; Vibeshine must accept them)
    rc=0; e2e_stream "$h" desktop --app Desktop --width 1280 --height 720 --fps 60 \
        --launch-extra "&clientName=e2e-box&virtualDisplay=0&scaleFactor=100" -- --formats 0x1 --seconds 3 --min-frames 100 || rc=$?
    e2e_expect_int "last session (Desktop, 1280x720@60, clientName/virtualDisplay=0/scaleFactor) exit code" "$rc" -eq 0
    [ -s "$s3" ] && e2e_expect "decoder set up at 1280x720 again" test "$(e2e_json "$s3" 'd["stream"].get("setup_size")')" = 1280x720
    e2e_expect "Desktop session did not start the test app" test -z "$(xapp_pid)"
    e2e_host_stop "$h"
    e2e_expect "host saw $nsess sessions" test "$(grep -c 'CLIENT CONNECTED' "$E2E_ART/$h.log")" = "$nsess"
    e2e_expect "host log has no fatal line and no error about clientName/scaleFactor" sh -c "! grep -E 'Fatal:|Error:.*(clientName|scaleFactor)' '$E2E_ART/$h.log'"
    e2e_done
}
