# shellcheck shell=bash
# hosts: sunshine vibeshine
# tags: winvm
# shared-host: no
# groups: winvm
# client: qt
# timeout: 1500
# desc: real moonlight-qt Windows x64 build (tools/build-qt-winvm.sh output) on the Windows VM against a host with published ports: `pair` with a PIN, `list`, `stream <host> Desktop` 720p60 software decode, window close -> clean quit, `quit`; asserted from Qt's --debug log. SKIP without WINVM_SSH, VM or build
#
# Runs the portable package $E2E_QT_WINBUILD (default build/qt-winvm-moonlight-qt/MoonlightPortable-x64.zip,
# what `tools/build-qt-winvm.sh` writes for mine/moonlight-qt) on the VM of WINVM_SSH (machine-local,
# tools/lib/winvm.sh) in a job dir C:\ci\mlq-e2e-<id> under the VM lock; removed afterwards.
# Host: a dedicated host of the kind under test with `port = <base>` and its ports published on this
# machine's address as the VM sees it (WINVM_CLIENT_ADDR, else the client address of the VM's ssh
# session) only: TCP base-5, base, base+21; UDP base+9..base+13 (not the web UI). The VM reaches it at
# <addr>:<base> (Moonlight derives every port from it). Stopped by the EXIT trap, also on SKIP/FAIL.
# Package: logs the commit it was built from (.source next to the zip) and notes when that isn't
# mine/moonlight-qt's HEAD (default package only).
# Session (E2E_WINVM_SESSION):
#   auto (default)  the user's interactive desktop session if one is Active (scheduled task
#                   "moonlight-e2e-<id>", run only when the user is logged on; Qt on its normal windows
#                   platform with D3D11, SDL's direct3d11 renderer, both on WARP). A Disc session does
#                   not work (no display). If the ssh user's session is plainly Disc or none, no other
#                   user has an Active session, WINVM_REBOOT != 0 and WINVM_BUSY_FILE is not fresh,
#                   reboot the VM (lock held) to get the auto-logon console session back (a Disc
#                   session of the ssh user, e.g. a left RDP logon, is rebooted away: owner-approved);
#                   if that brings no Active session, fall back to ssh; if the VM doesn't come back or
#                   the lock is lost, SKIP. An unknown session state never leads to a reboot.
#   interactive     the same, but SKIP instead of the ssh fallback.
#   ssh             session 0 of the ssh logon: QT_QPA_PLATFORM=offscreen (qoffscreen.dll copied from
#                   the VM's Qt into the job's copy of the app: windeployqt doesn't deploy it), SDL's
#                   windows video driver on the non-interactive window station (its software renderer).
# Ending the stream: Windows has no SIGTERM; the runner (tools/e2e/winvm/run-moonlight.ps1) posts
# WM_CLOSE to the app's windows, like a user closing the stream window. Moonlight then leaves the
# stream with "exit app afterwards: no" (SIGTERM on Linux says yes) and, being a CLI stream, quits.
# Logs: $E2E_ART/qt-{version,pair,list,stream,quit}.log (+ .result), qt-windows-session.txt.

# shellcheck source=qt-headless.sh
. "$E2E_DIR/tests/qt-headless.sh"
# shellcheck source=../../lib/winvm.sh
. "$WS_TOOLS/lib/winvm.sh"

WQ_JOB=""; WQ_MODE=""; WQ_TASK=""; WQ_ENV=""; WQ_HOST=""

# (EXIT trap, set right after the host starts) the published host, then the VM job and the lock
wq_cleanup() {
    if [ -n "$WQ_HOST" ]; then e2e_host_stop "$WQ_HOST"; WQ_HOST=""; fi
    if [ -n "$WQ_JOB" ]; then
        winvm_ps >/dev/null 2>&1 <<EOF || true
Get-CimInstance Win32_Process -Filter "Name='Moonlight.exe'" | Where-Object { \$_.ExecutablePath -like '$WQ_JOB\\*' } | ForEach-Object { Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }
if ('$WQ_TASK') { Unregister-ScheduledTask -TaskName '$WQ_TASK' -Confirm:\$false -ErrorAction SilentlyContinue }
Start-Sleep -Milliseconds 500
if (Test-Path '$WQ_JOB') { cmd /c rmdir /s /q "$WQ_JOB" }
EOF
    fi
    winvm_unlock
}

