#!/usr/bin/env bash
# Build moonlight-qt for Windows x64 natively with MSVC on a Windows VM over SSH, the way the
# fork's GitHub CI does (build-win-mac.yml: `powershell ./setup-deps.ps1`, then
# `scripts\build-arch.bat Release x64` with Qt's bin on PATH), and fetch the portable package.
# Usage: tools/build-qt-winvm.sh [path-to-moonlight-qt]       (docs/building.md "Windows VM")
# Config (machine-local, tools/lib/winvm.sh): WINVM_SSH=<ssh target> in the environment or in
#   $WS_ROOT/.env.local (git-ignored); the environment wins, also when set to empty. Empty or WINVM=0 = SKIP.
# Ships the checkout's tracked files (with submodules, at the checked-out commits; uncommitted
#   edits to tracked files included, untracked files not; no .git) to a fresh job dir
#   C:\ci\mlq-build-<id> on the VM, runs the CI steps there, copies back and removes the job dir.
#   build-arch.bat is unchanged; the job only prepares its environment: TEMP/TMP in the job dir,
#   NuGet packages (WiX SDK for the MSI step) cached in C:\ci\cache\nuget, jom 1.1.7 from
#   download.qt.io (sha256-checked, cached in C:\ci\cache\jom_<ver>), the VS Build
#   Tools x64 environment (vcvars64) and VC_REDIST_DLL_PATH set beforehand, because
#   build-arch.bat's vswhere calls lack `-products *` and find only full Visual Studio installs.
#   Like CI: LTCG, windeployqt, MSI, portable zip. Not like CI: no CI_VERSION, so the portable
#   package has an active portable.dat (settings next to the exe) and the version is app/version.txt;
#   no .git on the VM, so the debug log's "commit" is empty.
# Env: BUILD_DIR (default build/qt-winvm-<checkout-name>), KEEP_JOB=1 (leave the VM job dir),
#   WINVM_VCVARS=0 (don't pre-set vcvars64 / VC_REDIST_DLL_PATH: for checkouts whose build-arch.bat
#   has upstream-fix/build-arch-buildtools), WINVM_REBOOT_WAIT (900: how long to wait for the VM
#   after a lost connection before deciding), WINVM_WAIT, WINVM_LOCK_WAIT, WINVM_BUSY_FILE (lib/winvm.sh).
# Output: <BUILD_DIR>/MoonlightPortable-x64.zip (deployed app: Moonlight.exe + Qt/FFmpeg/SDL DLLs,
#   portable.dat), <BUILD_DIR>/build.log, <BUILD_DIR>/.source (commit + tree hash). Used by
#   tools/e2e/tests/qt-windows.sh.
# Prints "RESULT : OK" only if setup-deps.ps1 and build-arch.bat exited 0 and the zip was made by
# this run; "RESULT : SKIP (<why>)" (exit 0) without WINVM_SSH, when the VM is unreachable or busy
# (lock wait over, or WINVM_BUSY_FILE fresh), or lacks the CI's Qt version / VS Build Tools.
# "RESULT : FAILED" otherwise. Part of the qt merge gate (tools/merge-feature.sh, WINVM=0 opts out).
# If the VM reboots during the build (lost connection, new boot time) the tool starts over once;
# other lost connections fail the run: re-run it. A lock left by a killed run is stale after a
# reboot or 10 min without its heartbeat; its job dir is removed by the next lock holder.
# Re-run safe: every run uses a fresh job dir (build-arch.bat rebuilds from scratch anyway); the
# VM lock (C:\ci\mlq.lock) is released on exit and expires when its holder dies or the VM reboots.
set -euo pipefail

. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib/common.sh"
. "$WS_TOOLS/lib/winvm.sh"
ROOT="$WS_ROOT"
SRC="${1:-$ROOT/mine/moonlight-qt}"
SRC="$(cd "$SRC" && pwd)"
refuse_ref_repo "$SRC"
[[ -f "$SRC/moonlight-qt.pro" ]] || die "$SRC is not a moonlight-qt checkout"
BUILD_DIR="${BUILD_DIR:-$ROOT/build/qt-winvm-$(basename "$SRC")}"
ZIP="$BUILD_DIR/MoonlightPortable-x64.zip"

