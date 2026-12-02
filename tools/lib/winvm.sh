# shellcheck shell=bash
# Helpers for driving a Windows build/test VM over SSH (tools/build-qt-winvm.sh,
# tools/e2e/tests/qt-windows.sh). Source after lib/common.sh. bash 3.2 / BSD safe.
#
# Machine-local configuration (never committed; the workspace repo is public):
#   WINVM_SSH      ssh target of the VM, e.g. "user@host" (or a Host alias from ~/.ssh/config).
#                  Read from the environment, else from the line WINVM_SSH=... in $WS_ROOT/.env.local
#                  (git-ignored via ".env*"). Unset = the VM tools SKIP.
#   WINVM_ROOT     work root on the VM (default C:\ci). Jobs use <root>\mlq-<kind>-<id>, the lock
#                  <root>\mlq.lock, caches <root>\cache\... (persistent, see docs/building.md).
#   WINVM_WAIT     seconds to keep retrying an unreachable VM (default 120; it may be rebooting)
#   WINVM_LOCK_WAIT  seconds to wait for the VM lock (default 3600)
#   WINVM_BUSY_FILE  optional path of a file on THIS machine that another tool (e.g. the owner's
#                  host-setup tooling) holds while it changes the VM; while it exists and is younger
#                  than WINVM_BUSY_MAX_AGE s (default 7200) the VM tools SKIP and never reboot the VM.
#                  Unset = no check.
#   WINVM_REBOOT   0 = never reboot the VM to get the user's console session back (tests/qt-windows.sh)
# What the VM must provide (docs/building.md "Windows VM"): OpenSSH server with key auth whose
# default shell is Windows PowerShell; Visual Studio 2022 Build Tools (MSVC x64 + Windows SDK);
# Qt <ver>\msvc2022_64 under C:\Qt (the version of the fork's Windows CI); 7-Zip on PATH; curl.exe
# and tar.exe (built into Windows 10+); outbound internet; the work root excluded from Defender.
#
# Functions:
#   winvm_conf KEY              value of KEY from the environment, else from $WS_ROOT/.env.local
#   winvm_target                the ssh target (empty if not configured)
#   winvm_ssh ARGS...           ssh to the VM (batch mode, keepalives)
#   winvm_ps                    run the PowerShell script on stdin on the VM (-EncodedCommand);
#                               exit status = the script's `exit N`
#   winvm_wait_up               wait up to WINVM_WAIT s until the VM answers; 1 if it never does
#   winvm_put LOCAL REMOTE      scp a file to the VM (REMOTE like C:/ci/x/y)
#   winvm_get REMOTE LOCAL      scp a file from the VM
#   winvm_lock KIND / winvm_unlock   VM-wide mutex (see below); winvm_unlock is idempotent
#   winvm_job_dir KIND          prints a fresh job dir name (Windows path) for this process
#   winvm_busy                  0 (+ prints why) if WINVM_BUSY_FILE says the VM is being changed
#   winvm_session               state of the ssh user's desktop session: "Active <name>",
#                               "Disc <name>" or "none" (from `query user`)
#   winvm_boot_id               the VM's last boot time (yyyyMMddHHmmss)
#   winvm_reboot_for_session    reboot the VM (lock held, no session Active) and wait up to
#                               WINVM_SESSION_WAIT s (default 300) for an Active session; re-stamps the lock

winvm_conf() {
    local v
    eval "v=\${$1:-}"
    if [ -z "$v" ] && [ -f "$WS_ROOT/.env.local" ]; then
        v="$(sed -n "s/^$1=//p" "$WS_ROOT/.env.local" | tail -1 | sed -e 's/^["'\'']//' -e 's/["'\'']$//')"
    fi
    printf '%s' "$v"
}

winvm_target() { winvm_conf WINVM_SSH; }
WINVM_ROOT="${WINVM_ROOT:-C:\\ci}"

# One shared connection per target for a minute (ControlMaster): each call then costs only the
# remote shell's start, not a new ssh handshake. A master that died (VM reboot) is replaced.
WINVM_SSH_OPTS="-o BatchMode=yes -o LogLevel=ERROR -o ConnectTimeout=10 -o ServerAliveInterval=15 -o ServerAliveCountMax=8 -o ControlMaster=auto -o ControlPersist=60 -o ControlPath=${TMPDIR:-/tmp}/wvm-%C"
winvm_ssh() {
    # shellcheck disable=SC2086
    ssh $WINVM_SSH_OPTS "$(winvm_target)" "$@"
}

