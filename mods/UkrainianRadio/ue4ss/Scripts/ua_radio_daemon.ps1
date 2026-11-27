# UkrainianRadio v1.0 Background Audio Daemon for Ranch Simulator
# Fetches live Ukrainian FM stations from the free Radio Browser API (no API key required!)
# and streams MP3/AAC audio via Windows built-in WMPlayer.OCX.
# Auto-exits cleanly when Ranch Simulator closes or when QUIT command is received.

param(
    [string]$WorkDir = $PSScriptRoot,
    [switch]$TestMode
)

$ErrorActionPreference = "SilentlyContinue"
Add-Type -AssemblyName System.Windows.Forms

$cmdFile   = Join-Path $WorkDir "radio_cmd.txt"
$cacheFile = Join-Path $WorkDir "stations_cache.txt"
$stateFile = Join-Path $WorkDir "radio_state.txt"
$pidFile   = Join-Path $WorkDir "radio_daemon.pid"

# Kill any previous daemon instance cleanly
if (Test-Path $pidFile) {
    $oldPid = (Get-Content $pidFile -Raw).Trim()
    if ($oldPid -match '^\d+$' -and [int]$oldPid -ne $PID) {
        Stop-Process -Id ([int]$oldPid) -Force -ErrorAction SilentlyContinue
    }
}
Set-Content -Path $pidFile -Value "$PID" -Encoding ASCII

# Fallback curated Ukrainian stations (used only if Radio Browser API is unreachable)
$fallbackStations = @(
    @{ name = "Hit FM Ukraine";         url = "https://online.hitfm.ua/HitFM_HD" },
    @{ name = "Hit FM Ukrainian Hits";  url = "http://online.hitfm.ua/HitFM_Ukr" },
    @{ name = "Kiss FM 106.5";          url = "https://online.kissfm.ua/KissFM_HD" },
    @{ name = "Kiss FM Ukrainian";      url = "https://online.kissfm.ua/KissFM_Ukr" },
    @{ name = "Radio ROKS HardnHeavy";  url = "http://online.radioroks.ua/RadioROKS_HardnHeavy_HD" },
    @{ name = "Radio ROKS Ballads";     url = "http://online.radioroks.ua/RadioROKS_Ballads" },
    @{ name = "Lux FM 103.1";           url = "http://lux.radio.tvstitch.com/kyiv/lux_adv_sd" },
    @{ name = "Melodia FM";             url = "https://online.melodiafm.ua/MelodiaFM" },
    @{ name = "Lounge FM";              url = "https://cast.mediaonline.net.ua/loungefm320" },
    @{ name = "Radio NV";               url = "http://91.218.212.84:8000/radionv.mp3" },
    @{ name = "Radio Gold Ukraine";     url = "https://online.radioplayer.ua/RadioGold" }
)

function Fetch-UkrainianStations {
    $mirrors = @(
        "https://de1.api.radio-browser.info/json/stations/bycountrycodeexact/UA?order=clickcount&reverse=true&limit=40&hidebroken=true",
        "https://at1.api.radio-browser.info/json/stations/bycountrycodeexact/UA?order=clickcount&reverse=true&limit=40&hidebroken=true",
        "https://nl1.api.radio-browser.info/json/stations/bycountrycodeexact/UA?order=clickcount&reverse=true&limit=40&hidebroken=true"
    )
    $headers = @{ "User-Agent" = "RanchSimulatorUkrainianRadio/1.0" }
    $list = New-Object System.Collections.ArrayList
    $seenUrls = @{}

    foreach ($apiUrl in $mirrors) {
        try {
            $resp = Invoke-RestMethod -Uri $apiUrl -Headers $headers -TimeoutSec 8
            if ($resp -and $resp.Count -gt 0) {
                foreach ($st in $resp) {
                    $u = [string]$st.url_resolved
                    $c = [string]$st.codec
                    $n = ([string]$st.name).Trim() -replace '[\r\n|]', ' '
                    if ($u -and ($u -match '^https?://') -and ($c -match 'MP3|AAC') -and ($u -notmatch '\.m3u8(\?|$)') -and -not $seenUrls.ContainsKey($u)) {
                        $seenUrls[$u] = $true
                        [void]$list.Add(@{ name = $n; url = $u })
                        if ($list.Count -ge 18) { break }
                    }
                }
                if ($list.Count -ge 5) { return $list }
            }
        } catch {
            # Try next mirror
        }
    }
    return $fallbackStations
}