# A run that doesn't build leaves no package behind (the e2e test must not pick up an old one).
rm -f "$ZIP" "$BUILD_DIR/.source"
skip() { echo "RESULT : SKIP ($*)"; exit 0; }
[[ -n "$(winvm_target)" ]] || skip "no Windows VM configured (WINVM_SSH unset or empty in the environment and .env.local, or WINVM=0)"
have ssh && have scp || skip "ssh/scp not found"
have iconv && have base64 || skip "iconv/base64 not found"

QT_VER="$(awk '/os: windows/ {m=1; next} m && /qt_version:/ {print $2; exit}' \
    "$SRC/.github/workflows/build-win-mac.yml" 2>/dev/null | tr -d "\"'")"
[[ -n "$QT_VER" ]] || die "can't read the Windows qt_version from $SRC/.github/workflows/build-win-mac.yml"
# jom (what CI gets from Qt Creator): 1.1.7 from download.qt.io. Not versions.env's 1.1.5: that one
# skips MSVC batch-mode inference rules natively too (links without compiling, LNK1181), the bug the
# Wine image works around with CONFIG+=no_batch. Kept here so the Wine image tag doesn't change.
JOM_URL="https://download.qt.io/official_releases/jom/jom_1_1_7.zip"
JOM_SHA="4c8af345586a9a08fbfd2f613fcac748226d91a75627aa3581b297dd513046fe"
JOM_VER="$(basename "$JOM_URL" .zip)"

if why="$(winvm_busy)"; then skip "$why"; fi
echo ">> VM: $(winvm_target)  checkout: $SRC ($(git -C "$SRC" rev-parse --short HEAD))  Qt $QT_VER"
winvm_wait_up || skip "Windows VM $(winvm_target) unreachable over ssh for ${WINVM_WAIT:-120} s"

# --- prerequisites on the VM (detect only; installing is the host-setup side's job) ----------
rc=0; out="$(winvm_ps <<EOF
\$miss = @()
if (-not (Test-Path 'C:\Qt\\$QT_VER\msvc2022_64\bin\qmake.exe')) { \$miss += 'Qt $QT_VER msvc2022_64 (C:\Qt\\$QT_VER\msvc2022_64)' }
if (-not (Test-Path 'C:\Qt\\$QT_VER\msvc2022_64\bin\windeployqt.exe')) { \$miss += 'windeployqt of Qt $QT_VER' }
\$vs = & "\${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>\$null
if (-not \$vs) { \$miss += 'Visual Studio 2022 Build Tools with MSVC x64' } else {
  if (-not (Get-ChildItem "\$vs\VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT" -Directory -ErrorAction SilentlyContinue)) { \$miss += 'MSVC x64 redistributable (VC\Redist)' } }
if (-not (Get-Command 7z.exe -ErrorAction SilentlyContinue) -and -not (Test-Path 'C:\Program Files\7-Zip\7z.exe')) { \$miss += '7-Zip' }
if (-not (Test-Path '$WINVM_ROOT')) { \$miss += 'work root $WINVM_ROOT' }
if (\$miss.Count) { Write-Output (\$miss -join '; '); exit 3 }
Write-Output \$vs
EOF
)" || rc=$?
case $rc in
    0) VS_DIR="$(printf '%s' "$out" | tr -d '\r' | tail -1)" ;;
    3) skip "VM lacks: $(printf '%s' "$out" | tr -d '\r') (host setup)" ;;
    *) echo "$out"; echo "RESULT : FAILED (VM prerequisite check, exit $rc)"; exit 1 ;;
esac
echo ">> VM prerequisites ok (VS: $VS_DIR)"

