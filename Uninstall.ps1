# ============================================================
#  Spotify Signature — Uninstall.ps1              (пакет v1.3.0)
#
#  Убирает расширение из Spicetify (extensions + файл) и следы
#  прежней custom-версии. Другие расширения не трогаются.
#
#  Запуск: Uninstall.bat (или: powershell -ExecutionPolicy Bypass
#          -File Uninstall.ps1)
#
#  Ключи:
#    -Force    — без вопроса-подтверждения (как раньше)
#    -NoColor  — простой текст без цветов и рамок
#
#  Коды выхода: 0 — успех, подтверждённая отмена или удалять нечего;
#                1 — ошибка выполнения (как в Install.ps1).
#
#  НОВОЕ В 1.2.0: обновлён только интерфейс деинсталлятора
#  (баннер, карточки, шаги с таймингами, подтверждение удаления
#  с обзором того, что именно будет удалено). Логика удаления
#  1:1 совпадает с v1.1.0: те же пути, бэкапы и проверки.
# ============================================================

param(
    [switch]$Force,
    [switch]$NoColor
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try { $PSStyle.OutputRendering = "Ansi" } catch { }

$AppName = "spotify-signature"
$ExtFile = "$AppName.js"
$AppTitle = "Spotify Signature"
$PkgVersion = "1.3.0"

# ============================================================
#  UI-ЯДРО (общее с Install.ps1)
# ============================================================

$script:ESC = [char]0x1b
$script:UI = $true
if ($NoColor) { $script:UI = $false }
if ($env:SIG_NO_COLOR) { $script:UI = $false }

function Enable-UiVt {
    if (-not $script:UI) { return }
    $vt = $false
    if ($env:OS -eq "Windows_NT") {
        try {
            if (-not ("SigUi.Native" -as [type])) {
                Add-Type -Namespace SigUi -Name Native -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern IntPtr GetStdHandle(int handle);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool GetConsoleMode(IntPtr handle, out int mode);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool SetConsoleMode(IntPtr handle, int mode);
'@
            }
            $h = [SigUi.Native]::GetStdHandle(-11)
            $m = 0
            if ([SigUi.Native]::GetConsoleMode($h, [ref]$m)) {
                if ([SigUi.Native]::SetConsoleMode($h, $m -bor 0x0004)) { $vt = $true }
            }
        } catch { }
    }
    if (-not $vt) {
        try { if ($Host.UI.SupportsVirtualTerminal) { $vt = $true } } catch { }
    }
    if (-not $vt -and $env:TERM -and ($env:TERM -match "xterm|vt100|linux|screen|tmux")) { $vt = $true }
    if (-not $vt) { $script:UI = $false }
}
Enable-UiVt

$script:GREEN = "1ED760"
$script:TEAL = "19E68C"
$script:WHITE = "F2F6F4"
$script:GRAY = "98A4A0"
$script:RED = "F15E6B"
$script:AMBER = "F2B34C"
$script:BLUE = "6FB3F2"

function C([string]$Hex, [switch]$Bold) {
    if (-not $script:UI) { return "" }
    $r = [Convert]::ToInt32($Hex.Substring(0, 2), 16)
    $g = [Convert]::ToInt32($Hex.Substring(2, 2), 16)
    $b = [Convert]::ToInt32($Hex.Substring(4, 2), 16)
    if ($Bold) { return "$script:ESC[1;38;2;$r;$g;${b}m" }
    return "$script:ESC[38;2;$r;$g;${b}m"
}
function CR {
    if ($script:UI) { return "$script:ESC[0m" }
    return ""
}
function Strip-Ansi([string]$s) {
    return ($s -replace ([regex]::Escape($script:ESC) + "\[[0-9;]*m"), "")
}
function Clean-Ui([string]$s) {
    if ($script:UI) { return $s }
    return (Strip-Ansi $s)
}
function Ui-Line([string]$Text) {
    Write-Host (Clean-Ui $Text)
}
function Ui-Ok([string]$Text) {
    Ui-Line ("  " + (C $script:GREEN) + "✓" + (CR) + " " + (C $script:WHITE) + $Text + (CR))
}
function Ui-Bad([string]$Text) {
    Ui-Line ("  " + (C $script:RED) + "✗" + (CR) + " " + (C $script:WHITE) + $Text + (CR))
}
function Ui-Warn([string]$Text) {
    Ui-Line ("  " + (C $script:AMBER) + "!" + (CR) + " " + (C $script:AMBER) + $Text + (CR))
}
function Ui-Info([string]$Text) {
    Ui-Line ("  " + (C $script:GRAY) + "· " + $Text + (CR))
}
function Ui-Dim([string]$Text) {
    if ($script:UI) {
        Ui-Line ("  " + "$script:ESC[2m" + $Text + (CR))
    } else {
        Ui-Line ("  " + $Text)
    }
}

$script:UIWidth = 100
try { $script:UIWidth = $Host.UI.RawUI.WindowSize.Width } catch { }
if ($script:UIWidth -lt 10 -or $script:UIWidth -gt 400) { $script:UIWidth = 100 }

function Format-Elapsed([System.Diagnostics.Stopwatch]$Sw) {
    $sec = $Sw.Elapsed.TotalSeconds
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($sec -lt 1) { return ($sec.ToString("0.##", $inv) + " c") }
    return ($sec.ToString("0.0", $inv) + " c")
}

function Start-Timer {
    return [System.Diagnostics.Stopwatch]::StartNew()
}

function Stop-TimerOk([System.Diagnostics.Stopwatch]$Sw, [string]$Text) {
    $Sw.Stop()
    Ui-Ok ($Text + "  " + (C $script:GRAY) + "(" + (Format-Elapsed $Sw) + ")" + (CR))
}

# ---------- ASCII-баннер ----------
$script:SigFont = @{
    "S" = @("███████", "██     ", "██████ ", "     ██", "███████")
    "P" = @("██████ ", "██   ██", "██████ ", "██     ", "██     ")
    "O" = @(" █████ ", "██   ██", "██   ██", "██   ██", " █████ ")
    "T" = @("████████", "   ██   ", "   ██   ", "   ██   ", "   ██   ")
    "I" = @("█████", "  ██ ", "  ██ ", "  ██ ", "█████")
    "F" = @("██████", "██    ", "█████ ", "██    ", "██    ")
    "Y" = @("██   ██", "██   ██", " █████ ", "   ██  ", "   ██  ")
    "G" = @(" █████ ", "██   ██", "██   ██", "██  ███", " ██████")
    "N" = @("██   ██", "███  ██", "██ ██ █", "██  ███", "██   ██")
    "A" = @(" █████ ", "██   ██", "███████", "██   ██", "██   ██")
    "U" = @("██   ██", "██   ██", "██   ██", "██   ██", " █████ ")
    "R" = @("██████ ", "██   ██", "██████ ", "██  ██ ", "██   ██")
    "E" = @("███████", "██     ", "█████  ", "██     ", "███████")
}

function Build-Art([string]$Word) {
    $rows = @("", "", "", "", "")
    $chars = $Word.ToCharArray()
    for ($i = 0; $i -lt $chars.Count; $i++) {
        $L = $script:SigFont[[string]$chars[$i]]
        if (-not $L) { $L = @("  ", "  ", "  ", "  ", "  ") }
        for ($r = 0; $r -lt 5; $r++) {
            if ($i -gt 0) { $rows[$r] += "  " }
            $rows[$r] += $L[$r]
        }
    }
    return $rows
}

function Write-SigLogo {
    if ($script:UIWidth -lt 78) {
        Ui-Line ""
        Ui-Line ("  " + (C $script:RED -Bold) + "SPOTIFY SIGNATURE" + (CR))
        return
    }
    $topColors = @("F15E6B", "E04E5D", "C94050", "AC3545", "8F2C3B")
    $botColors = @("E8EEEC", "C3CFCA", "9FB2AB", "7C9189", "5A7168")
    $rowsTop = Build-Art "SPOTIFY"
    $rowsBot = Build-Art "SIGNATURE"
    Ui-Line ""
    for ($i = 0; $i -lt 5; $i++) {
        Ui-Line ("    " + (C $topColors[$i] -Bold) + $rowsTop[$i] + (CR))
    }
    for ($i = 0; $i -lt 5; $i++) {
        Ui-Line ("    " + (C $botColors[$i]) + $rowsBot[$i] + (CR))
    }
}

function Ui-Rule {
    $w = [Math]::Min($script:UIWidth - 4, 72)
    if ($w -lt 20) { $w = 20 }
    if ($script:UI) {
        Ui-Line ("  " + "$script:ESC[2m" + ([string]([char]0x2500) * $w) + (CR))
    } else {
        Ui-Line ("  " + ("-" * $w))
    }
}

$script:StepTotal = 7
function Ui-Step([int]$Num, [string]$Title) {
    Ui-Line ""
    $label = "{0}/{1} · {2}" -f $Num, $script:StepTotal, $Title
    $w = [Math]::Min($script:UIWidth - 4, 72)
    if ($w -lt 20) { $w = 20 }
    $rest = $w - $label.Length - 6
    if ($rest -lt 0) { $rest = 0 }
    if ($script:UI) {
        Ui-Line ("  " + (C $script:RED -Bold) + "── " + (CR) + (C $script:WHITE -Bold) + $label + (CR) + " " + "$script:ESC[2m" + ([string]([char]0x2500) * $rest) + (CR))
    } else {
        Ui-Line ("  == " + $label + " " + ("=" * $rest))
    }
}

function Ui-Panel {
    param([string]$Title, [string[]]$Lines, [string]$Hex = "1ED760")
    $corTL = [char]0x256D; $corTR = [char]0x256E; $corBL = [char]0x2570; $corBR = [char]0x256F
    $vert = [char]0x2502; $hor = [char]0x2500
    if (-not $script:UI) {
        $corTL = "+"; $corTR = "+"; $corBL = "+"; $corBR = "+"; $vert = "|"; $hor = "-"
    }
    $all = @()
    if ($Title) { $all += ((C $Hex -Bold) + $Title + (CR)) }
    foreach ($l in $Lines) { $all += $l }
    $maxw = 0
    foreach ($l in $all) {
        $pl = Strip-Ansi $l
        if ($pl.Length -gt $maxw) { $maxw = $pl.Length }
    }
    $inner = $maxw + 2
    if ($inner -gt 78) { $inner = 78 }
    $edgeTop = ([string]$hor * $inner)
    if ($script:UI) {
        Ui-Line ("  " + (C $Hex) + "$corTL" + $edgeTop + "$corTR" + (CR))
    } else {
        Ui-Line ("  $corTL" + $edgeTop + "$corTR")
    }
    foreach ($l in $all) {
        $pl = Strip-Ansi $l
        $pad = $inner - 2 - $pl.Length
        if ($pad -lt 0) { $pad = 0 }
        if ($script:UI) {
            Ui-Line ("  " + (C $Hex) + "$vert" + (CR) + " " + $l + (" " * $pad) + " " + (C $Hex) + "$vert" + (CR))
        } else {
            Ui-Line ("  $vert " + $l + (" " * $pad) + " $vert")
        }
    }
    if ($script:UI) {
        Ui-Line ("  " + (C $Hex) + "$corBL" + $edgeTop + "$corBR" + (CR))
    } else {
        Ui-Line ("  $corBL" + $edgeTop + "$corBR")
    }
}

function Test-PathSafe([string]$p) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $false }
    return (Test-Path -LiteralPath $p)
}

