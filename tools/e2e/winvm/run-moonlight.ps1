# Runs Moonlight.exe on the Windows VM for tools/e2e/tests/qt-windows.sh (Windows PowerShell 5.1).
#   run-moonlight.ps1 -Dir <job dir> -Name <run name> [-Timeout <s>]
# Reads the Moonlight arguments from <Dir>\<Name>.args (one per line; a file, so that arguments such
# as --debug never meet PowerShell's own parameter parsing, also under `powershell -File`), starts
# <Dir>\app\Moonlight.exe with the working directory <Dir>\app (portable.dat there: settings
# next to the exe) and stderr redirected into <Dir>\<Name>.log (Moonlight then logs there instead of
# a file in %TEMP%), stdout appended to it at the end. Control files the devbox side creates in <Dir>:
#   <Name>.stop  ask the app to quit like a user closing its window: WM_CLOSE to every top-level
#                window of the process (only works from the same window station, i.e. from here)
#   <Name>.kill  Stop-Process -Force
# On exit writes <Name>.result (key=value lines): exit (exit code, or "none" when killed),
# closed (windows WM_CLOSE was posted to), stop_to_exit_ms, killed (0/1), timeout (0/1).
# Environment for the app: QT_QPA_PLATFORM, SDL_* etc. are inherited from the caller.
param(
    [Parameter(Mandatory = $true)][string]$Dir,
    [Parameter(Mandatory = $true)][string]$Name,
    [int]$Timeout = 120
)
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class MlqWin {
    delegate bool EnumProc(IntPtr hWnd, IntPtr lParam);
    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lParam);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr hWnd, uint msg, IntPtr w, IntPtr l);
    public static int CloseWindowsOf(uint pid) {
        var hs = new List<IntPtr>();
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); if (p == pid) hs.Add(h); return true; }, IntPtr.Zero);
        foreach (var h in hs) PostMessage(h, 0x0010 /* WM_CLOSE */, IntPtr.Zero, IntPtr.Zero);
        return hs.Count;
    }
}
'@
$log = Join-Path $Dir "$Name.log"
$stop = Join-Path $Dir "$Name.stop"
$kill = Join-Path $Dir "$Name.kill"
$result = Join-Path $Dir "$Name.result"
Remove-Item -Force -ErrorAction SilentlyContinue $stop, $kill, $result
$app = Join-Path $Dir 'app'
$AppArgs = @(Get-Content -Path (Join-Path $Dir "$Name.args") | Where-Object { $_ -ne '' })
# Start-Process redirects into files, i.e. Moonlight gets real file handles as stdout/stderr and keeps
# its log there (a GUI-subsystem exe; cmd /c wouldn't wait for it, nor report its exit code).
# stdout (CLI output such as `list`) goes to <Name>.out and is appended to the log at the end.
$out = Join-Path $Dir "$Name.out"
$quoted = ($AppArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
$p = Start-Process -FilePath (Join-Path $app 'Moonlight.exe') -ArgumentList $quoted -WorkingDirectory $app `
    -RedirectStandardOutput $out -RedirectStandardError $log -NoNewWindow -PassThru
$null = $p.Handle   # keep a handle open, or ExitCode is lost once the process is gone
$ml = [uint32]$p.Id
$deadline = (Get-Date).AddSeconds($Timeout)
$closed = 0; $stopAt = $null; $killed = 0; $timedOut = 0
while (-not $p.HasExited) {
    if ((Test-Path $stop) -and -not $stopAt) {
        $stopAt = Get-Date
        $closed = [MlqWin]::CloseWindowsOf($ml)
    }
    if ((Test-Path $kill) -or (Get-Date) -gt $deadline) {
        if (-not (Test-Path $kill)) { $timedOut = 1 }
        Stop-Process -Id $ml -Force -ErrorAction SilentlyContinue
        $killed = 1
        $p.WaitForExit(5000) | Out-Null
        break
    }
    Start-Sleep -Milliseconds 200
}
$p.WaitForExit(5000) | Out-Null
if (Test-Path $out) { Get-Content $out | Add-Content $log; Remove-Item $out }
$ms = if ($stopAt) { [int]((Get-Date) - $stopAt).TotalMilliseconds } else { -1 }
$code = if ($killed) { 'none' } else { $p.ExitCode }
Set-Content -Path $result -Value @("exit=$code", "closed=$closed", "stop_to_exit_ms=$ms", "killed=$killed", "timeout=$timedOut", "pid=$ml")
exit 0