$stations = Fetch-UkrainianStations

# Write station index cache (UTF-8) so Lua knows exact count & names
$lines = New-Object System.Collections.ArrayList
for ($i = 0; $i -lt $stations.Count; $i++) {
    [void]$lines.Add(("{0}|{1}|{2}" -f ($i + 1), $stations[$i].name, $stations[$i].url))
}
[System.IO.File]::WriteAllLines($cacheFile, $lines, [System.Text.Encoding]::UTF8)

$wmp = New-Object -ComObject WMPlayer.OCX
$wmp.settings.autoStart = $true
$wmp.settings.volume = 45

$lastCmdText = ""
$currentIdx = 0
$isPlaying = $false
$gameSeenOnce = $false
$lastProcCheck = [DateTime]::UtcNow

Set-Content -Path $stateFile -Value ("READY|" + $stations.Count) -Encoding UTF8

while ($true) {
    [System.Windows.Forms.Application]::DoEvents()

    if (Test-Path $cmdFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($cmdFile, [System.Text.Encoding]::UTF8).Trim()
            if ($raw -and $raw -ne $lastCmdText) {
                $lastCmdText = $raw
                $parts = $raw -split '\|'
                $cmd = $parts[0].ToUpperInvariant()

                if ($cmd -eq "QUIT") {
                    $wmp.controls.stop()
                    $wmp.close()
                    Set-Content -Path $stateFile -Value "STOPPED|QUIT" -Encoding UTF8
                    break
                } elseif ($cmd -eq "STOP") {
                    $wmp.controls.stop()
                    $isPlaying = $false
                    Set-Content -Path $stateFile -Value "STOPPED" -Encoding UTF8
                } elseif ($cmd -eq "VOL" -and $parts.Length -ge 2) {
                    $vol = [Math]::Max(0, [Math]::Min(100, [int]$parts[1]))
                    $wmp.settings.volume = $vol
                } elseif ($cmd -eq "PLAY" -and $parts.Length -ge 2) {
                    $idx = [int]$parts[1]
                    if ($idx -lt 1 -or $idx -gt $stations.Count) { $idx = 1 }
                    if ($parts.Length -ge 3) {
                        $vol = [Math]::Max(0, [Math]::Min(100, [int]$parts[2]))
                        $wmp.settings.volume = $vol
                    }
                    $st = $stations[$idx - 1]
                    $currentIdx = $idx
                    $wmp.controls.stop()
                    $wmp.URL = $st.url
                    $wmp.controls.play()
                    $isPlaying = $true
                    Set-Content -Path $stateFile -Value ("PLAYING|{0}|{1}" -f $idx, $st.name) -Encoding UTF8
                }
            }
        } catch {
            # Ignore transient file lock while Lua writes
        }
    }

    # Auto-exit cleanly when Ranch Simulator closes (unless running standalone -TestMode)
    if (-not $TestMode) {
        $now = [DateTime]::UtcNow
        if (($now - $lastProcCheck).TotalSeconds -ge 3.0) {
            $lastProcCheck = $now
            $proc = Get-Process -Name "Ranch_Simulator*" -ErrorAction SilentlyContinue
            if ($proc) {
                $gameSeenOnce = $true
            } elseif ($gameSeenOnce) {
                $wmp.controls.stop()
                $wmp.close()
                break
            }
        }
    }

    Start-Sleep -Milliseconds 60
}

Remove-Item -Path $pidFile -Force -ErrorAction SilentlyContinue