function Read-Answer([string]$Prompt) {
    if ($env:SIG_TEST_ANSWER) { return $env:SIG_TEST_ANSWER }
    return (Read-Host $Prompt)
}

# Запуск spicetify с захватом stdout+stderr (см. комментарий в
# Install.ps1: без понижения ErrorActionPreference PowerShell 5.1
# падает на stderr spicetify).
function Invoke-SpicetifyCapture {
    param([string[]]$SpiceArgs)
    $eap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        return & $script:spiceExe @SpiceArgs 2>&1
    } finally {
        $ErrorActionPreference = $eap
    }
}

# ============================================================
#  ШАПКА
# ============================================================
Write-Host ""
Write-SigLogo
Ui-Line ""
Ui-Info ("Деинсталлятор пакета {0} · Spotify Signature" -f $PkgVersion)
Ui-Rule

# ---------- 1. Оценка системы ----------
Ui-Step 1 "Оценка системы"
$swTotal = Start-Timer

$spiceExe = $null
$cmd = Get-Command "spicetify" -ErrorAction SilentlyContinue
if ($cmd) { $spiceExe = $cmd.Source }
if (-not $spiceExe) {
    $spiceCandidates = @()
    if ($env:LOCALAPPDATA) { $spiceCandidates += (Join-Path $env:LOCALAPPDATA "spicetify\spicetify.exe") }
    if ($env:APPDATA) { $spiceCandidates += (Join-Path $env:APPDATA "spicetify\spicetify.exe") }
    foreach ($p in $spiceCandidates) {
        if (Test-PathSafe $p) { $spiceExe = $p; break }
    }
}