# PowerShell script from stdin -> -EncodedCommand (UTF-16LE base64): no quoting problems.
winvm_ps() {
    local enc
    enc="$( { printf '$ErrorActionPreference = "Stop"; $ProgressPreference = "SilentlyContinue"\n'; cat; } \
        | iconv -f UTF-8 -t UTF-16LE | base64 | tr -d '\n')"
    # shellcheck disable=SC2016  # $LASTEXITCODE is for the remote PowerShell
    winvm_ssh "powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -OutputFormat Text -EncodedCommand $enc; exit \$LASTEXITCODE" </dev/null
}

winvm_wait_up() {
    local deadline=$(( $(date +%s) + ${WINVM_WAIT:-120} ))
    while :; do
        winvm_ssh 'exit 0' >/dev/null 2>&1 </dev/null && return 0
        [ "$(date +%s)" -ge "$deadline" ] && return 1
        sleep 10
    done
}

# shellcheck disable=SC2086
winvm_put() { scp -q $WINVM_SSH_OPTS "$1" "$(winvm_target):$2"; }
# shellcheck disable=SC2086
winvm_get() { scp -q $WINVM_SSH_OPTS "$(winvm_target):$1" "$2"; }

winvm_job_dir() { printf '%s\\mlq-%s-%s' "$WINVM_ROOT" "$1" "$(rand_hex 4)"; }

winvm_mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
winvm_busy() {
    local f; f="$(winvm_conf WINVM_BUSY_FILE)"
    [ -n "$f" ] && [ -e "$f" ] || return 1
    # (find -mmin works with GNU and BSD find)
    [ -n "$(find "$f" -prune -mmin "-$(( ${WINVM_BUSY_MAX_AGE:-7200} / 60 ))" 2>/dev/null)" ] || return 1
    echo "the VM is being changed by another tool (WINVM_BUSY_FILE is $(( ( $(date +%s) - $(winvm_mtime "$f") ) / 60 )) min old)"
    return 0
}

winvm_session() {
    winvm_ps <<'PS' | tr -d '\r'
$st = 'none'
foreach ($l in @(cmd /c "query user 2>nul")) {
    $f = @(($l.TrimStart('>') -split '\s+') | Where-Object { $_ -ne '' })
    if ($f.Count -ge 4 -and $f[0] -eq $env:USERNAME) {
        # USERNAME [SESSIONNAME] ID STATE ...: SESSIONNAME is empty for a disconnected session
        if ($f[1] -match '^\d+$') { $s = "$($f[2]) -" } else { $s = "$($f[3]) $($f[1])" }
        if ($st -notlike 'Active *') { $st = $s }
    }
}
Write-Output $st
PS
}

winvm_boot_id() {
    printf '%s\n' "(Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('yyyyMMddHHmmss')" | winvm_ps | tr -d '\r'
}

winvm_reboot_for_session() {
    local boot0 t0 b st
    boot0="$(winvm_boot_id)" || return 1
    t0=$(date +%s)
    echo ">> rebooting the VM to get the user's console session back (WINVM_REBOOT=0 disables this)" >&2
    winvm_ssh 'shutdown /r /t 0 /c "moonlight e2e: restore the auto-logon console session"' >/dev/null 2>&1 </dev/null || true
    while [ $(( $(date +%s) - t0 )) -lt "${WINVM_SESSION_WAIT:-300}" ]; do
        sleep 10
        b="$(winvm_boot_id 2>/dev/null </dev/null)" || continue
        [ -n "$b" ] && [ "$b" != "$boot0" ] || continue
        winvm_lock_restamp || { echo "!! lost the VM lock across the reboot" >&2; return 1; }
        st="$(winvm_session 2>/dev/null </dev/null)"
        case "$st" in Active*) echo ">> VM back after $(( $(date +%s) - t0 )) s, session $st" >&2; return 0 ;; esac
    done
    return 1
}

