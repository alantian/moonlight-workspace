# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: quick
# groups: android
# client: android
# desc: real moonlight-android debug APK in a headless x86_64 emulator (KVM): add PC by address, pair (PIN via host web API), moonlight:// deep link -> Desktop 720p60 H.264 ~12 s, Back -> clean disconnect; asserted from logcat (Debug logging heartbeat). SKIP without KVM/emulator/system image/APK
#
# The APK under test is $E2E_ANDROID_APK (default: the nonRoot debug APK that
# `tools/build-android.sh` builds in mine/moonlight-android). The emulator and adb come from the
# Android SDK ($ANDROID_HOME, else the same defaults as tools/build-android.sh) and run in a
# container (tools/e2e/android.Containerfile) on the run's network with /dev/kvm; the guest reaches
# the host containers through the emulator's user-mode NAT (TCP and UDP). The emulator boots cold
# into a throwaway AVD inside the container (about 20 s), once per run: the second host's test
# reuses it, with the app uninstalled and installed again (fresh identity and settings).
# Knobs: E2E_ANDROID_APK, E2E_ANDROID_IMAGE ("android-35;google_apis;x86_64"), ANDROID_HOME,
# E2E_ANDROID=0 (skip; tools/merge-feature.sh sets it except for Android merges).
# Logs: $E2E_ART/{logcat.txt,app.log,ui-*.txt,*.png,emulator.log}.

AND_CTR=""
AND_PKG=""
AND_LOGCAT=""

and_adb() { "$E2E_ENGINE" exec "$AND_CTR" /sdk/platform-tools/adb "$@"; }
and_sh() { and_adb shell "$@"; }
and_ui() { "$E2E_ENGINE" exec "$AND_CTR" python3 /opt/e2e-android/ui.py "$@"; }

# app + common-c lines of the logcat taken so far
and_applog() { and_adb logcat -d -v time -s com.limelight.LimeLog:V moonlight-common-c:V MoonlightAAudio:V VulkanRenderer:V PyroWave:V AndroidRuntime:E ActivityManager:E >"$AND_LOGCAT" 2>/dev/null; }
and_tail() { grep -v 'ran long' "$AND_LOGCAT" 2>/dev/null | tail -"${1:-20}" | cut -c1-260 | sed 's/^/        | /' >&2; }
# the app's PC poller has a result newer than its last state reset (the PC tile is online)
and_polled() {
    and_applog
    awk '/Timing out polled state|Resetting PC state/ {ok = 0} /Parallel poll for .* returned address/ {ok = 1} END {exit !ok}' "$AND_LOGCAT"
}
and_shot() { and_adb exec-out screencap -p >"$E2E_ART/$1.png" 2>/dev/null || true; }
and_texts() { and_ui texts >"$E2E_ART/ui-$1.txt" 2>&1 || true; }

and_sdk() {
    local c
    for c in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
        [ -n "$c" ] && [ -d "$c" ] && { echo "$c"; return 0; }
    done
    return 1
}

# and_dex_has APK STRING: the APK's code contains STRING (zip read in the client container)
and_dex_has() {
    "$E2E_ENGINE" exec -i "$E2E_CLIENT" python3 -c '
import io, sys, zipfile
z = zipfile.ZipFile(io.BytesIO(sys.stdin.buffer.read()))
needle = sys.argv[1].encode()
sys.exit(0 if any(needle in z.read(n) for n in z.namelist() if n.endswith(".dex")) else 1)' "$2" <"$1"
}