# wq_start NAME TIMEOUT ARGS...: run Moonlight.exe ARGS on the VM (in the background); its log goes to
# <job>\NAME.log, its result to <job>\NAME.result
wq_start() {
    local name="$1" tmo="$2" a; shift 2
    : >"$E2E_ART/qt-$name.args"
    for a in "$@"; do printf '%s\r\n' "$a" >>"$E2E_ART/qt-$name.args"; done
    winvm_put "$E2E_ART/qt-$name.args" "$WQ_JOBF/$name.args" || return 1
    if [ "$WQ_MODE" = ssh ]; then
        winvm_ps >/dev/null 2>&1 <<EOF &
$WQ_ENV
& '$WQ_JOB\\run-moonlight.ps1' -Dir '$WQ_JOB' -Name '$name' -Timeout $tmo
EOF
    else
        { printf '@echo off\r\n'
          printf '%s\n' "$WQ_ENV" | sed -n "s/^\$env:\([A-Z_]*\)='\(.*\)'$/set \"\1=\2\"/p" | awk '{ printf "%s\r\n", $0 }'
          printf 'powershell -NoProfile -ExecutionPolicy Bypass -File "%s\\run-moonlight.ps1" -Dir "%s" -Name %s -Timeout %s >"%s\\%s.runner.txt" 2>&1\r\n' \
              "$WQ_JOB" "$WQ_JOB" "$name" "$tmo" "$WQ_JOB" "$name"
        } >"$E2E_ART/qt-$name.task.cmd"
        winvm_put "$E2E_ART/qt-$name.task.cmd" "$WQ_JOBF/$name.task.cmd" || return 1
        winvm_ps >/dev/null <<EOF || return 1
\$a = New-ScheduledTaskAction -Execute '$WQ_JOB\\$name.task.cmd'
\$p = New-ScheduledTaskPrincipal -UserId \$env:USERNAME -LogonType Interactive -RunLevel Limited
\$s = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 15)
Register-ScheduledTask -TaskName '$WQ_TASK' -Action \$a -Principal \$p -Settings \$s -Force | Out-Null
Start-ScheduledTask -TaskName '$WQ_TASK'
EOF
    fi
}

# wq_poll NAME [PATTERN]: prints "<1 if NAME.result exists, else 0> <lines of NAME.log matching PATTERN>"
wq_poll() {
    winvm_ps 2>/dev/null <<EOF | tr -d '\r'
\$r = [int](Test-Path '$WQ_JOB\\$1.result')
\$n = 0; if ('$2' -and (Test-Path '$WQ_JOB\\$1.log')) { \$n = @(Select-String -Path '$WQ_JOB\\$1.log' -Pattern '$2' -SimpleMatch).Count }
Write-Output "\$r \$n"
EOF
}

# wq_wait NAME SECONDS: 0 once NAME finished (result written)
wq_wait() {
    local t0; t0=$(date +%s)
    while [ $(( $(date +%s) - t0 )) -lt "$2" ]; do
        case "$(wq_poll "$1")" in 1*) return 0 ;; esac
        sleep 1
    done
    return 1
}

wq_signal() { printf '%s\n' "New-Item -ItemType File -Force -Path '$WQ_JOB\\$1.$2' | Out-Null" | winvm_ps >/dev/null; }

# wq_fetch NAME: log + result to $E2E_ART/qt-NAME.{log,result} (CRs removed)
wq_fetch() {
    local f
    for f in log result; do
        winvm_get "$WQ_JOBF/$1.$f" "$E2E_ART/qt-$1.$f.tmp" 2>/dev/null </dev/null || : >"$E2E_ART/qt-$1.$f.tmp"
        tr -d '\r' <"$E2E_ART/qt-$1.$f.tmp" >"$E2E_ART/qt-$1.$f"; rm -f "$E2E_ART/qt-$1.$f.tmp"
    done
}
wq_res() { sed -n "s/^$2=//p" "$E2E_ART/qt-$1.result" | head -1; }