# --- VM lock ------------------------------------------------------------------------------------
# One job at a time on the VM (builds and stream tests would distort each other's timing, and
# several devboxes/agents may share the VM). The lock is the directory <root>\mlq.lock (mkdir is
# atomic) with owner.txt = "<token> <boot time> <kind>". The holder refreshes owner.txt's mtime
# every 60 s from a background loop. A lock is stale when the VM rebooted since it was taken
# (boot time differs) or its heartbeat is older than 10 min (holder killed with -9, network gone);
# a stale lock is removed. On taking the lock, leftover job dirs (<root>\mlq-*) and Moonlight
# processes started from them are removed: with the lock held, nothing else can be using them.
WINVM_LOCK_TOKEN=""
WINVM_HB_PID=""
winvm_lock() {
    local kind="$1" tok deadline rc out
    tok="$(rand_hex 8)"
    deadline=$(( $(date +%s) + ${WINVM_LOCK_WAIT:-3600} ))
    while :; do
        rc=0
        out="$(winvm_ps <<EOF
\$root = '$WINVM_ROOT'; \$lock = Join-Path \$root 'mlq.lock'
\$boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('yyyyMMddHHmmss')
if (Test-Path \$lock) {
    \$o = Join-Path \$lock 'owner.txt'
    \$stale = \$true
    if (Test-Path \$o) {
        \$f = Get-Item \$o; \$parts = (Get-Content \$o -Raw).Trim() -split ' '
        \$age = ((Get-Date) - \$f.LastWriteTime).TotalSeconds
        if (\$parts.Count -ge 2 -and \$parts[1] -eq \$boot -and \$age -lt 600) { \$stale = \$false }
        if (-not \$stale) { Write-Output ("held by " + \$parts[2] + ", heartbeat " + [int]\$age + " s ago"); exit 3 }
    } elseif (((Get-Date) - (Get-Item \$lock).LastWriteTime).TotalSeconds -lt 60) { Write-Output 'being taken'; exit 3 }
    Write-Output 'removing a stale lock'
    Remove-Item -Recurse -Force \$lock
}
& cmd.exe /c ('mkdir "' + \$lock + '" 2>nul')
if (\$LASTEXITCODE -ne 0) { Write-Output 'lost the race'; exit 3 }
Set-Content -NoNewline -Path (Join-Path \$lock 'owner.txt') -Value "$tok \$boot $kind"
# with the lock held, leftovers of killed jobs are garbage
Get-CimInstance Win32_Process -Filter "Name='Moonlight.exe'" | Where-Object { \$_.ExecutablePath -like "\$root\\mlq-*" } |
    ForEach-Object { Write-Output ("killing leftover Moonlight.exe pid " + \$_.ProcessId); Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }
Get-ScheduledTask -TaskName 'moonlight-e2e-*' -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Output ("removing leftover task " + \$_.TaskName); Unregister-ScheduledTask -TaskName \$_.TaskName -Confirm:\$false }
Get-ChildItem -Directory -Path \$root -Filter 'mlq-*' | ForEach-Object {
    Write-Output ("removing leftover job dir " + \$_.Name); cmd /c rmdir /s /q "\$(\$_.FullName)" }
exit 0
EOF
)" || rc=$?
        [ -n "$out" ] && printf '%s\n' "$out" | sed 's/^/>> vm lock: /' >&2
        if [ $rc -eq 0 ]; then break; fi
        if [ $rc -ne 3 ] && ! winvm_wait_up; then return 1; fi
        [ "$(date +%s)" -ge "$deadline" ] && return 2
        sleep 15
    done
    WINVM_LOCK_TOKEN="$tok"
    # heartbeat (also keeps the lock alive while a long build runs in one ssh call)
    (
        while sleep 60; do
            printf '%s\n' "\$o = '$WINVM_ROOT\\mlq.lock\\owner.txt'; if ((Test-Path \$o) -and (Get-Content \$o -Raw).StartsWith('$tok ')) { (Get-Item \$o).LastWriteTime = Get-Date }" \
                | winvm_ps >/dev/null 2>&1 || true
        done
    ) </dev/null >/dev/null 2>&1 &
    WINVM_HB_PID=$!
    return 0
}

# After a reboot the lock's boot stamp is old (= stale for everyone else): re-stamp it if it is
# still ours. 1 if someone else took it meanwhile.
winvm_lock_restamp() {
    [ -n "$WINVM_LOCK_TOKEN" ] || return 1
    winvm_ps >/dev/null 2>&1 <<EOF
\$o = '$WINVM_ROOT\\mlq.lock\\owner.txt'
if (-not ((Test-Path \$o) -and (Get-Content \$o -Raw).StartsWith('$WINVM_LOCK_TOKEN '))) { exit 1 }
\$p = (Get-Content \$o -Raw).Trim() -split ' '
\$p[1] = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('yyyyMMddHHmmss')
Set-Content -NoNewline -Path \$o -Value (\$p -join ' ')
exit 0
EOF
}

winvm_unlock() {
    if [ -n "$WINVM_HB_PID" ]; then kill "$WINVM_HB_PID" 2>/dev/null || true; wait "$WINVM_HB_PID" 2>/dev/null || true; WINVM_HB_PID=""; fi
    [ -n "$WINVM_LOCK_TOKEN" ] || return 0
    winvm_ps >/dev/null 2>&1 <<EOF || true
\$lock = '$WINVM_ROOT\\mlq.lock'; \$o = Join-Path \$lock 'owner.txt'
if ((Test-Path \$o) -and (Get-Content \$o -Raw).StartsWith('$WINVM_LOCK_TOKEN ')) { Remove-Item -Recurse -Force \$lock }
EOF
    WINVM_LOCK_TOKEN=""
}