# --- source tarball -----------------------------------------------------------------------------
sync_submodules "$SRC"
mkdir -p "$BUILD_DIR"
LIST="$BUILD_DIR/files.txt"; TAR="$BUILD_DIR/src.tar.gz"
# only regular files (submodule gitlinks are listed by their content via --recurse-submodules)
(cd "$SRC" && git ls-files --recurse-submodules | while IFS= read -r f; do [ -f "$f" ] && printf '%s\n' "$f"; done) > "$LIST"
(cd "$SRC" && tar -czf "$TAR" -T "$LIST")
SRC_KEY="$(git -C "$SRC" rev-parse HEAD) $( (cd "$SRC" && tar -cf - -T "$LIST") | cksum | cut -d' ' -f1)"
echo ">> source: $(wc -l < "$LIST" | tr -d ' ') files, $(file_size_human "$TAR") compressed"

# --- lock, ship, build ---------------------------------------------------------------------------
JOB=""
cleanup() {
    # shellcheck disable=SC2319  # the exit status the EXIT trap fires with
    local rc=$?
    if [[ -n "$JOB" && -z "${KEEP_JOB:-}" ]]; then
        printf '%s\n' "if (Test-Path '$JOB') { cmd /c rmdir /s /q '$JOB' }" | winvm_ps >/dev/null 2>&1 || true
    fi
    winvm_unlock
    return $rc
}
trap cleanup EXIT
trap 'exit 130' INT TERM
lrc=0; winvm_lock build || lrc=$?
case $lrc in 0) ;; 2) skip "VM busy: lock C:\\ci\\mlq.lock still held after ${WINVM_LOCK_WAIT:-3600} s" ;;
    3) echo "RESULT : FAILED (taking the VM lock failed with the VM reachable; see above)"; exit 1 ;;
    *) skip "Windows VM $(winvm_target) unreachable while taking the lock" ;; esac
JOB="$(winvm_job_dir build)"
BOOT_ID="$(winvm_boot_id)" || { echo "RESULT : FAILED (can't read the VM's boot time)"; exit 1; }
JOBF="$(printf '%s' "$JOB" | tr '\\' '/')"
CACHE="$WINVM_ROOT\\cache"

# The .cmd runs in a fresh cmd.exe: CI-like environment, then CI's two steps.
CMDF="$BUILD_DIR/build.cmd"
{
cat <<EOF
@echo off
setlocal
cd /d "$JOB\\src" || exit /b 90
set "TEMP=$JOB\\tmp"
set "TMP=$JOB\\tmp"
set "NUGET_PACKAGES=$CACHE\\nuget"
set "DOTNET_CLI_TELEMETRY_OPTOUT=1"
EOF
if [[ "${WINVM_VCVARS:-1}" != 0 ]]; then cat <<EOF
call "$VS_DIR\\VC\\Auxiliary\\Build\\vcvars64.bat" >nul || exit /b 91
for /d %%i in ("$VS_DIR\\VC\\Redist\\MSVC\\*") do if exist "%%i\\x64" for /d %%j in ("%%i\\x64\\Microsoft.VC*.CRT") do set "VC_REDIST_DLL_PATH=%%j"
if not defined VC_REDIST_DLL_PATH exit /b 92
EOF
fi
cat <<EOF
set "PATH=C:\\Qt\\$QT_VER\\msvc2022_64\\bin;$CACHE\\$JOM_VER;C:\\Program Files\\7-Zip;%PATH%"
echo ^>^> step: setup-deps.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\\setup-deps.ps1
if errorlevel 1 exit /b %ERRORLEVEL%
echo ^>^> step: scripts\\build-arch.bat Release x64
call scripts\\build-arch.bat Release x64
exit /b %ERRORLEVEL%
EOF
} | awk '{ printf "%s\r\n", $0 }' > "$CMDF"