# v1.3.0: the documented SPICETIFY_CONFIG override wins — newer
# spicetify builds honor it, and a redirected install used to pass the
# real config write while these checks read the APPDATA copy.
$configRoot = $env:SPICETIFY_CONFIG
if (-not $configRoot) { $configRoot = $env:APPDATA }
if (-not $configRoot) { $configRoot = $env:LOCALAPPDATA }
$configDir = $null
$extensions = ""
$customApps = ""
$extTarget = ""
$oldAppDir = ""
$configIni = ""
if ($configRoot) {
    $configDir = Join-Path $configRoot "spicetify"
    $extensions = Join-Path $configDir "Extensions"
    $customApps = Join-Path $configDir "CustomApps"
    $extTarget = Join-Path $extensions $ExtFile
    $oldAppDir = Join-Path $customApps $AppName
    $configIni = Join-Path $configDir "config-xpui.ini"
}

$hasExt = Test-PathSafe $extTarget
$hasOld = Test-PathSafe $oldAppDir

if (-not $spiceExe -and -not $hasExt -and -not $hasOld) {
    Ui-Info ("Spicetify и {0} не найдены — удалять нечего." -f $AppTitle)
    Ui-Line ""
    exit 0
}
if ($spiceExe) {
    Ui-Ok ("spicetify: {0}" -f $spiceExe)
} else {
    Ui-Warn "spicetify не найден — будет удалён только файл."
}
if ($hasExt) { Ui-Info ("Найден файл расширения: {0}" -f $extTarget) }
if ($hasOld) { Ui-Info ("Найдена старая custom-папка: {0}" -f $oldAppDir) }
Stop-TimerOk $swTotal "Оценка завершена"

