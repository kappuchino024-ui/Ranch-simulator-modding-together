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
$statusFile = Join-Path $devToolsDir "agent_status.txt"
$menuDumpFile = Join-Path $devToolsDir "agent_menu_dump.txt"
$agentFlag = Join-Path $repoRoot ".agent_test_launch.flag"

function Get-GameProcs {
    @(Get-Process -Name "Ranch_Simulator-Win64-Shipping", "Ranch_Simulator" -ErrorAction SilentlyContinue)
}

function Stop-GameClean {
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

    if (Test-Path $statusFile) { Remove-Item $statusFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path $menuDumpFile) { Remove-Item $menuDumpFile -Force -ErrorAction SilentlyContinue }

    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($agentFlag, "windowed=1", $utf8NoBom)
    New-Item -ItemType Directory -Path $devToolsDir -Force | Out-Null
    [System.IO.File]::WriteAllText($autoloadFlag, $Save, $utf8NoBom)

    Write-Output "[dev_game_ctl] Launching Ranch Simulator (windowed 1280x720, test-only, save=$Save)..."
    Start-Process "steam://rungameid/1119730"

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $seenProc = $false
    while ($sw.Elapsed.TotalSeconds -lt $TimeoutSec) {
        $procs = Get-GameProcs
        if ($procs.Count -gt 0) { $seenProc = $true }
        if (Test-Path $statusFile) {
            $st = (Get-Content $statusFile -Raw -ErrorAction SilentlyContinue).Trim()
            if ($st) {
                Write-Output "[dev_game_ctl] STATUS: $st (elapsed=$([Math]::Round($sw.Elapsed.TotalSeconds, 1))s)"
                return
            }
        }
        Start-Sleep -Milliseconds 500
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