# wq_session: decide WQ_MODE (ssh | interactive); may reboot the VM (see the header). Never
# returns without the lock: a lost lock or a VM that doesn't come back ends the test (SKIP).
wq_session() {
    local want="${E2E_WINVM_SESSION:-auto}" st why rc
    if [ "$want" = ssh ]; then WQ_MODE=ssh; return 0; fi
    st="$(winvm_session_info)" || st=unknown
    case "$st" in
        Active:*) WQ_MODE=interactive; e2e_log "VM session: $st"; return 0 ;;
    esac
    e2e_log "VM session of the ssh user (state:name, Active sessions of others): $st"
    if [ "$(winvm_conf WINVM_REBOOT)" = 0 ]; then why="WINVM_REBOOT=0"
    elif why="$(winvm_busy)"; then :
    else
        rc=0; winvm_reboot_for_session || rc=$?
        case $rc in
            0) WQ_MODE=interactive; return 0 ;;
            2) why="no Active session ${WINVM_SESSION_WAIT:-300} s after a reboot" ;;
            3) e2e_skip "the VM did not come back from the reboot, or the lock was lost meanwhile (see above)" ;;
            *) why="no reboot: the session state is not plainly Disc/none or another user is Active ($st)" ;;
        esac
    fi
    if [ "$want" = interactive ]; then e2e_skip "no Active desktop session on the VM ($why)"; fi
    e2e_log "no interactive session ($why): running in the ssh session (session 0) instead"
    WQ_MODE=ssh
}

e2e_test() {
    local zip="${E2E_QT_WINBUILD:-$WS_ROOT/build/qt-winvm-moonlight-qt/MoonlightPortable-x64.zip}"
    local why addr base h qtver out rc n st t0 pin ini log src
    [ "${E2E_WINVM:-1}" != 0 ] || e2e_skip "E2E_WINVM=0 (tools/merge-feature.sh: no Windows package from this merge)"
    [ -n "$(winvm_target)" ] || e2e_skip "no Windows VM configured (WINVM_SSH, tools/lib/winvm.sh)"
    [ -f "$zip" ] || e2e_skip "no Windows build at $zip (run tools/build-qt-winvm.sh, or set E2E_QT_WINBUILD)"
    # what the package was built from (tools/build-qt-winvm.sh writes .source next to it)
    src="$(cut -d' ' -f1 "$(dirname "$zip")/.source" 2>/dev/null)"
    e2e_log "package: $zip (built from ${src:-an unknown commit})"
    if [ -z "${E2E_QT_WINBUILD:-}" ] && [ -n "$src" ] && [ "$src" != "$(git -C "$WS_ROOT/mine/moonlight-qt" rev-parse HEAD 2>/dev/null)" ]; then
        e2e_log "note: mine/moonlight-qt is at $(git -C "$WS_ROOT/mine/moonlight-qt" rev-parse --short HEAD 2>/dev/null), the package is from ${src%"${src#?????????}"} (rebuild with tools/build-qt-winvm.sh)"
    fi
    if why="$(winvm_busy)"; then e2e_skip "$why"; fi
    WINVM_WAIT="${WINVM_WAIT:-60}" winvm_wait_up || e2e_skip "Windows VM $(winvm_target) unreachable over ssh"
    # this machine's address as the VM sees it: the client address of the VM's ssh session (1st field
    # of SSH_CONNECTION), unless WINVM_CLIENT_ADDR says otherwise (jump host / NAT)
    addr="$(winvm_conf WINVM_CLIENT_ADDR)"
    [ -n "$addr" ] || addr="$(winvm_ssh '$env:SSH_CONNECTION' </dev/null | tr -d '\r' | cut -d' ' -f1)"
    case "$addr" in *[!0-9.]*|'') e2e_skip "could not learn this machine's IPv4 address as the VM sees it (got '$addr'; set WINVM_CLIENT_ADDR)" ;; esac

    # --- host with published ports (only on $addr; the web UI on base+1 is not published: the PIN
    # goes in through `exec` in the container) -------------------------------------------------------
    trap 'wq_cleanup' EXIT
    for _ in 1 2 3; do
        base=$(( 40000 + ( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 280 ) * 20 + 5 ))
        E2E_HOST_PORT=$base
        E2E_HOST_RUN_ARGS="-p $addr:$((base - 5)):$((base - 5))/tcp -p $addr:$base:$base/tcp -p $addr:$((base + 21)):$((base + 21))/tcp -p $addr:$((base + 9))-$((base + 13)):$((base + 9))-$((base + 13))/udp"
        export E2E_HOST_PORT E2E_HOST_RUN_ARGS
        h="$(e2e_host_start "$E2E_HOST" "" "EXTRA_CONF=port = $base")" && break
        h=""
    done
    unset E2E_HOST_RUN_ARGS
    [ -n "$h" ] || { e2e_expect "host with published ports starts" false; e2e_done; }
    WQ_HOST="$h"
    e2e_pair "$h" >/dev/null 2>&1 || true   # (the harness identity, for the currentgame check)
    e2e_log "host $h published at $addr:$base"

    # --- VM: lock, session, job dir ----------------------------------------------------------
    rc=0; WINVM_LOCK_WAIT="${E2E_WINVM_LOCK_WAIT:-300}" winvm_lock "e2e-$E2E_HOST" || rc=$?
    case $rc in 0) ;; 2) e2e_skip "VM busy (lock held for ${E2E_WINVM_LOCK_WAIT:-300} s)" ;;
        3) e2e_expect "take the VM lock (its script failed with the VM reachable)" false; e2e_done ;;
        *) e2e_skip "VM unreachable while taking the lock" ;; esac
    wq_session
    echo "$WQ_MODE" >"$E2E_ART/qt-windows-session.txt"
    WQ_JOB="$(winvm_job_dir e2e)"; WQ_JOBF="$(printf '%s' "$WQ_JOB" | tr '\\' '/')"
    WQ_TASK="moonlight-e2e-$E2E_RUN_ID-$E2E_HOST"
    WQ_ENV="\$env:SDL_AUDIODRIVER='dummy'"
    [ "$WQ_MODE" = ssh ] && WQ_ENV="$WQ_ENV