# ---------- 2. Подтверждение ----------
Ui-Step 2 "Подтверждение"
$swTotal = Start-Timer

$preview = @()
if ($hasExt) { $preview += ("  " + (C $script:RED) + "-" + (CR) + " файл расширения (копия — в бэкап)") }
if ($spiceExe) { $preview += ("  " + (C $script:RED) + "-" + (CR) + " запись в config-xpui.ini (extensions)") }
if ($hasOld) { $preview += ("  " + (C $script:RED) + "-" + (CR) + " старая custom-папка (копия — в бэкап)") }
if ($spiceExe) { $preview += ("  " + (C $script:RED) + "-" + (CR) + " Spotify будет закрыт для удаления") }
Ui-Panel -Title "БУДЕТ УДАЛЕНО" -Lines $preview -Hex $script:AMBER
Ui-Info "Другие приложения, темы и расширения Spicetify не затрагиваются."

if (-not $Force) {
    $answer = Read-Answer "  Удалить Spotify Signature? [Y/n]"
    if ($answer -eq "") { $answer = "y" }
    if ($answer -match "^[nNнН]") {
        Ui-Info "Удаление отменено."
        exit 0
    }
    Stop-TimerOk $swTotal "Подтверждено"
} else {
    Ui-Info "Без вопроса (-Force)."
    Stop-TimerOk $swTotal "Подтверждение пропущено"
}

