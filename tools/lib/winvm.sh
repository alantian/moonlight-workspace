# shellcheck shell=bash
# Helpers for driving a Windows build/test VM over SSH (tools/build-qt-winvm.sh,
# tools/e2e/tests/qt-windows.sh). Source after lib/common.sh. bash 3.2 / BSD safe.
#
# Machine-local configuration (never committed; the workspace repo is public):
#   WINVM_SSH      ssh target of the VM, e.g. "user@host" (or a Host alias from ~/.ssh/config).
#                  Read from the environment (also when set to empty), else, only if unset there, from
#                  the line WINVM_SSH=... in $WS_ROOT/.env.local (git-ignored via ".env*"). Empty in
#                  both (or WINVM=0) = the VM tools SKIP. Every setting below is read the same way.
#   WINVM_CLIENT_ADDR  address the VM must use to reach THIS machine (default: the client address of
#                  the VM's ssh session; set it when ssh goes through a jump host or NAT)
#   WINVM_ROOT     work root on the VM (default C:\ci). Jobs use <root>\mlq-<kind>-<id>, the lock
#                  <root>\mlq.lock, caches <root>\cache\... (persistent, see docs/building.md).
#   WINVM_WAIT     seconds to keep retrying an unreachable VM (default 120; it may be rebooting)
#   WINVM_LOCK_WAIT  seconds to wait for the VM lock (default 3600)
#   WINVM_LOCK_STALE, WINVM_LOCK_REBOOT_GRACE  lock staleness (see "VM lock"; tests shorten them);
#                  WINVM_LOCK_TEST_DELAY (tests only) sleeps between judging a lock stale and breaking it
#   WINVM_BUSY_FILE  optional path of a file on THIS machine that another tool (e.g. the owner's
#                  host-setup tooling) holds while it changes the VM; while it exists and is younger
#                  than WINVM_BUSY_MAX_AGE s (default 7200) the VM tools SKIP and never reboot the VM.
#                  Unset = no check. A per-devbox path (each machine has its own host tooling copy).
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
#   winvm_lock KIND / winvm_unlock   VM-wide mutex (see "VM lock"); winvm_unlock is idempotent
#   winvm_job_dir KIND          prints a fresh job dir name (Windows path) for this process
#   winvm_busy                  0 (+ prints why) if WINVM_BUSY_FILE says the VM is being changed
#   winvm_session_info          "<state>:<name> <active sessions of other users>" of the ssh user's
#                               desktop session (state Active|Disc|none), or "unknown" + status 1
#   winvm_boot_id               the VM's last boot time (yyyyMMddHHmmss); status 1 if unknown
#   winvm_reboot_for_session    reboot the VM to restore the auto-logon session (see the function)

winvm_conf() {
    local v isset
    eval "v=\${$1:-}; isset=\${$1+set}"
    # set in the environment (even empty) wins over .env.local; only unset falls back to the file
    if [ -z "$isset" ] && [ -f "$WS_ROOT/.env.local" ]; then
        v="$(sed -n "s/^$1=//p" "$WS_ROOT/.env.local" | tail -1 | sed -e 's/^["'\'']//' -e 's/["'\'']$//')"
    fi
    printf '%s' "$v"
}

# WINVM=0 (or WINVM_SSH set to empty) turns the VM off for every tool: they SKIP.
winvm_target() { [ "${WINVM:-}" = 0 ] || winvm_conf WINVM_SSH; }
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

# winvm_session_info: one line "<state>:<session name> <others>" for the ssh user's desktop session
# (state Active | Disc | none; name "-" when disconnected or none) and the number of Active sessions
# of OTHER users. Prints "unknown" and returns 1 when the VM can't be asked (never guess "none").
winvm_session_info() {
    local out rc=0
    out="$(winvm_ps <<'PS'
$self = 'none:-'; $others = 0; $n = 0
foreach ($l in @(cmd /c "query user 2>nul")) {
    $f = @(($l.TrimStart('>') -split '\s+') | Where-Object { $_ -ne '' })
    if ($f.Count -lt 4 -or $f[0] -eq 'USERNAME') { continue }
    $n++
    # USERNAME [SESSIONNAME] ID STATE ...: SESSIONNAME is empty for a disconnected session
    if ($f[1] -match '^\d+$') { $st = $f[2]; $name = '-' } else { $st = $f[3]; $name = $f[1] }
    if ($f[0] -eq $env:USERNAME) { if ($self -notlike 'Active:*') { $self = "${st}:$name" } }
    elseif ($st -eq 'Active') { $others++ }
}
Write-Output "MLQSESSION $self $others"
PS
)" || rc=$?
    out="$(printf '%s\n' "$out" | tr -d '\r' | sed -n 's/^MLQSESSION //p' | tail -1)"
    if [ $rc -ne 0 ] || [ -z "$out" ]; then echo unknown; return 1; fi
    echo "$out"
}

