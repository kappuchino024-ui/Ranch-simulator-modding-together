param(
    [string[]]$Mods = @(),
    [string]$GamePath = ""
)
$ErrorActionPreference = "Stop"

# Автопоиск папки Ranch Simulator (подходит для любого ПК)
if (-not $GamePath) {
    $candidates = @(
        "D:\Steam\steamapps\common\Ranch Simulator",
        "C:\Program Files (x86)\Steam\steamapps\common\Ranch Simulator",
        "D:\SteamLibrary\steamapps\common\Ranch Simulator",
        "E:\SteamLibrary\steamapps\common\Ranch Simulator",
        "C:\Steam\steamapps\common\Ranch Simulator"
    )
    foreach ($c in $candidates) {
        if (Test-Path (Join-Path $c "Ranch_Simulator\Binaries\Win64")) {
            $GamePath = $c
            break
        }
    }
}
if (-not $GamePath -or -not (Test-Path $GamePath)) {
    throw "Не удалось найти Ranch Simulator автоматически. Укажи путь через -GamePath 'C:\...\Ranch Simulator'"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$modsRoot = Join-Path $repoRoot "mods"
$ue4ssMods = Join-Path $GamePath "Ranch_Simulator\Binaries\Win64\ue4ss\Mods"
$paksMods = Join-Path $GamePath "Ranch_Simulator\Content\Paks\~mods"

Write-Host "GamePath: $GamePath"

if (-not (Test-Path $modsRoot)) {
    Write-Host "Папка mods/ пуста."
    exit 0
}

$modDirs = Get-ChildItem -Path $modsRoot -Directory
if ($Mods.Count -gt 0) {
    $modDirs = $modDirs | Where-Object { $Mods -contains $_.Name }
}

if ($modDirs.Count -eq 0) {
    Write-Host "Нет модов для установки."
    exit 0
}

$modsTxt = Join-Path $ue4ssMods "mods.txt"

foreach ($dir in $modDirs) {
    $modName = $dir.Name
    Write-Host "=== Установка мода: $modName ==="

    # 1. UE4SS Lua/C++
    $luaSrc = Join-Path $dir.FullName "ue4ss"
    if (Test-Path $luaSrc) {
        $luaDst = Join-Path $ue4ssMods $modName
        New-Item -ItemType Directory -Force -Path $luaDst | Out-Null
        Copy-Item -Path "$luaSrc\*" -Destination $luaDst -Recurse -Force
        Write-Host "  [UE4SS] -> $luaDst"

        if (Test-Path $modsTxt) {
            $lines = Get-Content $modsTxt
            $pattern = "^\s*" + [regex]::Escape($modName) + "\s*:"
            if (-not ($lines | Where-Object { $_ -match $pattern })) {
                Add-Content -Path $modsTxt -Value "`r`n$modName : 1"
                Write-Host "  [mods.txt] Добавлен: $modName : 1"
            }
        }
    }

    # 2. IoStore Paks
    $pakSrc = Join-Path $dir.FullName "paks"
    if (Test-Path $pakSrc) {
        New-Item -ItemType Directory -Force -Path $paksMods | Out-Null
        $pakFiles = Get-ChildItem -Path $pakSrc -File | Where-Object { $_.Extension -in @(".pak", ".ucas", ".utoc") }
        foreach ($f in $pakFiles) {
            Copy-Item -Path $f.FullName -Destination (Join-Path $paksMods $f.Name) -Force
            Write-Host "  [PAK] -> $paksMods\$($f.Name)"
        }
    }
}

Write-Host "Готово!"