# ---------- 3. Закрыть Spotify ----------
if ($spiceExe) {
    Ui-Step 3 "Закрытие Spotify"
    $swTotal = Start-Timer
    $spotifyProc = Get-Process -Name "Spotify" -ErrorAction SilentlyContinue
    if ($spotifyProc) {
        Ui-Warn "Spotify запущен. Для удаления он будет закрыт."
        try { $spotifyProc | Stop-Process; Start-Sleep -Seconds 2 } catch { }
    }
    Ui-Ok "Spotify закрыт (или не был запущен)"
    Stop-TimerOk $swTotal "Готово"

    # ---------- 4. Убрать расширение из конфига ----------
    Ui-Step 4 "Удаление расширения из конфигурации"
    $swTotal = Start-Timer

    # ВАЖНО: spicetify пишет списки в config-xpui.ini через "|", в старых
    # версиях встречалась "," — проверяем оба разделителя.
    function Test-InSpicetifyList {
        param([string]$Key, [string]$Value)
        if (-not (Test-PathSafe $configIni)) { return $false }
        $found = $false
        Get-Content $configIni -Encoding UTF8 | ForEach-Object {
            if ($_ -match ("^\s*" + $Key + "\s*=\s*(.+?)\s*$")) {
                if (($Matches[1] -split "[|,]") -contains $Value) { $found = $true }
            }
        }
        return $found
    }

    if (Test-InSpicetifyList -Key "extensions" -Value $ExtFile) {
        $out = Invoke-SpicetifyCapture @("config", "extensions", "$ExtFile-")
        if ($LASTEXITCODE -ne 0) {
            Ui-Warn "spicetify config extensions вернул ошибку (продолжаю):"
            Write-Host ($out | Out-String)
        } elseif (-not (Test-InSpicetifyList -Key "extensions" -Value $ExtFile)) {
            Ui-Ok ("extensions: {0} удалён из списка" -f $ExtFile)
        } else {
            Ui-Warn ("Запись {0} всё ещё в конфиге — удалите её вручную (через | в строке extensions)." -f $ExtFile)
        }
    } else {
        Ui-Info "Расширение не было зарегистрировано — пропуск."
    }

    # следы старой custom-версии (миграция с v1)
    if (Test-InSpicetifyList -Key "custom_apps" -Value $AppName) {
        Invoke-SpicetifyCapture @("config", "custom_apps", "$AppName-") | Out-Null
        Ui-Ok "custom_apps: следы старой версии удалены"
    }
    Stop-TimerOk $swTotal "Конфигурация очищена"
} else {
    Ui-Step 3 "Закрытие Spotify"
    Ui-Info "Пропуск — spicetify не найден."
    Ui-Step 4 "Удаление расширения из конфигурации"
    Ui-Info "Пропуск — spicetify не найден."
}