T0=$(date +%s)
rc=0; winvm_ps <<EOF || rc=$?
New-Item -ItemType Directory -Force -Path '$JOB\src','$JOB\tmp','$CACHE\nuget' | Out-Null
\$jd = '$CACHE\\$JOM_VER'
if (-not (Test-Path "\$jd\jom.exe")) {
    \$z = '$JOB\tmp\jom.zip'
    curl.exe -s -L -f -o \$z '$JOM_URL'; if (\$LASTEXITCODE) { Write-Output 'jom download failed'; exit 4 }
    if ((Get-FileHash -Algorithm SHA256 \$z).Hash -ne '$JOM_SHA') { Write-Output 'jom sha256 mismatch'; exit 4 }
    Expand-Archive -Path \$z -DestinationPath "\$jd.part" -Force; Move-Item "\$jd.part" \$jd
}
exit 0
EOF
[[ $rc -eq 0 ]] || { echo "RESULT : FAILED (job setup on the VM, exit $rc)"; exit 1; }
winvm_put "$TAR" "$JOBF/src.tar.gz"
winvm_put "$CMDF" "$JOBF/build.cmd"
rc=0; printf '%s\n' "tar -xzf '$JOB\\src.tar.gz' -C '$JOB\\src'; if (\$LASTEXITCODE) { exit 5 }" | winvm_ps || rc=$?
[[ $rc -eq 0 ]] || { echo "RESULT : FAILED (unpacking the source on the VM, exit $rc)"; exit 1; }
T_SHIP=$(( $(date +%s) - T0 ))
echo ">> shipped in ${T_SHIP}s; building in $JOB (setup-deps.ps1 + build-arch.bat Release x64)"

LOG="$BUILD_DIR/build.log"
T1=$(date +%s)
rc=0
winvm_ssh "cmd /c $JOBF/build.cmd 2>&1; exit \$LASTEXITCODE" > "$LOG" 2>&1 </dev/null || rc=$?
T_BUILD=$(( $(date +%s) - T1 ))
# ssh's own failure (255): if the VM rebooted meanwhile (e.g. an unattended Windows Update), start
# over once; the lock and job dir of this attempt are cleaned up first.
# (a Windows Update reboot can take long: wait up to WINVM_REBOOT_WAIT s, default 900)
if [[ $rc -eq 255 ]] && WINVM_WAIT="${WINVM_REBOOT_WAIT:-900}" winvm_wait_up && [[ "$(winvm_boot_id 2>/dev/null)" != "$BOOT_ID" ]]; then
    echo ">> the VM rebooted during the build (after ${T_BUILD}s)"
    if [[ -z "${WINVM_RETRIED:-}" ]]; then
        cleanup || true; trap - EXIT
        echo ">> starting over once"
        exec env WINVM_RETRIED=1 "$0" "$SRC"
    fi
fi
echo ">> build took ${T_BUILD}s (exit $rc); log $LOG"
if [[ $rc -ne 0 ]]; then
    grep -E ' error |error [A-Z]+[0-9]+|fatal error|Build failed|ERROR' "$LOG" | head -20 | cut -c1-300 | sed 's/^/   | /' || true
    tail -15 "$LOG" | cut -c1-300 | sed 's/^/   | /'
    echo "RESULT : FAILED (exit $rc)"; exit 1
fi

# --- fetch the portable package ---------------------------------------------------------------
rc=0; rzip="$(printf '%s\n' "\$z = Get-ChildItem '$JOB\\src\\build\\installer-x64-release\\MoonlightPortable-x64-*.zip' | Select-Object -First 1; if (-not \$z) { exit 6 }; Write-Output \$z.FullName" | winvm_ps)" || rc=$?
[[ $rc -eq 0 ]] || { echo "build-arch.bat exited 0 but made no portable zip"; echo "RESULT : FAILED (no package)"; exit 1; }
rzip="$(printf '%s' "$rzip" | tr -d '\r' | tail -1 | tr '\\' '/')"
winvm_get "$rzip" "$ZIP.part" || { echo "RESULT : FAILED (copying the package back)"; exit 1; }
mv -f "$ZIP.part" "$ZIP"
printf '%s\n' "$SRC_KEY" > "$BUILD_DIR/.source"
echo ">> $ZIP ($(file_size_human "$ZIP")); total $(( $(date +%s) - T0 ))s"
echo "RESULT : OK"
