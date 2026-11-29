param(
    [ValidateSet("stop", "start", "restart", "status")]
    [string]$Action = "status",
    [string]$Save = "test2",
    [int]$TimeoutSec = 90
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$syncScript = Join-Path $PSScriptRoot "sync_mods.ps1"
$gameDir = "D:\Steam\steamapps\common\Ranch Simulator"
$ucasPath = Join-Path $gameDir "Ranch_Simulator\Content\Paks\~mods\RanchAutomation_P.ucas"
$devToolsDir = Join-Path $gameDir "Ranch_Simulator\Binaries\Win64\ue4ss\Mods\RanchDevTools\Scripts"
$autoloadFlag = Join-Path $devToolsDir "agent_autoload.flag"
$sessionFlag = Join-Path $devToolsDir "agent_test_session.flag"
$statusFile = Join-Path $devToolsDir "agent_status.txt"
$menuDumpFile = Join-Path $devToolsDir "agent_menu_dump.txt"
$agentFlag = Join-Path $repoRoot ".agent_test_launch.flag"

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class DevFocusGuard {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT lpPoint);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] public static extern bool ClipCursor(IntPtr lpRect);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hWndInsertAfter, int X, int Y, int cx, int cy, uint uFlags);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
}
"@ -ErrorAction SilentlyContinue

function Release-GameFocusAndMouse {
    param(
        [IntPtr]$PrevHwnd,
        [int]$OrigX,
        [int]$OrigY
    )
    try { [void][DevFocusGuard]::ClipCursor([IntPtr]::Zero) } catch {}
    $gameProc = Get-Process -Name "Ranch_Simulator-Win64-Shipping" -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $gameProc) { return }
    $gh = $gameProc.MainWindowHandle
    if ($gh -eq [IntPtr]::Zero) { return }

    # Keep game window behind user's active windows without activating it
    [void][DevFocusGuard]::SetWindowPos($gh, [IntPtr]1, 0, 0, 0, 0, 0x0013) # HWND_BOTTOM | NOSIZE | NOMOVE | NOACTIVATE
    $fg = [DevFocusGuard]::GetForegroundWindow()
    if ($fg -eq $gh -and $PrevHwnd -ne [IntPtr]::Zero -and $PrevHwnd -ne $gh) {
        [void][DevFocusGuard]::SetForegroundWindow($PrevHwnd)
        $pt = New-Object DevFocusGuard+POINT
        if ([DevFocusGuard]::GetCursorPos([ref]$pt)) {
            $gr = New-Object DevFocusGuard+RECT
            if ([DevFocusGuard]::GetWindowRect($gh, [ref]$gr)) {
                if ($pt.X -ge $gr.Left -and $pt.X -le $gr.Right -and $pt.Y -ge $gr.Top -and $pt.Y -le $gr.Bottom) {
                    [void][DevFocusGuard]::SetCursorPos($OrigX, $OrigY)
                }
            }
        }
    }
}

function Get-GameProcs {
    @(Get-Process -Name "Ranch_Simulator-Win64-Shipping", "Ranch_Simulator" -ErrorAction SilentlyContinue)
}

function Stop-GameClean {
    if (Test-Path $sessionFlag) { Remove-Item $sessionFlag -Force -ErrorAction SilentlyContinue }
    if (Test-Path $autoloadFlag) { Remove-Item $autoloadFlag -Force -ErrorAction SilentlyContinue }
    $procs = Get-GameProcs
    if ($procs.Count -eq 0) {
        Write-Output "[dev_game_ctl] Game is not running."
        return
    }
    Write-Output "[dev_game_ctl] Stopping $($procs.Count) game process(es)..."
    foreach ($p in $procs) {
        try {
            if ($p.MainWindowHandle -ne [IntPtr]::Zero) {
                $null = $p.CloseMainWindow()
            }
        } catch {}
    }
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.Elapsed.TotalSeconds -lt 4.0) {
        if ((Get-GameProcs).Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    foreach ($p in (Get-GameProcs)) {
        try { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } catch {}
    }
    while ($sw.Elapsed.TotalSeconds -lt 12.0) {
        $locked = $false
        if (Test-Path $ucasPath) {
            try {
                $fs = [System.IO.File]::Open($ucasPath, 'Open', 'ReadWrite', 'None')
                $fs.Close()
            } catch {
                $locked = $true
            }
        }
        if (-not $locked -and (Get-GameProcs).Count -eq 0) { break }
        Start-Sleep -Milliseconds 250
    }
    Write-Output "[dev_game_ctl] Game stopped cleanly."
}

function Start-GameTest {
    & $syncScript | Out-Null

    $prevHwnd = [DevFocusGuard]::GetForegroundWindow()
    $origPt = New-Object DevFocusGuard+POINT
    [void][DevFocusGuard]::GetCursorPos([ref]$origPt)

    if (Test-Path $statusFile) { Remove-Item $statusFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path $menuDumpFile) { Remove-Item $menuDumpFile -Force -ErrorAction SilentlyContinue }

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($agentFlag, "windowed=1`nnosound=1", $utf8NoBom)
    New-Item -ItemType Directory -Path $devToolsDir -Force | Out-Null
    [System.IO.File]::WriteAllText($autoloadFlag, $Save, $utf8NoBom)
    [System.IO.File]::WriteAllText($sessionFlag, "invisible=1`nhideHud=1`nunlockMouse=1`nclearNoon=1`n", $utf8NoBom)

    Write-Output "[dev_game_ctl] Launching Ranch Simulator (muted 1280x720, test-only, save=$Save)..."
    Start-Process "steam://rungameid/1119730"

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $seenProc = $false
    while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        $procs = Get-GameProcs
        if ($procs.Count -gt 0) {
            $seenProc = $true
            Release-GameFocusAndMouse -PrevHwnd $prevHwnd -OrigX $origPt.X -OrigY $origPt.Y
        }
        if (Test-Path $statusFile) {
            $st = (Get-Content $statusFile -Raw -ErrorAction SilentlyContinue).Trim()
            if ($st) {
                # Guard briefly right after world load against engine mouse-capture on first tick
                for ($g = 0; $g -lt 6; $g++) {
                    Start-Sleep -Milliseconds 250
                    Release-GameFocusAndMouse -PrevHwnd $prevHwnd -OrigX $origPt.X -OrigY $origPt.Y
                }
                Write-Output "[dev_game_ctl] STATUS: $st (elapsed=$([Math]::Round($sw.Elapsed.TotalSeconds, 1))s)"
                return
            }
        }
        Start-Sleep -Milliseconds 250
    }
    Write-Warning "[dev_game_ctl] Timed out after ${TimeoutSec}s (seenProc=$seenProc)."
}

switch ($Action) {
    "status" {
        $procs = Get-GameProcs
        $st = if (Test-Path $statusFile) { (Get-Content $statusFile -Raw -ErrorAction SilentlyContinue).Trim() } else { "NONE" }
        Write-Output "RunningProcs=$($procs.Count) AgentStatus=$st"
    }
    "stop" {
        Stop-GameClean
    }
    "start" {
        Start-GameTest
    }
    "restart" {
        Stop-GameClean
        Start-GameTest
    }
}
