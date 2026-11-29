$ErrorActionPreference = "Stop"

# Parse raw $args (avoids PowerShell param() choking on "--" passed before %command% by Steam)
$DryRun = $false
$gameCmd = @()
for ($i = 0; $i -lt $args.Count; $i++) {
    $a = [string]$args[$i]
    if ($a -eq "-DryRun" -or $a -eq "--dry-run") {
        $DryRun = $true
    } elseif ($a -eq "--") {
        if ($i + 1 -lt $args.Count) {
            $gameCmd = @($args[($i + 1)..($args.Count - 1)])
        }
        break
    } else {
        $gameCmd = @($args[$i..($args.Count - 1)])
        break
    }
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$syncScript = Join-Path $PSScriptRoot "sync_mods.ps1"
$logFile = Join-Path $repoRoot ".launcher.log"

function Write-LauncherLog {
    param([string]$Text)
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Add-Content -Path $logFile -Value "[$ts] $Text" -Encoding UTF8 -ErrorAction SilentlyContinue
}

if ((Test-Path $logFile) -and ((Get-Item $logFile).Length -gt 262144)) {
    Remove-Item $logFile -Force -ErrorAction SilentlyContinue
}
Write-LauncherLog "=== Launcher started (DryRun=$DryRun, GameCmd=$($gameCmd -join ' ')) ==="

# Fallback console hide if launched directly via conhost instead of steam_launcher.vbs
try {
    Add-Type -Name "Win32Con" -Namespace "LauncherNative" -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@ -ErrorAction SilentlyContinue
    $conHwnd = [LauncherNative.Win32Con]::GetConsoleWindow()
    if ($conHwnd -ne [IntPtr]::Zero) { [void][LauncherNative.Win32Con]::ShowWindow($conHwnd, 0) }
} catch {}

$agentFlagPath = Join-Path $repoRoot ".agent_test_launch.flag"
$agentMode = $false
$shouldLaunchGame = $true
if (Test-Path $agentFlagPath) {
    $agentMode = $true
    $flagContent = ""
    try { $flagContent = (Get-Content $agentFlagPath -Raw -ErrorAction SilentlyContinue) } catch {}
    Remove-Item $agentFlagPath -Force -ErrorAction SilentlyContinue
    Write-LauncherLog "Agent one-shot test launch detected (flag cleared); syncing locally without GUI or git push."
    try {
        & $syncScript -Quiet | Out-Null
    } catch {
        Write-LauncherLog "Agent sync error: $($_.Exception.Message)"
    }
    if ($gameCmd.Count -gt 0) {
        $joined = ($gameCmd -join " ")
        if ($joined -notmatch "-nosound") { $gameCmd += "-nosound" }
        if ($joined -notmatch "-NoSplash") { $gameCmd += "-NoSplash" }
        if ($flagContent -match "windowed=1") {
            if ($joined -notmatch "-windowed") { $gameCmd += "-windowed" }
            if ($joined -notmatch "-ResX=") { $gameCmd += "-ResX=1280" }
            if ($joined -notmatch "-ResY=") { $gameCmd += "-ResY=720" }
        }
    }
}

if (-not $agentMode) {
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

function Pump-UI {
    $frame = New-Object System.Windows.Threading.DispatcherFrame
    [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke(
        [System.Windows.Threading.DispatcherPriority]::Background,
        [System.Windows.Threading.DispatcherOperationCallback]{ param($f) $f.Continue = $false; return $null },
        $frame
    ) | Out-Null
    [System.Windows.Threading.Dispatcher]::PushFrame($frame)
}

function Sleep-UI {
    param([int]$Milliseconds)
    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    while ($sw.ElapsedMilliseconds -lt $Milliseconds) {
        Pump-UI
        Start-Sleep -Milliseconds 30
    }
}

function Invoke-Git {
    param(
        [string[]]$Arguments,
        [int]$TimeoutMs = 15000
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "git"
    $psi.WorkingDirectory = $repoRoot
    $escaped = $Arguments | ForEach-Object {
        if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
    }
    $psi.Arguments = $escaped -join ' '
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $psi.EnvironmentVariables["GIT_TERMINAL_PROMPT"] = "0"

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi

    $proc.Start() | Out-Null
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $timedOut = $false
    while (-not $proc.HasExited) {
        if ($sw.ElapsedMilliseconds -ge $TimeoutMs) {
            $timedOut = $true
            try { $proc.Kill() } catch {}
            break
        }
        Pump-UI
        Start-Sleep -Milliseconds 40
    }

    if (-not $timedOut) {
        $proc.WaitForExit()
        $stdout = $outTask.GetAwaiter().GetResult()
        $stderr = $errTask.GetAwaiter().GetResult()
        return @{ ExitCode = $proc.ExitCode; StdOut = $stdout; StdErr = $stderr; TimedOut = $false }
    }
    return @{ ExitCode = -1; StdOut = ""; StdErr = "Timeout after ${TimeoutMs}ms"; TimedOut = $true }
}

function Get-ChangedModNames {
    param([string[]]$Paths)
    $names = New-Object System.Collections.Generic.HashSet[string]
    foreach ($p in $Paths) {
        $clean = ($p -replace '^"+|"+$', '').Trim()
        if ($clean -match '^mods/([^/]+)/') {
            [void]$names.Add($Matches[1])
        } elseif ($clean -match '^shared/') {
            [void]$names.Add("shared")
        } elseif ($clean -match '^scripts/') {
            [void]$names.Add("scripts")
        } elseif ($clean -eq "REGISTRY.md") {
            [void]$names.Add("REGISTRY.md")
        } elseif ($clean) {
            [void]$names.Add($clean)
        }
    }
    return @($names | Sort-Object)
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Ranch Simulator — Mod Sync"
        Width="520" SizeToContent="Height"
        WindowStartupLocation="CenterScreen"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ResizeMode="NoResize">
    <Border Background="#1B1D24" BorderBrush="#3A3F52" BorderThickness="1.5" CornerRadius="10" Padding="20">
        <Border.Effect>
            <DropShadowEffect BlurRadius="18" ShadowDepth="4" Opacity="0.45" Color="Black"/>
        </Border.Effect>
        <StackPanel>
            <Grid Margin="0,0,0,10">
                <TextBlock Text="Ranch Simulator — Синхронизация модов"
                           Foreground="#E8ECF4" FontFamily="Segoe UI" FontSize="15" FontWeight="SemiBold"/>
                <TextBlock x:Name="TxtVersion" Text="GitHub Sync" HorizontalAlignment="Right"
                           Foreground="#7A839E" FontFamily="Segoe UI" FontSize="11" VerticalAlignment="Center"/>
            </Grid>

            <TextBlock x:Name="TxtStatus" Text="Проверка обновлений на GitHub..."
                       Foreground="#B6C0D9" FontFamily="Segoe UI" FontSize="13" TextWrapping="Wrap" Margin="0,0,0,10"/>

            <ProgressBar x:Name="ProgBar" Height="4" IsIndeterminate="True"
                         Background="#2A2E3B" Foreground="#4E9AF1" BorderThickness="0" Margin="0,0,0,12"/>

            <Border x:Name="DetailsBox" Background="#13151B" BorderBrush="#2A2E3B" BorderThickness="1"
                    CornerRadius="6" Padding="10" Margin="0,0,0,14" Visibility="Collapsed">
                <ScrollViewer MaxHeight="160" VerticalScrollBarVisibility="Auto">
                    <TextBlock x:Name="TxtDetails" Foreground="#D0D7E8" FontFamily="Consolas" FontSize="11.5" TextWrapping="Wrap"/>
                </ScrollViewer>
            </Border>

            <StackPanel x:Name="ButtonsPanel" Orientation="Horizontal" HorizontalAlignment="Right" Visibility="Collapsed">
                <Button x:Name="BtnCancel" Content="Отмена" Padding="12,7" Margin="0,0,8,0"
                        Background="#2A2E3B" Foreground="#C5CCE0" BorderThickness="0"
                        FontFamily="Segoe UI" FontSize="12.5" Cursor="Hand"/>
                <Button x:Name="BtnTestOnly" Content="Только тест (не выгружать)" Padding="14,7" Margin="0,0,8,0"
                        Background="#365A99" Foreground="White" BorderThickness="0"
                        FontFamily="Segoe UI" FontSize="12.5" FontWeight="SemiBold" Cursor="Hand" IsDefault="True"/>
                <Button x:Name="BtnPushAndPlay" Content="Выгрузить на GitHub и играть" Padding="14,7"
                        Background="#2D7D46" Foreground="White" BorderThickness="0"
                        FontFamily="Segoe UI" FontSize="12.5" FontWeight="SemiBold" Cursor="Hand"/>
            </StackPanel>
        </StackPanel>
    </Border>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$window = [Windows.Markup.XamlReader]::Load($reader)
$txtStatus = $window.FindName("TxtStatus")
$progBar = $window.FindName("ProgBar")
$detailsBox = $window.FindName("DetailsBox")
$txtDetails = $window.FindName("TxtDetails")
$buttonsPanel = $window.FindName("ButtonsPanel")
$btnCancel = $window.FindName("BtnCancel")
$btnTestOnly = $window.FindName("BtnTestOnly")
$btnPushAndPlay = $window.FindName("BtnPushAndPlay")

$script:userChoice = $null
$btnCancel.Add_Click({ $script:userChoice = "cancel" })
$btnTestOnly.Add_Click({ $script:userChoice = "test" })
$btnPushAndPlay.Add_Click({ $script:userChoice = "push" })

function Set-UI {
    param(
        [string]$Status,
        [string]$Details = $null,
        [bool]$Busy = $true,
        [bool]$ShowButtons = $false
    )
    $txtStatus.Text = $Status
    if ($null -ne $Details -and $Details.Length -gt 0) {
        $txtDetails.Text = $Details
        $detailsBox.Visibility = "Visible"
    }
    $progBar.Visibility = if ($Busy) { "Visible" } else { "Collapsed" }
    $buttonsPanel.Visibility = if ($ShowButtons) { "Visible" } else { "Collapsed" }
    Pump-UI
}

$window.Show()
Pump-UI

$shouldLaunchGame = $true

try {
    # 1. Fetch from GitHub (10s timeout -> offline fallback)
    Set-UI -Status "Проверка обновлений на GitHub..." -Busy $true
    $fetchRes = Invoke-Git -Arguments @("fetch", "origin", "main") -TimeoutMs 10000
    $isOnline = ($fetchRes.ExitCode -eq 0)
    if (-not $isOnline) {
        Write-LauncherLog "Git fetch failed/offline: $($fetchRes.StdErr)"
    }

    # 2. Detect local uncommitted changes + unpushed commits + incoming remote commits
    $statusRes = Invoke-Git -Arguments @("status", "--porcelain") -TimeoutMs 5000
    $uncommittedLines = @($statusRes.StdOut -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })
    $uncommittedPaths = @($uncommittedLines | ForEach-Object { $_.Substring(3).Trim() })

    $unpushedCount = 0
    $incomingCount = 0
    $unpushedPaths = @()
    if ($isOnline) {
        $aheadRes = Invoke-Git -Arguments @("rev-list", "--count", "origin/main..HEAD") -TimeoutMs 5000
        if ($aheadRes.ExitCode -eq 0) { [int]::TryParse($aheadRes.StdOut.Trim(), [ref]$unpushedCount) | Out-Null }

        $behindRes = Invoke-Git -Arguments @("rev-list", "--count", "HEAD..origin/main") -TimeoutMs 5000
        if ($behindRes.ExitCode -eq 0) { [int]::TryParse($behindRes.StdOut.Trim(), [ref]$incomingCount) | Out-Null }

        if ($unpushedCount -gt 0) {
            $diffRes = Invoke-Git -Arguments @("diff", "--name-only", "origin/main..HEAD") -TimeoutMs 5000
            $unpushedPaths = @($diffRes.StdOut -split "`r?`n" | Where-Object { $_.Trim().Length -gt 0 })
        }
    }

    $hasLocalChanges = ($uncommittedLines.Count -gt 0) -or ($unpushedCount -gt 0)
    $changedModNames = Get-ChangedModNames -Paths ($uncommittedPaths + $unpushedPaths)
    Write-LauncherLog "Online=$isOnline, Uncommitted=$($uncommittedLines.Count), Unpushed=$unpushedCount, Incoming=$incomingCount, Mods=$($changedModNames -join ', ')"

    if (-not $isOnline) {
        Set-UI -Status "Нет связи с GitHub (оффлайн-режим). Синхронизирую локальные моды..." -Details "Интернет недоступен или таймаут GitHub. Игра запустится с текущими модами." -Busy $true
        $syncRes = & $syncScript -Quiet
        if ($syncRes -and $syncRes.ChangedFiles.Count -gt 0) {
            Write-LauncherLog "Synced files: $($syncRes.ChangedFiles -join ', ')"
        }
        Sleep-UI 1500
    }
    elseif (-not $hasLocalChanges) {
        if ($incomingCount -gt 0) {
            Set-UI -Status "Скачивание обновлений от друга ($incomingCount коммит(ов))..." -Busy $true
            $pullRes = Invoke-Git -Arguments @("pull", "--ff-only", "origin", "main") -TimeoutMs 60000
            if ($pullRes.ExitCode -ne 0) {
                Write-LauncherLog "git pull failed: $($pullRes.StdErr)"
                Set-UI -Status "Ошибка git pull — запуск с текущими модами" -Details $pullRes.StdErr -Busy $false
                Sleep-UI 2500
            } else {
                Invoke-Git -Arguments @("lfs", "pull") -TimeoutMs 120000 | Out-Null
            }
        }

        Set-UI -Status "Проверка файлов в папке игры..." -Busy $true
        $syncRes = & $syncScript -Quiet

        $lines = New-Object System.Collections.Generic.List[string]
        foreach ($m in $syncRes.Added)   { $lines.Add("+ Добавлен: $m") }
        foreach ($m in $syncRes.Updated) { $lines.Add("~ Обновлён: $m") }
        foreach ($m in $syncRes.Removed) { $lines.Add("- Удалён (бэкап сохранён): $m") }

        if ($syncRes.ChangedFiles.Count -gt 0) {
            Write-LauncherLog "Synced files: $($syncRes.ChangedFiles -join ', ')"
        }

        if ($lines.Count -gt 0) {
            Set-UI -Status "Моды обновлены! Запуск Ranch Simulator..." -Details ($lines -join "`r`n") -Busy $false
            Write-LauncherLog "Synced changes: $($lines -join '; ')"
            Sleep-UI 2000
        } else {
            Set-UI -Status "Все моды актуальны. Запуск Ranch Simulator..." -Busy $false
            Sleep-UI 600
        }
    }
    else {
        $detailLines = New-Object System.Collections.Generic.List[string]
        $detailLines.Add("Локально изменены / добавлены:")
        foreach ($n in $changedModNames) { $detailLines.Add("  • $n") }
        if ($uncommittedLines.Count -gt 0) {
            $detailLines.Add("  (незакоммиченных файлов: $($uncommittedLines.Count))")
        }
        if ($unpushedCount -gt 0) {
            $detailLines.Add("  (незапушенных коммитов: $unpushedCount)")
        }
        if ($incomingCount -gt 0) {
            $detailLines.Add("")
            $detailLines.Add("Также есть обновления от друга на GitHub ($incomingCount коммит(ов)).")
        }

        Set-UI -Status "Обнаружены твои локальные изменения. Что сделать перед запуском?" -Details ($detailLines -join "`r`n") -Busy $false -ShowButtons $true

        while ($null -eq $script:userChoice -and $window.IsVisible) {
            Pump-UI
            Start-Sleep -Milliseconds 30
        }

        Write-LauncherLog "User selected: $($script:userChoice)"

        if ($script:userChoice -eq "cancel" -or $null -eq $script:userChoice) {
            $shouldLaunchGame = $false
        }
        elseif ($script:userChoice -eq "test") {
            if ($incomingCount -gt 0) {
                Set-UI -Status "Подтягиваю обновления друга (твои правки останутся локально)..." -Busy $true -ShowButtons $false
                $didStash = $false
                if ($uncommittedLines.Count -gt 0) {
                    $stRes = Invoke-Git -Arguments @("stash", "push", "-u", "-m", "launcher-auto-stash") -TimeoutMs 20000
                    $didStash = ($stRes.ExitCode -eq 0)
                }
                $rbRes = Invoke-Git -Arguments @("pull", "--rebase", "origin", "main") -TimeoutMs 60000
                if ($rbRes.ExitCode -ne 0) {
                    Invoke-Git -Arguments @("rebase", "--abort") -TimeoutMs 10000 | Out-Null
                    Write-LauncherLog "Rebase conflict during test-only pull: $($rbRes.StdErr)"
                    Set-UI -Status "Конфликт с правками друга — оставляю твою локальную версию" -Details "Попроси Antigravity объединить изменения. Игра сейчас запустится." -Busy $false
                    Sleep-UI 2200
                } else {
                    Invoke-Git -Arguments @("lfs", "pull") -TimeoutMs 120000 | Out-Null
                }
                if ($didStash) {
                    $popRes = Invoke-Git -Arguments @("stash", "pop") -TimeoutMs 20000
                    if ($popRes.ExitCode -ne 0) {
                        Write-LauncherLog "Stash pop warning: $($popRes.StdErr)"
                    }
                }
            }

            Set-UI -Status "Установка модов для теста..." -Busy $true -ShowButtons $false
            $syncRes = & $syncScript -Quiet
            if ($syncRes -and $syncRes.ChangedFiles.Count -gt 0) {
                Write-LauncherLog "Synced files (test): $($syncRes.ChangedFiles -join ', ')"
            }
            Set-UI -Status "Готово (локальный тест). Запуск Ranch Simulator..." -Busy $false
            Sleep-UI 700
        }
        elseif ($script:userChoice -eq "push") {
            Set-UI -Status "Выгрузка твоих модов на GitHub..." -Busy $true -ShowButtons $false

            if ($uncommittedLines.Count -gt 0) {
                Invoke-Git -Arguments @("add", "-A") -TimeoutMs 30000 | Out-Null
                $msgMods = if ($changedModNames.Count -gt 0) { ($changedModNames -join ", ") } else { "mods" }
                $cRes = Invoke-Git -Arguments @("commit", "-m", "Sync: $msgMods") -TimeoutMs 30000
                Write-LauncherLog "Auto-commit exit=$($cRes.ExitCode): $($cRes.StdOut)"
            }

            $canPush = $true
            if ($incomingCount -gt 0) {
                Set-UI -Status "Объединение с обновлениями друга (pull --rebase)..." -Busy $true
                $rbRes = Invoke-Git -Arguments @("pull", "--rebase", "origin", "main") -TimeoutMs 60000
                if ($rbRes.ExitCode -ne 0) {
                    Invoke-Git -Arguments @("rebase", "--abort") -TimeoutMs 10000 | Out-Null
                    Write-LauncherLog "Rebase conflict on push: $($rbRes.StdErr)"
                    Set-UI -Status "Конфликт с правками друга! Выгрузка отменена." -Details "Попроси Antigravity решить конфликт. Игра запустится локально." -Busy $false
                    Sleep-UI 3000
                    $canPush = $false
                } else {
                    Invoke-Git -Arguments @("lfs", "pull") -TimeoutMs 120000 | Out-Null
                }
            }

            if ($canPush) {
                Set-UI -Status "Отправка на GitHub (git push)..." -Busy $true
                $pRes = Invoke-Git -Arguments @("push", "origin", "main") -TimeoutMs 120000
                if ($pRes.ExitCode -ne 0) {
                    Write-LauncherLog "git push failed: $($pRes.StdErr)"
                    Set-UI -Status "Ошибка git push — запуск игры локально" -Details $pRes.StdErr -Busy $false
                    Sleep-UI 2800
                }
            }

            Set-UI -Status "Синхронизация папки игры..." -Busy $true
            $syncRes = & $syncScript -Quiet
            if ($syncRes -and $syncRes.ChangedFiles.Count -gt 0) {
                Write-LauncherLog "Synced files (push): $($syncRes.ChangedFiles -join ', ')"
            }
            Set-UI -Status "Выгружено на GitHub! Запуск Ranch Simulator..." -Busy $false
            Sleep-UI 1000
        }
    }
}
catch {
    Write-LauncherLog "ERROR: $($_.Exception.Message)"
    Set-UI -Status "Ошибка синхронизации — запускаю игру как есть" -Details $_.Exception.Message -Busy $false
    Sleep-UI 2500
}
finally {
    $window.Close()
}
} # end if (-not $agentMode)

if (-not $shouldLaunchGame) {
    Write-LauncherLog "Launch cancelled by user."
    exit 0
}

if ($DryRun) {
    Write-LauncherLog "DryRun complete — skipping game launch."
    exit 0
}

# Launch the actual game passed by Steam (%command%) and wait so Steam tracks playtime / overlay / Cloud!
if ($gameCmd.Count -gt 0) {
    $exe = $gameCmd[0]
    $exeArgs = @()
    if ($gameCmd.Count -gt 1) {
        $exeArgs = @($gameCmd[1..($gameCmd.Count - 1)])
    }
    Write-LauncherLog "Launching game via Steam command: $exe $($exeArgs -join ' ')"
    $launchTime = Get-Date
    if ($exeArgs.Count -gt 0) {
        $p = Start-Process -FilePath $exe -ArgumentList $exeArgs -PassThru
    } else {
        $p = Start-Process -FilePath $exe -PassThru
    }
    if ($p) {
        $gameDir = Split-Path -Parent $exe
        $ue4ssLogPath = Join-Path $gameDir "Ranch_Simulator\Binaries\Win64\ue4ss\UE4SS.log"
        $saveDir = Join-Path $env:LOCALAPPDATA "Ranch_Simulator\Saved\SaveGames"
        $seenShipping = $false
        $windowSeen = $false
        $windowGoneSince = $null
        $cpuSampleAt = $null
        $cpuLast = 0.0
        $stoppedZombie = $false

        # Watch bootstrapper + Win64-Shipping simultaneously (do NOT call $p.WaitForExit() first!)
        while ($true) {
            $procs = @(Get-Process -Name "Ranch_Simulator-Win64-Shipping" -ErrorAction SilentlyContinue)
            if ($procs.Count -gt 0) {
                $seenShipping = $true
            }
            $now = Get-Date
            $elapsedLaunch = ($now - $launchTime).TotalSeconds
            if ($p.HasExited -and $procs.Count -eq 0) {
                if ($seenShipping -or $elapsedLaunch -ge 3.0) {
                    break
                }
            }

            if ($procs.Count -gt 0) {
                $hasWindow = $false
                $cpuNow = 0.0
                foreach ($proc in $procs) {
                    try {
                        if ($proc.MainWindowHandle -ne [IntPtr]::Zero) { $hasWindow = $true }
                        if ($null -ne $proc.CPU) { $cpuNow += [double]$proc.CPU }
                    } catch {}
                }

                if ($hasWindow) {
                    $windowSeen = $true
                    $windowGoneSince = $null
                    $cpuSampleAt = $null
                } elseif ($windowSeen) {
                    if ($null -eq $windowGoneSince) {
                        $windowGoneSince = $now
                        $cpuSampleAt = $now
                        $cpuLast = $cpuNow
                        Write-LauncherLog "Game window closed; monitoring Shipping shutdown..."
                    }

                    $goneSec = ($now - $windowGoneSince).TotalSeconds
                    if ($goneSec -ge 2.5) {
                        $recentSave = $false
                        if (Test-Path $saveDir) {
                            $cutoff = $now.AddSeconds(-2.5)
                            $recentFiles = @(Get-ChildItem -Path $saveDir -Filter "*.sav" -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $cutoff })
                            if ($recentFiles.Count -gt 0) { $recentSave = $true }
                        }

                        $ue4ssEnded = $false
                        if (-not $recentSave -and (Test-Path $ue4ssLogPath)) {
                            try {
                                $logItem = Get-Item $ue4ssLogPath -ErrorAction SilentlyContinue
                                if ($logItem -and $logItem.LastWriteTime -ge $launchTime) {
                                    $tailText = (Get-Content $ue4ssLogPath -Tail 5 -ErrorAction SilentlyContinue) -join "`n"
                                    if ($tailText -match 'Event loop end') {
                                        $ue4ssEnded = $true
                                    }
                                }
                            } catch {}
                        }

                        if ($ue4ssEnded) {
                            Write-LauncherLog ("Detected zombie EOS shutdown hang (UE4SS Event loop end, window gone {0:N1}s, no recent .sav writes); stopping process(es)." -f $goneSec)
                            foreach ($proc in $procs) {
                                Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
                            }
                            $stoppedZombie = $true
                            break
                        }

                        if ($goneSec -ge 3.5) {
                            if ($null -eq $cpuSampleAt) {
                                $cpuSampleAt = $now
                                $cpuLast = $cpuNow
                            } else {
                                $cpuElapsed = ($now - $cpuSampleAt).TotalSeconds
                                if ($cpuElapsed -ge 1.5) {
                                    $cpuDelta = [Math]::Abs($cpuNow - $cpuLast)
                                    if (-not $recentSave -and $cpuDelta -lt 0.15) {
                                        Write-LauncherLog ("Detected zombie EOS shutdown hang (window gone {0:N1}s, CPU delta {1:N3}s over {2:N1}s, no recent .sav writes); stopping process(es)." -f $goneSec, $cpuDelta, $cpuElapsed)
                                        foreach ($proc in $procs) {
                                            Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
                                        }
                                        $stoppedZombie = $true
                                        break
                                    }
                                    $cpuSampleAt = $now
                                    $cpuLast = $cpuNow
                                }
                            }
                        }
                    }
                }
            }
            Start-Sleep -Milliseconds 400
        }

        if ($stoppedZombie) {
            $waitStop = [System.Diagnostics.Stopwatch]::StartNew()
            while (-not $p.HasExited -and $waitStop.Elapsed.TotalSeconds -lt 3.0) {
                Start-Sleep -Milliseconds 150
            }
        }
    }
} else {
    Write-LauncherLog "No Steam command passed; launching via steam://rungameid/1119730"
    Start-Process "steam://rungameid/1119730"
}
Write-LauncherLog "=== Launcher finished ==="