# boot the run's emulator container (or reuse the one an earlier test of this run started with the
# same AND_GPU). AND_GPU=swiftshader: -gpu swiftshader_indirect (default). AND_GPU=lavapipe: -gpu host
# on the container's Mesa lavapipe (CPU Vulkan; GLES through llvmpipe on an Xvfb screen inside the
# container), for guest Vulkan that PyroWave's decoder accepts (tests/android-pyrowave.sh).
and_start_emulator() {
    local sdk="$1" sysdir="$2" apk="$3" img="$4" n gpu=swiftshader_indirect
    AND_CTR="e2e-$E2E_RUN_ID-android"
    [ "$AND_GPU" = lavapipe ] && { gpu=host; AND_CTR="$AND_CTR-lavapipe"; }
    if [ "$("$E2E_ENGINE" inspect -f '{{.State.Running}}' "$AND_CTR" 2>/dev/null)" = true ] \
        && [ "$(and_sh getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
        e2e_log "reusing the run's emulator ($AND_CTR)"
        return 0
    fi
    "$E2E_ENGINE" rm -f "$AND_CTR" >/dev/null 2>&1 || true
    # The AVD and the emulator's home (consent/metrics files) live only in the container: nothing
    # lands in the user's home, nothing to share or clean up between runs. No usage metrics, no
    # crash reports to Google, no netsim (WiFi packet streamer, web/CLI UI, UWB): the guest network
    # is the emulator's own user-mode NAT.
    # shellcheck disable=SC2016,SC2086  # expanded by the container shell; E2E_LOG_ARGS (lib/e2e.sh) is a word list
    "$E2E_ENGINE" run -d --name "$AND_CTR" --label "e2e.run=$E2E_RUN_ID" --network "$E2E_NET" $E2E_LOG_ARGS \
        --device /dev/kvm -v "$sdk:/sdk:ro" -v "$apk:/apk/app.apk:ro,z" -v "$E2E_DIR/android:/opt/e2e-android:ro,z" \
        -e ANDROID_SDK_ROOT=/sdk -e ANDROID_AVD_HOME=/avd -e ANDROID_EMULATOR_HOME=/root/.android -e SYSDIR="$sysdir" \
        -e GPU="$gpu" "$img" sh -c '
            if [ "$GPU" = host ]; then Xvfb :5 -screen 0 1280x720x24 -nolisten tcp >/tmp/xvfb.log 2>&1 & export DISPLAY=:5; fi
            mkdir -p /avd/e2e.avd /root/.android
            api=$(echo "$SYSDIR" | cut -d/ -f2); tag=$(echo "$SYSDIR" | cut -d/ -f3)
            printf "avd.ini.encoding=UTF-8\npath=/avd/e2e.avd\ntarget=%s\n" "$api" >/avd/e2e.ini
            sed -e "s|@SYSDIR@|$SYSDIR/|" -e "s|@TAG@|$tag|" -e "s|@API@|$api|" /opt/e2e-android/config.ini >/avd/e2e.avd/config.ini
            exec /sdk/emulator/emulator -avd e2e -no-window -no-audio -no-boot-anim -no-snapshot \
                -gpu "$GPU" -accel on -wipe-data -no-metrics -crash-report-mode disabled \
                -feature -WiFiPacketStream -feature -NetsimWebUi -feature -NetsimCliUi -feature -Uwb' >/dev/null \
        || return 1
    n=0
    while [ "$(and_sh getprop sys.boot_completed 2>/dev/null | tr -d '\r')" != 1 ]; do
        n=$((n + 1)); [ $n -lt 90 ] || return 1
        [ "$("$E2E_ENGINE" inspect -f '{{.State.Running}}' "$AND_CTR" 2>/dev/null)" = true ] || return 1
        sleep 2
    done
    # API 35 can leave a "Bluetooth keeps stopping" dialog over the fresh
    # emulator. These streams do not use a Bluetooth controller. Turn it off
    # only in this disposable AVD. ui.py handles a dialog already on screen.
    and_sh cmd bluetooth_manager disable >/dev/null 2>&1 || true
    and_sh cmd bluetooth_manager wait-for-state:STATE_OFF >/dev/null 2>&1 || true
    # A quiet device: no animations, no "Viewing full screen" hint over the stream, screen on
    and_sh 'settings put global window_animation_scale 0; settings put global transition_animation_scale 0;
        settings put global animator_duration_scale 0; settings put secure immersive_mode_confirmations confirmed;
        settings put global stay_on_while_plugged_in 7; svc power stayon true; input keyevent 82; wm dismiss-keyguard' >/dev/null 2>&1
    return 0
}

# Stream parameters; tests/android-pyrowave.sh sources this file and overrides them. and_main
# returns after the checks (early failures still end the test with e2e_done).
AND_GPU=swiftshader          # emulator graphics: swiftshader | lavapipe (see and_start_emulator)
AND_TARGET=""                # host container to add / pair / stream from (default: $E2E_HOST_NAME)
AND_VIDEO_FORMAT=neverh265   # video_format preference ("Never HEVC" = H.264 only)
AND_FPS=60
AND_BITRATE=8000
AND_CODEC_DESC="H.264 decoder configured"
AND_CODEC_RE='Using codec .* for hardware decoding video/avc'
AND_MIN_DECODED=300
AND_MIN_RENDERED=200

e2e_test() { and_main; e2e_done; }

and_main() {
    local apk="${E2E_ANDROID_APK:-$WS_ROOT/mine/moonlight-android/app/build/outputs/apk/nonRoot/debug/app-nonRoot-debug.apk}"
    local image="${E2E_ANDROID_IMAGE:-android-35;google_apis;x86_64}" sdk sysdir img t0 ip pin prefs n totals decoded rendered stopped menu
    sysdir="system-images/$(echo "$image" | tr ';' '/')"
    AND_LOGCAT="$E2E_ART/app.log"

    # --- prerequisites (SKIP, never FAIL, when the machine can't run it) -----------------------
    [ "${E2E_ANDROID:-1}" != 0 ] || e2e_skip "disabled (E2E_ANDROID=0; tools/merge-feature.sh sets it for non-Android merges)"
    [ "$(uname -s)" = Linux ] || e2e_skip "the Android emulator e2e test runs on Linux hosts only"
    [ -r /dev/kvm ] && [ -w /dev/kvm ] || e2e_skip "no usable /dev/kvm (KVM is needed for the x86_64 emulator)"
    sdk="$(and_sdk)" || e2e_skip "no Android SDK (set ANDROID_HOME)"
    [ -x "$sdk/emulator/emulator" ] || e2e_skip "the Android SDK at $sdk has no emulator (SDK package: emulator)"
    [ -f "$sdk/$sysdir/system.img" ] || e2e_skip "the Android SDK at $sdk has no system image $image (SDK package: system-images;$image)"
    [ -x "$sdk/platform-tools/adb" ] || e2e_skip "the Android SDK at $sdk has no platform-tools (adb)"
    [ -f "$apk" ] || e2e_skip "no APK at $apk (run tools/build-android.sh, or set E2E_ANDROID_APK)"
    apk="$(cd "$(dirname "$apk")" && pwd)/$(basename "$apk")"
    # The checks read the Debug logging frame-flow heartbeat (backlog e2e-android-hooks); an older
    # APK can't be judged, so it is a SKIP, not a FAIL (the client container has Python)
    and_dex_has "$apk" '[debug] Streaming heartbeat started' \
        || e2e_skip "$apk predates the Debug logging stream heartbeat (feat/e2e-android-hooks); rebuild it from a newer vibe"

    # --- image + emulator ----------------------------------------------------------------------
    img="localhost/e2e-android:$(cksum <"$E2E_DIR/android.Containerfile" | cut -d' ' -f1)"
    if ! "$E2E_ENGINE" image inspect "$img" >/dev/null 2>&1; then
        e2e_log "building $img"
        "$E2E_ENGINE" build -q -t "$img" -f "$E2E_DIR/android.Containerfile" "$E2E_DIR/android" \
            >"$E2E_ART/build-android-image.log" 2>&1 || { tail -20 "$E2E_ART/build-android-image.log" >&2; e2e_expect "build $img" false; e2e_done; }
    fi
    t0=$(date +%s)
    if ! and_start_emulator "$sdk" "$sysdir" "$apk" "$img"; then
        "$E2E_ENGINE" logs "$AND_CTR" >"$E2E_ART/emulator.log" 2>&1 || true
        tail -15 "$E2E_ART/emulator.log" | sed 's/^/        | /' >&2
        e2e_expect "emulator boots" false; e2e_done
    fi
    e2e_log "emulator ready after $(( $(date +%s) - t0 ))s ($image)"

    # --- install: a fresh app every test (new client identity, default settings) -----------------
    AND_PKG="$("$E2E_ENGINE" exec "$AND_CTR" sh -c 'ls /sdk/build-tools 2>/dev/null | sort -V | tail -1 | xargs -I{} /sdk/build-tools/{}/aapt2 dump packagename /apk/app.apk' 2>/dev/null | tr -d '\r')"
    [ -n "$AND_PKG" ] || AND_PKG=com.limelight.debug
    and_sh pm uninstall "$AND_PKG" >/dev/null 2>&1 || true
    and_adb install -r -g /apk/app.apk >"$E2E_ART/install.log" 2>&1
    e2e_expect "install $AND_PKG" grep -q Success "$E2E_ART/install.log"
    [ "$E2E_FAILS" -eq 0 ] || { cat "$E2E_ART/install.log" >&2; e2e_done; }
    e2e_log "installed $AND_PKG $(and_sh dumpsys package "$AND_PKG" | sed -n 's/.*versionName=//p' | head -1 | tr -d '\r') from $apk"

    # Settings before the first start (the app fills in the other defaults): Debug logging on for
    # the frame-flow heartbeat, H.264 only ("Never HEVC" = neverh265), 1280x720 at 60 FPS, 8 Mbps
    # (AND_VIDEO_FORMAT / AND_FPS / AND_BITRATE)
    prefs="<?xml version='1.0' encoding='utf-8' standalone='yes' ?><map><boolean name=\"debuglogging\" value=\"true\" /><string name=\"video_format\">$AND_VIDEO_FORMAT</string><string name=\"list_resolution\">1280x720</string><string name=\"list_fps\">$AND_FPS</string><int name=\"seekbar_bitrate_kbps\" value=\"$AND_BITRATE\" /></map>"
    "$E2E_ENGINE" exec -i "$AND_CTR" /sdk/platform-tools/adb shell \
        "run-as $AND_PKG sh -c 'mkdir -p shared_prefs && cat > shared_prefs/${AND_PKG}_preferences.xml'" <<<"$prefs"
    e2e_expect "settings written (run-as)" and_sh "run-as $AND_PKG grep -q debuglogging shared_prefs/${AND_PKG}_preferences.xml"
    and_adb logcat -c >/dev/null 2>&1 || true

    # --- add the host by address (Add PC Manually) ---------------------------------------------
    [ -n "$AND_TARGET" ] || AND_TARGET="$E2E_HOST_NAME"
    ip="$("$E2E_ENGINE" inspect -f "{{(index .NetworkSettings.Networks \"$E2E_NET\").IPAddress}}" "$AND_TARGET")"
    and_sh am start -W -n "$AND_PKG/com.limelight.PcView" >/dev/null 2>&1
    and_ui tap --id manuallyAddPc >/dev/null && and_ui tap --id hostTextView >/dev/null \
        && and_sh input text "$ip" && and_sh input keyevent 66   # Enter = the field's Done action
    e2e_expect "add PC: the host is listed" and_ui find --id grid_text --timeout 30
    [ "$E2E_FAILS" -eq 0 ] || { and_texts add; and_shot add; and_applog; and_tail; e2e_done; }

    # --- pair: the app's PIN dialog, PIN entered in the host's web UI -----------------------------
    # A tap on a PC whose state is still being polled opens its context menu instead of pairing:
    # wait for a poll result after the last reset, and tap again (after closing a menu) if needed
    e2e_wait_for 20 and_polled
    pin=""; n=0
    while [ -z "$pin" ] && [ $n -lt 3 ]; do
        n=$((n + 1))
        and_ui find --id grid_text --timeout 2 >/dev/null 2>&1 || { and_sh input keyevent 4; sleep 1; e2e_wait_for 10 and_polled; }
        and_ui tap --id grid_text >/dev/null
        pin="$(and_ui find --text 'PIN on the target PC: [0-9]{4}' --timeout 10 | grep -o 'PC: [0-9]\{4\}' | cut -c5-)"
    done
    [ $n -le 1 ] || e2e_log "pair: the PIN dialog needed $n taps on the PC"
    e2e_expect "pair: the app shows a PIN" test -n "$pin"
    [ -z "$pin" ] || e2e_expect "pair: PIN accepted by the host's web API" e2e_web_pin "$AND_TARGET" "$pin" android
    e2e_expect "pair: paired, the app list opened" and_ui find --id appListText --timeout 30
    [ "$E2E_FAILS" -eq 0 ] || { and_texts pair; and_shot pair; and_applog; and_tail; e2e_done; }

    # --- stream: moonlight:// deep link (paired host by address, app by name) + its confirmation --
    and_sh "am start -W -a android.intent.action.VIEW -d 'moonlight://stream?host=$ip&app=Desktop'" >/dev/null 2>&1
    e2e_expect "deep link: confirmation shown" and_ui find --text 'Start streaming' --timeout 15
    and_ui tap --id button1 >/dev/null
    t0=$(date +%s); n=0
    while :; do
        and_applog
        [ "$(grep -c '\[debug\] heartbeat t=' "$AND_LOGCAT")" -ge 2 ] && break
        grep -q -e 'FATAL EXCEPTION' -e 'Connection terminated' "$AND_LOGCAT" && break
        # an APK without the Debug logging heartbeat (backlog e2e-android-hooks) would never get there
        [ $n -lt 20 ] || grep -q 'Streaming heartbeat started' "$AND_LOGCAT" || break
        n=$((n + 1)); [ $n -lt 45 ] || break
        [ $n -ne 8 ] || and_shot stream
        sleep 1
    done
    e2e_log "stream: $(( $(date +%s) - t0 ))s to two heartbeats; $(grep -o 'Using codec [^ ]* for hardware decoding [^ ]*' "$AND_LOGCAT" | tail -1)"
    e2e_expect "stream: app process alive after two heartbeats" and_sh pidof "$AND_PKG"

    # --- stop: Back disconnects (on hosts with runtime bitrate it opens the stream menu first) ---
    and_sh input keyevent 4
    stopped=0; menu=0; n=0
    while [ $n -lt 20 ]; do
        and_applog
        grep -q 'Cleaning up platform' "$AND_LOGCAT" && { stopped=1; break; }
        if [ $menu -eq 0 ] && [ $n -ge 3 ] && and_ui tap --text '^Disconnect$' --timeout 1 >/dev/null 2>&1; then menu=1; fi
        n=$((n + 1)); sleep 1
    done
    sleep 1; and_applog
    e2e_log "stop: $([ $menu -eq 1 ] && echo 'Back -> stream menu -> Disconnect' || echo 'Back -> disconnect')"
    e2e_expect_int "stop: connection stopped and cleaned up after Back" "$stopped" -eq 1
    e2e_expect "stop: app process still alive (no crash on disconnect)" and_sh pidof "$AND_PKG"

    # --- assertions from logcat -------------------------------------------------------------------
    # Request logs redact query parameters. Verify the negotiated mode at
    # decoder setup instead, without depending on MediaFormat key order.
    e2e_expect "launch: Desktop launched" grep -q '/launch' "$AND_LOGCAT"
    if [ "$AND_VIDEO_FORMAT" = neverh265 ]; then
        # shellcheck disable=SC2016  # $0 is the format line in awk.
        e2e_expect "stream: decoder configured at 1280x720x$AND_FPS" awk -v fps="$AND_FPS" '
            /Configuring with format:/ && /[ {,]width=1280[,}]/ && /[ {,]height=720[,}]/ &&
                $0 ~ ("[ {,]frame-rate=" fps "[,}]") { ok = 1 }
            END { exit !ok }' "$AND_LOGCAT"
    fi
    e2e_expect "stream: RTSP handshake + control/video/audio/input streams started" grep -q 'Starting input stream' "$AND_LOGCAT"
    e2e_expect "stream: $AND_CODEC_DESC" grep -q "$AND_CODEC_RE" "$AND_LOGCAT"
    e2e_expect "stream: first video packet" grep -q 'Received first video packet' "$AND_LOGCAT"
    e2e_expect "stream: audio arrived" grep -q 'Received first audio packet' "$AND_LOGCAT"
    e2e_expect "stream: debug heartbeat started" grep -q '\[debug\] Streaming heartbeat started' "$AND_LOGCAT"
    e2e_expect_int "stream: heartbeats" "$(grep -c '\[debug\] heartbeat t=' "$AND_LOGCAT")" -ge 2
    e2e_expect_int "stream: heartbeat intervals without received frames" "$(grep '\[debug\] heartbeat t=' "$AND_LOGCAT" | grep -c 'received +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals without decoded frames" "$(grep '\[debug\] heartbeat t=' "$AND_LOGCAT" | grep -c 'decoded +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals without rendered frames" "$(grep '\[debug\] heartbeat t=' "$AND_LOGCAT" | grep -c 'rendered +0 ')" -eq 0
    e2e_expect_int "stream: heartbeat intervals not reporting status ok" "$(grep '\[debug\] heartbeat t=' "$AND_LOGCAT" | grep -vc 'status: ok')" -eq 0
    totals="$(grep '\[debug\] Streaming heartbeat stopped' "$AND_LOGCAT" | tail -1)"
    decoded="$(echo "$totals" | sed -n 's/.* decoded \([0-9]*\),.*/\1/p')"
    rendered="$(echo "$totals" | sed -n 's/.* rendered \([0-9]*\),.*/\1/p')"
    e2e_expect_int "stream: frames decoded" "$decoded" -ge "$AND_MIN_DECODED"
    e2e_expect_int "stream: frames rendered" "$rendered" -ge "$AND_MIN_RENDERED"
    e2e_expect_int "stream: unexpected terminations" "$(grep -c 'Connection terminated' "$AND_LOGCAT")" -eq 0
    e2e_expect_int "app: crashes (FATAL EXCEPTION)" "$(grep -c 'FATAL EXCEPTION' "$AND_LOGCAT")" -eq 0
    e2e_expect_int "app: ANRs" "$(grep -c "ANR in $AND_PKG" "$AND_LOGCAT")" -eq 0
    e2e_log "$(echo "${totals#*: }" | cut -c1-200)"
    # informational (backlog and-dropped-frame-false-idr): seen on stock Sunshine only, not judged
    e2e_log "decoder drop detector: $(grep -c 'Decoder dropped' "$AND_LOGCAT") 'dropped' warnings, $(grep -c 'Requesting a key frame' "$AND_LOGCAT") key-frame requests"
    and_shot after
    [ "$E2E_FAILS" -eq 0 ] || { and_texts fail; and_tail 30; }

    # The app keeps running on the host after a disconnect (as on a phone); end it so the shared
    # host is idle for the next tests
    e2e_client "$AND_TARGET" cancel >/dev/null 2>&1 || true
    and_adb logcat -d -v threadtime >"$E2E_ART/logcat.txt" 2>/dev/null || true
    and_sh am force-stop "$AND_PKG" >/dev/null 2>&1 || true
}