winvm_boot_id() {
    local out
    out="$(printf '%s\n' "Write-Output ('MLQBOOT ' + (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToString('yyyyMMddHHmmss'))" | winvm_ps)" || return 1
    out="$(printf '%s\n' "$out" | tr -d '\r' | sed -n 's/^MLQBOOT \([0-9]\{14\}\)$/\1/p' | tail -1)"
    [ -n "$out" ] || return 1
    echo "$out"
}

# winvm_reboot_for_session: reboot the VM so that the user's auto-logon console session comes back.
# Call only with the VM lock held. Refuses (returns 4) unless the ssh user's session is explicitly
# Disc or none, no other user has an Active session and WINVM_BUSY_FILE isn't fresh; the ssh user's
# own disconnected session (e.g. an RDP logon left Disc) is rebooted away (owner, 2026-12-03).
# Returns 0: back with an Active session (lock re-stamped); 2: back, lock still ours, but no Active
# session within WINVM_SESSION_WAIT s (default 300); 3: lost the lock or the VM didn't come back:
# the caller must stop (never continue without the lock); 4: refused (nothing done).
winvm_reboot_for_session() {
    local boot0 t0 b info
    info="$(winvm_session_info)" || return 4
    case "$info" in Disc:*" 0"|none:*" 0") ;; *) return 4 ;; esac
    if winvm_busy >/dev/null; then return 4; fi
    boot0="$(winvm_boot_id)" || return 4
    t0=$(date +%s)
    echo ">> rebooting the VM to get the user's console session back ($info; WINVM_REBOOT=0 disables this)" >&2
    winvm_ssh 'shutdown /r /t 0 /c "moonlight e2e: restore the auto-logon console session"' >/dev/null 2>&1 </dev/null || true
    while [ $(( $(date +%s) - t0 )) -lt "${WINVM_SESSION_WAIT:-300}" ]; do
        sleep 10
        b="$(winvm_boot_id 2>/dev/null)" || continue
        [ "$b" != "$boot0" ] || continue
        # first contact after the boot: re-stamp at once (waiters treat a lock from an older boot as
        # stale only after WINVM_LOCK_REBOOT_GRACE s of uptime without a heartbeat)
        winvm_lock_restamp || { echo "!! lost the VM lock across the reboot" >&2; return 3; }
        while [ $(( $(date +%s) - t0 )) -lt "${WINVM_SESSION_WAIT:-300}" ]; do
            info="$(winvm_session_info 2>/dev/null)" || info=unknown
            case "$info" in Active:*) echo ">> VM back after $(( $(date +%s) - t0 )) s, session $info" >&2; return 0 ;; esac
            sleep 5
        done
        return 2
    done
    echo "!! the VM did not come back within ${WINVM_SESSION_WAIT:-300} s" >&2
    return 3
}

