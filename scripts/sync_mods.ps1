param(
    [string[]]$Mods = @(),
    [string]$GamePath = "",
    [string]$BackupRoot = "",
    [switch]$Quiet,
    [string]$ManifestPath = ""
)
$ErrorActionPreference = "Stop"

function Write-Log {
    param([string]$Msg)
    if (-not $Quiet) { Write-Host $Msg }
}

function Find-RanchSimulatorPath {
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($p in @(
        "D:\Steam\steamapps\common\Ranch Simulator",
        "C:\Program Files (x86)\Steam\steamapps\common\Ranch Simulator",
        "D:\SteamLibrary\steamapps\common\Ranch Simulator",
        "E:\SteamLibrary\steamapps\common\Ranch Simulator",
        "C:\Steam\steamapps\common\Ranch Simulator"
    )) { $candidates.Add($p) }

    # Check Steam registry and libraryfolders.vdf for universal detection on any PC
    try {
        $steamPath = (Get-ItemProperty -Path "HKCU:\Software\Valve\Steam" -Name "SteamPath" -ErrorAction SilentlyContinue).SteamPath
        if ($steamPath) {
            $steamPath = $steamPath -replace '/', '\'
            $candidates.Add((Join-Path $steamPath "steamapps\common\Ranch Simulator"))
            $vdf = Join-Path $steamPath "steamapps\libraryfolders.vdf"
            if (Test-Path $vdf) {
                $content = Get-Content -Path $vdf -Raw -ErrorAction SilentlyContinue
                foreach ($m in [regex]::Matches($content, '"path"\s+"([^"]+)"')) {
                    $lib = $m.Groups[1].Value -replace '\\\\', '\'
                    $candidates.Add((Join-Path $lib "steamapps\common\Ranch Simulator"))
                }
            }
        }
    } catch {}

    foreach ($c in ($candidates | Select-Object -Unique)) {
        if ($c -and (Test-Path (Join-Path $c "Ranch_Simulator\Binaries\Win64"))) {
            return $c
        }
    }
    return $null
}