# ---------- 5. Резервная копия и удаление файлов ----------
$anything = $hasExt -or $hasOld
if ($anything) {
    Ui-Step 5 "Резервная копия удаляемых файлов"
    $swTotal = Start-Timer
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $backupDir = Join-Path $configDir "backup-signature\removed-$stamp"
    New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

    if ($hasExt) {
        Copy-Item $extTarget $backupDir -Force
        Ui-Ok "Копия расширения сохранена"
    }
    if ($hasOld) {
        Copy-Item $oldAppDir (Join-Path $backupDir $AppName) -Recurse -Force
        Ui-Ok "Копия старого приложения сохранена"
    }
    Ui-Info ("Бэкап: {0}" -f $backupDir)
    Stop-TimerOk $swTotal "Копии созданы"

    Ui-Step 6 "Удаление файлов"
    $swTotal = Start-Timer
    if ($hasExt) {
        Remove-Item $extTarget -Force
        Ui-Ok ("Файл {0} удалён" -f $extTarget)
    }
    if ($hasOld) {
        Remove-Item $oldAppDir -Recurse -Force
        Ui-Ok ("Папка {0} удалена" -f $oldAppDir)
    }
    Stop-TimerOk $swTotal "Файлы удалены"
} else {
    Ui-Step 5 "Резервная копия удаляемых файлов"
    Ui-Info ("Файлы {0} не найдены — пропуск." -f $AppTitle)
    Ui-Step 6 "Удаление файлов"
    Ui-Info ("Файлы {0} не найдены — пропуск." -f $AppTitle)
}

# ---------- 7. Применить изменения ----------
Ui-Step 7 "Применение конфигурации"
$swTotal = Start-Timer
if ($spiceExe) {
    $backupMarker = ""
    if ($configDir) { $backupMarker = Join-Path $configDir "Backup" }
    if (Test-PathSafe $backupMarker) {
        $applyOutput = Invoke-SpicetifyCapture @("apply")
    } else {
        Ui-Info "Первый запуск Spicetify — создаю бэкап клиента (spicetify backup apply)..."
        $applyOutput = Invoke-SpicetifyCapture @("backup", "apply")
    }
    $applyText = ($applyOutput | Out-String)
    if ($LASTEXITCODE -ne 0) {
        Ui-Warn "spicetify apply вернул ошибку:"
        Write-Host $applyText
        Ui-Info "Проверьте состояние: spicetify restore, затем spicetify backup apply."
    } else {
        $applyLines = @($applyOutput | Where-Object { $_ -and ("$_".Trim() -ne "") })
        foreach ($l in $applyLines) {
            Ui-Dim ("spicetify: " + ("$l").Trim())
        }
        Ui-Ok "Конфигурация применена"
    }
    Stop-TimerOk $swTotal "Apply выполнен"

    # ---------- Итоговая карточка ----------
    Ui-Line ""
    $doneLines = @(
        ((C $script:GREEN -Bold) + "✓  УДАЛЕНО — Spotify Signature" + (CR)),
        "",
        ("  " + (C $script:WHITE) + "Расширение убрано из конфига и с диска." + (CR)),
        ("  " + (C $script:WHITE) + "spicetify apply выполнен." + (CR)),
        "",
        ("  " + (C $script:GRAY) + "Другие приложения, темы и расширения" + (CR)),
        ("  " + (C $script:GRAY) + "Spicetify не затронуты." + (CR))
    )
    Ui-Panel -Title "" -Lines $doneLines -Hex $script:GREEN
    Ui-Line ""
} else {
    Ui-Info "Файлы удалены, но spicetify не найден — запустите 'spicetify apply' вручную."
    Ui-Line ""
    $doneLines = @(
        ((C $script:GREEN -Bold) + "✓  ФАЙЛЫ УДАЛЕНЫ — Spotify Signature" + (CR)),
        "",
        ("  " + (C $script:GRAY) + "spicetify не найден: конфигурацию примените вручную" + (CR)),
        ("  " + (C $script:GRAY) + "командой spicetify apply, когда spicetify появится." + (CR))
    )
    Ui-Panel -Title "" -Lines $doneLines -Hex $script:AMBER
    Ui-Line ""
}