# --- VM lock ------------------------------------------------------------------------------------
# One job at a time on the VM (builds and stream tests would distort each other's timing, and
# several devboxes/agents may share the VM). The lock is the directory <root>\mlq.lock (mkdir is
# atomic) with owner.txt = "<token> <boot time> <kind>"; the holder refreshes owner.txt's mtime every
# 60 s from a background loop that ends when the holder's shell is gone (also after kill -9).
# Stale (removable) when its heartbeat is older than WINVM_LOCK_STALE s (default 600: holder killed,
# network gone), or when it was taken in an earlier boot of the VM and neither the heartbeat nor
# the VM's uptime is younger than WINVM_LOCK_REBOOT_GRACE s (default 180: the holder re-stamps it
# on its first contact after a reboot it caused, and its heartbeat touches it within 60 s).
# Breaking a stale lock happens under a second mutex, <root>\mlq.lock.break (mkdir): the breaker
# re-reads owner.txt there and renames + deletes the lock only if it is still the stale one, so of
# two waiters that both judged it stale only one breaks it and the other finds the new owner's
# fresh lock. A break mutex older than 60 s (breaker killed within that second) is removed by
# renaming it to a unique name first.
# Whoever takes the lock removes leftover job dirs (<root>\mlq-*), Moonlight processes started
# from them and moonlight-e2e-* tasks: with the lock held nothing else can be using them.
# winvm_lock KIND -> 0 taken; 1 VM unreachable; 2 still held by someone else after WINVM_LOCK_WAIT s
# (default 3600); 3 lock script failed with the VM reachable (a real fault: callers FAIL).
# A lock whose owner.txt already carries our token counts as taken (a retry after a failure that
# happened after our mkdir).
WINVM_LOCK_TOKEN=""
WINVM_HB_PID=""
winvm_lock() {
    local kind="$1" tok deadline rc out
    tok="$(rand_hex 8)"
    deadline=$(( $(date +%s) + ${WINVM_LOCK_WAIT:-3600} ))
    # set now: if a later step fails after our mkdir, winvm_unlock (cleanup) still removes our lock
    WINVM_LOCK_TOKEN="$tok"
    while :; do
        rc=0
        out="$(winvm_ps <<EOF
\$root = '$WINVM_ROOT'; \$lock = Join-Path \$root 'mlq.lock'; \$brk = Join-Path \$root 'mlq.lock.break'
\$o = Join-Path \$lock 'owner.txt'
\$os = Get-CimInstance Win32_OperatingSystem
\$boot = \$os.LastBootUpTime.ToString('yyyyMMddHHmmss'); \$uptime = ((Get-Date) - \$os.LastBootUpTime).TotalSeconds
function Mlq-Owner { if (Test-Path \$o) { try { return @{ Text = (Get-Content \$o -Raw); Time = (Get-Item \$o).LastWriteTimeUtc } } catch { } }; return \$null }
function Mlq-IsStale(\$ow) {
    if (-not \$ow) { return (((Get-Date) - (Get-Item \$lock).LastWriteTime).TotalSeconds -ge 60) }   # owner.txt never written
    \$age = ((Get-Date).ToUniversalTime() - \$ow.Time).TotalSeconds; \$p = \$ow.Text.Trim() -split ' '
    if (\$age -ge $(( ${WINVM_LOCK_STALE:-600} ))) { return \$true }
    if (\$p.Count -ge 2 -and \$p[1] -ne \$boot -and \$age -ge $(( ${WINVM_LOCK_REBOOT_GRACE:-180} )) -and \$uptime -ge $(( ${WINVM_LOCK_REBOOT_GRACE:-180} ))) { return \$true }
    return \$false
}
\$ow = if (Test-Path \$lock) { Mlq-Owner } else { \$null }
if (\$ow -and \$ow.Text.StartsWith('$tok ')) { Write-Output 'already ours' }
else {
    if (Test-Path \$lock) {
        if (-not (Mlq-IsStale \$ow)) {
            if (\$ow) { \$p = \$ow.Text.Trim() -split ' '; Write-Output ("held by " + \$p[2] + ", heartbeat " + [int]((Get-Date).ToUniversalTime() - \$ow.Time).TotalSeconds + " s ago") } else { Write-Output 'being taken' }
            exit 3
        }
        Start-Sleep -Seconds $(( ${WINVM_LOCK_TEST_DELAY:-0} ))   # (tests: widen the judged-stale -> break window)
        # break it under the break mutex, only if it is still the same stale lock
        if ((Test-Path \$brk) -and ((Get-Date) - (Get-Item \$brk).LastWriteTime).TotalSeconds -ge 60) {
            Rename-Item \$brk ("mlq.lock.break.old-$tok") -ErrorAction SilentlyContinue
            Remove-Item -Recurse -Force (Join-Path \$root "mlq.lock.break.old-$tok") -ErrorAction SilentlyContinue
        }
        & cmd.exe /c ('mkdir "' + \$brk + '" 2>nul')
        if (\$LASTEXITCODE -ne 0) { Write-Output 'someone else is breaking a stale lock'; exit 3 }
        try {
            \$now = if (Test-Path \$lock) { Mlq-Owner } else { \$null }
            \$same = (Test-Path \$lock) -and (((-not \$ow) -and (-not \$now)) -or (\$ow -and \$now -and \$now.Text -eq \$ow.Text -and \$now.Time -eq \$ow.Time))
            if (-not \$same) { Write-Output 'the lock changed hands meanwhile'; exit 3 }
            Write-Output ('removing a stale lock (' + (\$(if (\$ow) { \$ow.Text.Trim() } else { 'no owner' })) + ')')
            Rename-Item \$lock ("mlq.lock.stale-$tok")
            Remove-Item -Recurse -Force (Join-Path \$root "mlq.lock.stale-$tok")
        } finally { Remove-Item -Recurse -Force \$brk -ErrorAction SilentlyContinue }
    }
    & cmd.exe /c ('mkdir "' + \$lock + '" 2>nul')
    if (\$LASTEXITCODE -ne 0) { Write-Output 'lost the race'; exit 3 }
    Set-Content -NoNewline -Path \$o -Value "$tok \$boot $kind"
}
# with the lock held, leftovers of killed jobs are garbage
Get-CimInstance Win32_Process -Filter "Name='Moonlight.exe'" | Where-Object { \$_.ExecutablePath -like "\$root\\mlq-*" } |
    ForEach-Object { Write-Output ("killing leftover Moonlight.exe pid " + \$_.ProcessId); Stop-Process -Id \$_.ProcessId -Force -ErrorAction SilentlyContinue }
Get-ScheduledTask -TaskName 'moonlight-e2e-*' -ErrorAction SilentlyContinue | ForEach-Object {
    Write-Output ("removing leftover task " + \$_.TaskName); Unregister-ScheduledTask -TaskName \$_.TaskName -Confirm:\$false -ErrorAction SilentlyContinue }
Get-ChildItem -Directory -Path \$root | Where-Object { \$_.Name -like 'mlq-*' -or \$_.Name -like 'mlq.lock.stale-*' -or \$_.Name -like 'mlq.lock.break.old-*' } | ForEach-Object {
    Write-Output ("removing leftover " + \$_.Name); cmd /c rmdir /s /q "\$(\$_.FullName)" }
exit 0
EOF
)" || rc=$?
        [ -n "$out" ] && printf '%s\n' "$out" | tr -d '\r' | sed 's/^/>> vm lock: /' >&2
        case $rc in
            0) break ;;
            3) ;;
            255) winvm_wait_up || return 1 ;;   # ssh itself failed: VM rebooting or unreachable
            *) echo "!! vm lock: the lock script failed (exit $rc) with the VM reachable" >&2; return 3 ;;
        esac
        [ "$(date +%s)" -ge "$deadline" ] && return 2
        sleep 15
    done
    # heartbeat (also keeps the lock alive while a long build runs in one ssh call); it stops as soon
    # as the shell that took the lock is gone, so a killed holder's lock goes stale
    (
        holder=$$
        while sleep 60; do
            kill -0 "$holder" 2>/dev/null || exit 0
            printf '%s\n' "\$o = '$WINVM_ROOT\\mlq.lock\\owner.txt'; if ((Test-Path \$o) -and (Get-Content \$o -Raw).StartsWith('$tok ')) { (Get-Item \$o).LastWriteTime = Get-Date }" \
                | winvm_ps >/dev/null 2>&1 || true
        done
    ) </dev/null >/dev/null 2>&1 &
    WINVM_HB_PID=$!
    return 0
}

# After a reboot the lock's boot stamp is old: re-stamp it (and its heartbeat) if it is still ours.
# 1 if someone else took it meanwhile or it can't be checked.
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
if ((Test-Path \$o) -and (Get-Content \$o -Raw).StartsWith('$WINVM_LOCK_TOKEN ')) {
    Rename-Item \$lock 'mlq.lock.stale-$WINVM_LOCK_TOKEN'; Remove-Item -Recurse -Force '$WINVM_ROOT\\mlq.lock.stale-$WINVM_LOCK_TOKEN' }
EOF
    WINVM_LOCK_TOKEN=""
}