if (-not $GamePath) {
    $GamePath = Find-RanchSimulatorPath
}
if (-not $GamePath -or -not (Test-Path $GamePath)) {
    throw "Не удалось найти Ranch Simulator автоматически. Укажи путь через -GamePath 'C:\...\Ranch Simulator'"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$modsRoot = Join-Path $repoRoot "mods"
$ue4ssMods = Join-Path $GamePath "Ranch_Simulator\Binaries\Win64\ue4ss\Mods"
$paksMods = Join-Path $GamePath "Ranch_Simulator\Content\Paks\~mods"
$modsTxt = Join-Path $ue4ssMods "mods.txt"

if (-not $ManifestPath) {
    $ManifestPath = Join-Path $repoRoot ".sync_manifest.json"
}

if (-not $BackupRoot) {
    $parentDir = Split-Path -Parent $repoRoot
    if ($parentDir -and (Test-Path $parentDir)) {
        $BackupRoot = Join-Path $parentDir "Backups"
    } else {
        $BackupRoot = Join-Path $repoRoot ".backups"
    }
}

# Load previous manifest (tracks ONLY mods managed by this GitHub repo)
$prevMods = @{}
if (Test-Path $ManifestPath) {
    try {
        $raw = Get-Content -Path $ManifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($raw -and $raw.mods) {
            foreach ($prop in $raw.mods.PSObject.Properties) {
                $prevMods[$prop.Name] = @{
                    ue4ssFiles = @($prop.Value.ue4ssFiles | Where-Object { $_ })
                    pakFiles   = @($prop.Value.pakFiles | Where-Object { $_ })
                }
            }
        }
    } catch {
        Write-Log "[WARN] Не удалось прочитать манифест синхронизации, создам заново."
    }
}

$summary = [ordered]@{
    GamePath     = $GamePath
    Added        = New-Object System.Collections.Generic.List[string]
    Updated      = New-Object System.Collections.Generic.List[string]
    Removed      = New-Object System.Collections.Generic.List[string]
    Unchanged    = New-Object System.Collections.Generic.List[string]
    Backups      = New-Object System.Collections.Generic.List[string]
    ChangedFiles = New-Object System.Collections.Generic.List[string]
}

# Runtime cache/state files that mods update dynamically in-game:
# copy only on initial install if missing, never overwrite existing live file.
$seedOnlyPatterns = @("*_cache.txt", "*.cache", "*_state.json", "*_save.json")
function Test-IsSeedOnlyFile {
    param([string]$FileName)
    foreach ($pat in $seedOnlyPatterns) {
        if ($FileName -like $pat) { return $true }
    }
    return $false
}

Write-Log "GamePath: $GamePath"

$allRepoModDirs = @()
if (Test-Path $modsRoot) {
    $allRepoModDirs = @(Get-ChildItem -Path $modsRoot -Directory)
}
$allRepoModNames = @($allRepoModDirs | ForEach-Object { $_.Name })

$isPartialSync = ($Mods.Count -gt 0)
$targetModDirs = if ($isPartialSync) {
    @($allRepoModDirs | Where-Object { $Mods -contains $_.Name })
} else {
    $allRepoModDirs
}

$newMods = @{}
if ($isPartialSync) {
    foreach ($k in $prevMods.Keys) { $newMods[$k] = $prevMods[$k] }
}

$stamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"

# 1. Install / Update mods from repo
foreach ($dir in $targetModDirs) {
    $modName = $dir.Name
    $wasManaged = $prevMods.ContainsKey($modName)
    $modChanged = $false
    $modIsNew = $false

    $currentUe4ssFiles = New-Object System.Collections.Generic.List[string]
    $currentPakFiles = New-Object System.Collections.Generic.List[string]

    # 1a. UE4SS files
    $luaSrc = Join-Path $dir.FullName "ue4ss"
    $luaDst = Join-Path $ue4ssMods $modName
    if (Test-Path $luaSrc) {
        if (-not (Test-Path $luaDst)) {
            New-Item -ItemType Directory -Force -Path $luaDst | Out-Null
            $modIsNew = $true
        }
        $srcFiles = @(Get-ChildItem -Path $luaSrc -Recurse -File)
        foreach ($f in $srcFiles) {
            $rel = $f.FullName.Substring($luaSrc.Length + 1)
            $currentUe4ssFiles.Add($rel)
            $dstFile = Join-Path $luaDst $rel
            $dstParent = Split-Path -Parent $dstFile
            if (-not (Test-Path $dstParent)) {
                New-Item -ItemType Directory -Force -Path $dstParent | Out-Null
            }
            $dstExists = Test-Path $dstFile
            $needCopy = $true
            if ($dstExists) {
                if (Test-IsSeedOnlyFile -FileName $f.Name) {
                    $needCopy = $false
                } elseif ((Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash -eq (Get-FileHash -Path $dstFile -Algorithm SHA256).Hash) {
                    $needCopy = $false
                }
            }
            if ($needCopy) {
                Copy-Item -Path $f.FullName -Destination $dstFile -Force
                $modChanged = $true
                $op = if ($dstExists) { "UPD" } else { "ADD" }
                $summary.ChangedFiles.Add("${op} ${modName}/${rel}")
            }
        }

        # Clean up stale tracked UE4SS files removed from this mod (backup first)
        if ($wasManaged) {
            $staleUe4ss = @($prevMods[$modName].ue4ssFiles | Where-Object { $currentUe4ssFiles -notcontains $_ })
            foreach ($staleRel in $staleUe4ss) {
                $stalePath = Join-Path $luaDst $staleRel
                if (Test-Path $stalePath) {
                    $bakDir = Join-Path $BackupRoot "RemovedMods\${stamp}_${modName}_stale_files\ue4ss"
                    $bakFile = Join-Path $bakDir $staleRel
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $bakFile) | Out-Null
                    Copy-Item -Path $stalePath -Destination $bakFile -Force
                    Remove-Item -Path $stalePath -Force
                    $modChanged = $true
                    $summary.ChangedFiles.Add("DEL ${modName}/${staleRel}")
                }
            }
        }

        # Ensure enabled in mods.txt
        if (Test-Path $modsTxt) {
            $lines = @(Get-Content -Path $modsTxt -Encoding UTF8)
            $pattern = "^\s*" + [regex]::Escape($modName) + "\s*:"
            if (-not ($lines | Where-Object { $_ -match $pattern })) {
                Add-Content -Path $modsTxt -Value "`r`n$modName : 1" -Encoding UTF8
                $modChanged = $true
                $summary.ChangedFiles.Add("MODSTXT ${modName}")
            }
        }
    }

    # 1b. IoStore Pak files
    $pakSrc = Join-Path $dir.FullName "paks"
    if (Test-Path $pakSrc) {
        New-Item -ItemType Directory -Force -Path $paksMods | Out-Null
        $pakFiles = @(Get-ChildItem -Path $pakSrc -File | Where-Object { $_.Extension -in @(".pak", ".ucas", ".utoc") })
        foreach ($f in $pakFiles) {
            $currentPakFiles.Add($f.Name)
            $dstPak = Join-Path $paksMods $f.Name
            $pakExists = Test-Path $dstPak
            $needCopy = $true
            if ($pakExists) {
                if ((Get-FileHash -Path $f.FullName -Algorithm SHA256).Hash -eq (Get-FileHash -Path $dstPak -Algorithm SHA256).Hash) {
                    $needCopy = $false
                }
            } else {
                if (-not $wasManaged) { $modIsNew = $true }
            }
            if ($needCopy) {
                Copy-Item -Path $f.FullName -Destination $dstPak -Force
                $modChanged = $true
                $op = if ($pakExists) { "UPD" } else { "ADD" }
                $summary.ChangedFiles.Add("${op} ${modName}/paks/$($f.Name)")
            }
        }
    }

    # Clean up stale tracked pak files removed from this mod (backup first)
    if ($wasManaged) {
        $stalePaks = @($prevMods[$modName].pakFiles | Where-Object { $currentPakFiles -notcontains $_ })
        foreach ($stalePak in $stalePaks) {
            $stalePakPath = Join-Path $paksMods $stalePak
            if (Test-Path $stalePakPath) {
                $bakDir = Join-Path $BackupRoot "RemovedMods\${stamp}_${modName}_stale_files\paks"
                New-Item -ItemType Directory -Force -Path $bakDir | Out-Null
                Copy-Item -Path $stalePakPath -Destination (Join-Path $bakDir $stalePak) -Force
                Remove-Item -Path $stalePakPath -Force
                $modChanged = $true
                $summary.ChangedFiles.Add("DEL ${modName}/paks/${stalePak}")
            }
        }
    }

    $newMods[$modName] = @{
        ue4ssFiles = @($currentUe4ssFiles)
        pakFiles   = @($currentPakFiles)
    }

    if ($modIsNew) {
        $summary.Added.Add($modName)
        Write-Log "[ADDED] $modName"
    } elseif ($modChanged) {
        $summary.Updated.Add($modName)
        Write-Log "[UPDATED] $modName"
    } else {
        $summary.Unchanged.Add($modName)
        Write-Log "[OK] $modName"
    }
}

# 2. Remove mods deleted from GitHub (full sync only) — ALWAYS BACKUP FIRST!
if (-not $isPartialSync) {
    $removedNames = @($prevMods.Keys | Where-Object { $allRepoModNames -notcontains $_ })
    foreach ($remName in $removedNames) {
        $bakDir = Join-Path $BackupRoot "RemovedMods\${stamp}_${remName}"
        $backedUpAnything = $false

        $remUe4ssDir = Join-Path $ue4ssMods $remName
        if (Test-Path $remUe4ssDir) {
            $bakUe4ss = Join-Path $bakDir "ue4ss"
            New-Item -ItemType Directory -Force -Path $bakUe4ss | Out-Null
            Copy-Item -Path "$remUe4ssDir\*" -Destination $bakUe4ss -Recurse -Force
            $backedUpAnything = $true
            Remove-Item -Path $remUe4ssDir -Recurse -Force
        }

        foreach ($pakName in $prevMods[$remName].pakFiles) {
            $remPakPath = Join-Path $paksMods $pakName
            if (Test-Path $remPakPath) {
                $bakPaks = Join-Path $bakDir "paks"
                New-Item -ItemType Directory -Force -Path $bakPaks | Out-Null
                Copy-Item -Path $remPakPath -Destination (Join-Path $bakPaks $pakName) -Force
                $backedUpAnything = $true
                Remove-Item -Path $remPakPath -Force
            }
        }

        if (Test-Path $modsTxt) {
            $lines = @(Get-Content -Path $modsTxt -Encoding UTF8)
            $pattern = "^\s*" + [regex]::Escape($remName) + "\s*:"
            if ($lines | Where-Object { $_ -match $pattern }) {
                New-Item -ItemType Directory -Force -Path $bakDir | Out-Null
                Copy-Item -Path $modsTxt -Destination (Join-Path $bakDir "mods.txt.bak") -Force
                $backedUpAnything = $true
                $filtered = @($lines | Where-Object { $_ -notmatch $pattern })
                Set-Content -Path $modsTxt -Value $filtered -Encoding UTF8
            }
        }

        $summary.Removed.Add($remName)
        if ($backedUpAnything) {
            $summary.Backups.Add($bakDir)
            Write-Log "[REMOVED] $remName (бэкап сохранён: $bakDir)"
        } else {
            Write-Log "[REMOVED] $remName (файлы уже отсутствовали)"
        }
    }
}

# 3. Write updated manifest
$manifestParent = Split-Path -Parent $ManifestPath
if ($manifestParent -and -not (Test-Path $manifestParent)) {
    New-Item -ItemType Directory -Force -Path $manifestParent | Out-Null
}
$manifestObj = [ordered]@{
    version  = 1
    lastSync = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ss")
    mods     = $newMods
}
$manifestObj | ConvertTo-Json -Depth 6 | Set-Content -Path $ManifestPath -Encoding UTF8

Write-Log "Синхронизация завершена: +$($summary.Added.Count) добавлено, ~$($summary.Updated.Count) обновлено, -$($summary.Removed.Count) удалено, =$($summary.Unchanged.Count) актуально."

if ($Quiet) {
    return $summary
}
