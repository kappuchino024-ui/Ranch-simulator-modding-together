param(
    [string]$Label = "manual",
    [string]$BackupRoot = ""
)
$ErrorActionPreference = "Stop"
$src = Join-Path $env:LOCALAPPDATA "Ranch_Simulator\Saved\SaveGames"
if (-not (Test-Path $src)) {
    throw "Папка сохранений не найдена: $src"
}
if (-not $BackupRoot) {
    $BackupRoot = Join-Path (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)) "Backups"
}
$stamp = Get-Date -Format "yyyy-MM-dd_HH-mm-ss"
$dst = Join-Path $BackupRoot "SaveGames_${stamp}_${Label}"
New-Item -ItemType Directory -Force -Path $dst | Out-Null
Copy-Item -Path "$src\*" -Destination $dst -Recurse -Force
Write-Host "Бэкап сохранений создан -> $dst"