\$env:QT_QPA_PLATFORM='offscreen'"
    winvm_ps >/dev/null <<EOF || { e2e_expect "create the job dir on the VM" false; e2e_done; }
New-Item -ItemType Directory -Force -Path '$WQ_JOB\app' | Out-Null
EOF
    t0=$(date +%s)
    winvm_put "$zip" "$WQ_JOBF/app.zip" && winvm_put "$E2E_DIR/winvm/run-moonlight.ps1" "$WQ_JOBF/run-moonlight.ps1" \
        || { e2e_expect "copy the app to the VM" false; e2e_done; }
    rc=0; out="$(winvm_ps <<EOF
tar -xf '$WQ_JOB\app.zip' -C '$WQ_JOB\app'; if (\$LASTEXITCODE) { exit 5 }
\$i = (Get-Item '$WQ_JOB\app\Qt6Core.dll').VersionInfo; \$v = "\$(\$i.FileMajorPart).\$(\$i.FileMinorPart).\$(\$i.FileBuildPart)"
Write-Output "qt=\$v"
if ('$WQ_MODE' -eq 'ssh') {
    \$q = "C:\Qt\\\$v\msvc2022_64\plugins\platforms\qoffscreen.dll"
    if (-not (Test-Path \$q)) { Write-Output "qt=\$v"; exit 6 }
    Copy-Item \$q '$WQ_JOB\app\platforms\'
}
exit 0
EOF
)" || rc=$?
    qtver="$(printf '%s\n' "$out" | tr -d '\r' | sed -n 's/^qt=//p' | tail -1)"
    case $rc in 0) ;; 6) e2e_skip "ssh session mode needs C:\\Qt\\$qtver\\msvc2022_64\\plugins\\platforms\\qoffscreen.dll on the VM" ;;
        *) e2e_expect "unpack the app on the VM" false; e2e_done ;; esac
    e2e_log "app on the VM in $(( $(date +%s) - t0 )) s ($WQ_MODE session; Qt ${qtver:-?})"

    wq_start version 30 --version && wq_wait version 40 || true
    wq_fetch version; cp "$E2E_ART/qt-version.log" "$E2E_ART/qt-version.txt" 2>/dev/null || true
    e2e_log "moonlight-qt: $(grep -v '^$' "$E2E_ART/qt-version.log" | tail -1) ($zip)"

    # --- pair: Qt's own pairing code, PIN entered through the host's web API --------------------
    pin="$(printf '%04d' $(( $(od -An -N2 -tu2 /dev/urandom | tr -d ' ') % 10000 )))"
    ini="$WQ_JOB\\app\\Moonlight Game Streaming Project\\Moonlight.ini"
    wq_start pair 60 --debug pair "$addr:$base" --pin "$pin"
    e2e_expect "PIN accepted by the host's web API" e2e_web_pin "$h" "$pin" qt-windows $((base + 1))  # (in the container)
    n=0; st=0
    while [ $n -lt 20 ]; do
        st="$(printf '%s\n' "if (Test-Path '$ini') { @(Select-String -Path '$ini' -SimpleMatch 'srvcert=@ByteArray(-----BEGIN').Count } else { 0 }" | winvm_ps 2>/dev/null | tr -d '\r')"
        [ "${st:-0}" -ge 1 ] 2>/dev/null && break
        sleep 1; n=$((n + 1))
    done
    e2e_expect "pair: Qt saved the host with its pinned server certificate" test "${st:-0}" -ge 1
    # CliPair waits in a dialog (QML, no native window in ssh mode): end it hard, as qt-headless's SIGTERM does
    wq_signal pair kill; wq_wait pair 15 || true; wq_fetch pair
    e2e_expect "pair: final HTTPS challenge accepted" grep -Eq 'Pairing finished with result paired|phrase=pairchallenge' "$E2E_ART/qt-pair.log"
    if [ "$E2E_FAILS" -ne 0 ]; then qt_tail "$E2E_ART/qt-pair.log"; e2e_done; fi

    # --- list --------------------------------------------------------------------------------
    wq_start list 30 list "$addr:$base"; wq_wait list 40 || true; wq_fetch list
    e2e_expect_int "list: exit code" "$(wq_res list exit)" -eq 0
    e2e_expect "list: Desktop is in the app list" grep -qx 'Desktop' "$E2E_ART/qt-list.log"

    # --- stream -------------------------------------------------------------------------------
    log="$E2E_ART/qt-stream.log"
    wq_start stream 120 --debug stream "$addr:$base" Desktop --720 --fps 60 --bitrate 8000 \
        --video-codec H.264 --video-decoder software --display-mode windowed --no-vsync --no-quit-after
    n=0; st="0 0"
    while [ $n -lt 60 ]; do
        st="$(wq_poll stream '[debug] heartbeat t=')"
        case "$st" in 1*) break ;; esac
        [ "${st#* }" -ge 2 ] 2>/dev/null && break
        sleep 1; n=$((n + 1))
    done
    e2e_expect "stream: still running after two heartbeats" test "${st%% *}" = 0
    t0=$(date +%s)
    wq_signal stream stop
    wq_wait stream 25 || { wq_signal stream kill; wq_wait stream 10 || true; }
    wq_fetch stream
    e2e_expect_int "stream: windows the close was posted to" "$(wq_res stream closed)" -ge 1
    e2e_expect_int "stream: exits within 20 s of the window close" "$(wq_res stream killed)" -eq 0
    e2e_expect_int "stream: exit code" "$(wq_res stream exit)" -eq 0
    e2e_log "stream: quit took $(wq_res stream stop_to_exit_ms) ms; $(grep -o "Renderer '[^']*' chosen" "$log" | tail -1); $(grep -o 'SDL renderer backend: [a-z0-9]*' "$log" | tail -1); $(grep -o 'Rendering frame rate: .*' "$log" | tail -1)"
    qt_stream_checks "$log" no
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log" 25

    # --- quit ----------------------------------------------------------------------------------
    wq_start quit 30 --debug quit "$addr:$base"; wq_wait quit 40 || true; wq_fetch quit
    log="$E2E_ART/qt-quit.log"
    e2e_expect "quit: Qt saw the app still running and the host accepted /cancel" grep -Eq 'Executing request: "/cancel"|Quit response: .*<cancel>1</cancel>' "$log"
    e2e_expect "quit: host reports no running app" test "$(qt_host_currentgame "$h")" = 0
    e2e_expect_int "quit: moonlight exits by itself after the app quit (qt-cli-quit-hang)" "$(wq_res quit killed)" -eq 0
    e2e_expect_int "quit: exit code" "$(wq_res quit exit)" -eq 0
    [ "$E2E_FAILS" -eq 0 ] || qt_tail "$log"

    e2e_done
}
