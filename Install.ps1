# ============================================================
#  Spotify Signature — Install.ps1                (пакет v1.3.0)
#
#  Устанавливает РАСШИРЕНИЕ Spicetify (extensions), которое
#  интегрирует Signature-тексты в родной полноэкранный режим
#  Lyrics. Никаких отдельных страниц/приложений не создаёт.
#
#  Запуск: Install.bat (или: powershell -ExecutionPolicy Bypass
#          -File Install.ps1)
#
#  Ключи:
#    -Force        — без интерактивных вопросов (Install.bat
#                    передаёт его по умолчанию, как и раньше)
#    -Interactive  — включить вопросы, даже при запуске из .bat
#    -NoColor      — простой текст без цветов и рамок
#
#  Коды выхода: 0 — успех; 1 — ошибка/отмена.
#
#  НОВОЕ В 1.2.0: обновлён только интерфейс установщика
#  (баннер, карточки, шаги с таймингами, итоговая самопроверка).
#  Логика установки 1:1 совпадает с v1.1.0: те же шаги, те же
#  пути, те же проверки и коды выхода.
# ============================================================

param(
    [switch]$Force,
    [switch]$Interactive,
    [switch]$NoColor
)

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
try { $PSStyle.OutputRendering = "Ansi" } catch { }

$AppName = "spotify-signature"
$ExtFile = "$AppName.js"
$AppTitle = "Spotify Signature"
$PkgVersion = "1.3.0"
$ExtVersion = "1.2.0"

if ($Interactive) { $Force = $false }

# ============================================================
#  UI-ЯДРО (оформление). Поддержка: Windows Terminal / консоль
#  Windows 10+ (ANSI включается через SetConsoleMode), pwsh на
#  любых ОС. На «старых» консолях цвета и рамки отключаются
#  автоматически — скрипт остаётся полностью рабочим.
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

# Палитра (Spotify Signature)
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
        Ui-Line ("  " + (C $script:GREEN -Bold) + "SPOTIFY SIGNATURE" + (CR))
        return
    }
    $topColors = @("1ED760", "1BCB5A", "17B453", "129E4B", "0E8A43")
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

$script:StepTotal = 10
function Ui-Step([int]$Num, [string]$Title) {
    Ui-Line ""
    $label = "{0}/{1} · {2}" -f $Num, $script:StepTotal, $Title
    $w = [Math]::Min($script:UIWidth - 4, 72)
    if ($w -lt 20) { $w = 20 }
    $rest = $w - $label.Length - 6
    if ($rest -lt 0) { $rest = 0 }
    if ($script:UI) {
        Ui-Line ("  " + (C $script:GREEN -Bold) + "── " + (CR) + (C $script:WHITE -Bold) + $label + (CR) + " " + "$script:ESC[2m" + ([string]([char]0x2500) * $rest) + (CR))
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

function Stop-With-Panel {
    param([string]$Title, [string[]]$Lines)
    Ui-Line ""
    Ui-Panel -Title $Title -Lines $Lines -Hex $script:RED
    exit 1
}

# ============================================================
#  Запуск spicetify с захватом stdout+stderr.
#  ВАЖНО: при $ErrorActionPreference = "Stop" Windows PowerShell
#  5.1 превращает каждую строку stderr нативной программы в
#  NativeCommandError и завершает скрипт. Spicetify пишет часть
#  обычного прогресса в stderr, поэтому на время вызова понижаем
#  ErrorActionPreference и восстанавливаем после.
# ============================================================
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
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path

Write-Host ""
Write-SigLogo
Ui-Line ""
Ui-Info ("Установщик пакета {0} · расширение {1}" -f $PkgVersion, $ExtVersion)
Ui-Rule
Ui-Line ""
Ui-Panel -Title "ЧТО БУДЕТ СДЕЛАНО" -Hex $script:TEAL -Lines @(
    ((C $script:WHITE) + "· копия расширения в %APPDATA%\spicetify\Extensions\" + (CR)),
    ((C $script:WHITE) + "· регистрация в config-xpui.ini и spicetify apply" + (CR)),
    ((C $script:WHITE) + "· миграция со старой custom-версии (если была)" + (CR)),
    ((C $script:WHITE) + "· бэкап конфига в %APPDATA%\spicetify\backup-signature\" + (CR))
)
if (-not $Force) {
    Ui-Info "Режим: с вопросами (ключ -Force отключает вопросы)"
} else {
    Ui-Info "Режим: без вопросов (-Force). Для вопросов запустите Install.bat -Interactive"
}

# ---------- 1. Поиск spicetify ----------
Ui-Step 1 "Поиск Spicetify"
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

if (-not $spiceExe) {
    Stop-With-Panel "SPICETIFY НЕ НАЙДЕН" @(
        ((C $script:WHITE) + "Установите Spicetify по инструкции:" + (CR)),
        ((C $script:BLUE) + "https://spicetify.app/docs/getting-started" + (CR)),
        "",
        ((C $script:WHITE) + "Быстрая установка (PowerShell):" + (CR)),
        ((C $script:TEAL) + "iwr -useb https://raw.githubusercontent.com/spicetify/cli/main/install.ps1 | iex" + (CR)),
        "",
        ((C $script:GRAY) + "После установки Spicetify запустите Install.bat снова." + (CR))
    )
}
Ui-Ok ("spicetify: {0}" -f $spiceExe)

$spiceVersion = "неизвестна"
try {
    $vOut = Invoke-SpicetifyCapture @("-v") | Where-Object { $_ -isnot [System.Management.Automation.ErrorRecord] }
    if ($vOut) { $spiceVersion = ($vOut | Select-Object -First 1).Trim() }
} catch { }
Ui-Info ("Версия: {0}" -f $spiceVersion)
Stop-TimerOk $swTotal "Spicetify найден"

# ---------- 2. Проверка Spotify ----------
Ui-Step 2 "Проверка Spotify"
$swTotal = Start-Timer

# v1.3.0: the documented SPICETIFY_CONFIG override wins — newer
# spicetify builds honor it, and a redirected install would pass the
# real config write while these checks read the APPDATA copy.
$configRoot = $env:SPICETIFY_CONFIG
if (-not $configRoot) { $configRoot = $env:APPDATA }
if (-not $configRoot) { $configRoot = $env:LOCALAPPDATA }
if (-not $configRoot) {
    Stop-With-Panel "НЕ НАЙДЕНЫ ПЕРЕМЕННЫЕ СРЕДЫ" @(
        ((C $script:WHITE) + "Не найдены ни %APPDATA%, ни %LOCALAPPDATA%." + (CR)),
        ((C $script:GRAY) + "Запустите установщик из обычной консоли Windows." + (CR))
    )
}
$configDir = Join-Path $configRoot "spicetify"
$configIni = Join-Path $configDir "config-xpui.ini"
$extensions = Join-Path $configDir "Extensions"
$customApps = Join-Path $configDir "CustomApps"

Ui-Info "Проверка конфигурации spicetify..."
try { Invoke-SpicetifyCapture @() | Out-Null } catch { }

if (-not (Test-PathSafe $configIni)) {
    Stop-With-Panel "КОНФИГ SPICETIFY НЕ НАЙДЕН" @(
        (C $script:WHITE) + ("Ожидался файл: {0}" -f $configIni) + (CR),
        "",
        (C $script:GRAY) + "Запустите 'spicetify' один раз (он создаст конфиг и найдёт" + (CR),
        (C $script:GRAY) + "Spotify), затем запустите Install.bat снова." + (CR)
    )
}

$spotifyPath = $null
Get-Content $configIni -Encoding UTF8 | ForEach-Object {
    if ($_ -match "^\s*spotify_path\s*=\s*(.+?)\s*$") { $spotifyPath = $Matches[1] }
}
if (-not $spotifyPath -or -not (Test-PathSafe $spotifyPath)) {
    Ui-Warn "Путь к Spotify не найден в конфиге spicetify."
    Ui-Warn "Spicetify сам подскажет путь при 'spicetify'. Продолжаем."
}

$prefsLine = $null
if ($spotifyPath) {
    $prefsPath = Join-Path $spotifyPath "prefs"
    Get-Content $configIni -Encoding UTF8 | ForEach-Object {
        if ($_ -match "^\s*prefs_path\s*=\s*(.+?)\s*$") { $prefsLine = $Matches[1] }
    }
}

$isStore = $false
if ($spotifyPath -and ($spotifyPath -like "*WindowsApps*" -or $spotifyPath -like "*Microsoft*")) {
    $isStore = $true
}
if (-not $isStore) {
    try {
        $pkg = Get-AppxPackage -Name "SpotifyAB.SpotifyMusic" -ErrorAction SilentlyContinue
        if ($pkg) { $isStore = $true }
    } catch { }
}

if ($isStore) {
    Ui-Warn "Обнаружена Microsoft Store версия Spotify."
    Ui-Warn "Spicetify поддерживает её лишь частично: после модификации обычный ярлык/плитка"
    Ui-Warn "Store запускает неизменённый клиент — Spotify нужно запускать через 'spicetify auto'."
    Ui-Warn "Надёжный вариант — обычный установщик с spotify.com/download."
    if (-not $Force) {
        $answer = Read-Answer "  Продолжить установку для Store-версии? [y/N]"
        if ($answer -notmatch "^[yYдД]") {
            Ui-Info "Установка отменена. Инструкция по переходу на обычную версию — в README-RU.md (раздел 2.3)."
            exit 1
        }
    }
} else {
    if ($spotifyPath) {
        Ui-Ok ("Spotify: {0}" -f $spotifyPath)
    }
}
Stop-TimerOk $swTotal "Конфигурация проверена"

# ---------- 3. Проверка файлов ----------
Ui-Step 3 "Проверка файлов"
$swTotal = Start-Timer

$extSource = Join-Path $scriptDir $ExtFile
if (-not (Test-PathSafe $extSource)) {
    Stop-With-Panel "ФАЙЛ РАСШИРЕНИЯ НЕ НАЙДЕН" @(
        ((C $script:WHITE) + ("Ожидался файл: {0}" -f $extSource) + (CR)),
        "",
        ((C $script:GRAY) + "Распакуйте ZIP целиком и запускайте Install.bat" + (CR)),
        ((C $script:GRAY) + "из папки архива — рядом со spotify-signature.js." + (CR))
    )
}
Ui-Ok ("Расширение найдено: {0}" -f $ExtFile)
Stop-TimerOk $swTotal "Файлы на месте"

# ---------- 4. Проверка запущенного Spotify ----------
Ui-Step 4 "Проверка запущенного Spotify"
$swTotal = Start-Timer

$spotifyProc = Get-Process -Name "Spotify" -ErrorAction SilentlyContinue
if ($spotifyProc) {
    Ui-Warn "Spotify сейчас запущен."
    if ($Force) {
        Ui-Info "Останавливаю Spotify (-Force)..."
        try { $spotifyProc | Stop-Process -Force; Start-Sleep -Seconds 2 } catch { }
    } else {
        $answer = Read-Answer "  Закрыть Spotify и продолжить? [Y/n]"
        if ($answer -match "^[nNнН]") {
            Ui-Bad "Установка отменена. Закройте Spotify и запустите скрипт снова."
            exit 1
        }
        try { $spotifyProc | Stop-Process; Start-Sleep -Seconds 2 } catch { }
    }
} else {
    Ui-Ok "Spotify не запущен"
}
Stop-TimerOk $swTotal "Готово к установке"

# ---------- 5. Резервные копии ----------
Ui-Step 5 "Резервное копирование"
$swTotal = Start-Timer

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$backupRoot = Join-Path $configDir "backup-signature"
$backupDir = Join-Path $backupRoot $stamp
New-Item -ItemType Directory -Path $backupDir -Force | Out-Null

if (Test-PathSafe $configIni) {
    Copy-Item $configIni (Join-Path $backupDir "config-xpui.ini") -Force
    Ui-Ok "Конфиг скопирован в резервную копию"
}

$oldAppDir = Join-Path $customApps $AppName
if (Test-PathSafe $oldAppDir) {
    Copy-Item $oldAppDir (Join-Path $backupDir $AppName) -Recurse -Force
    Ui-Ok "Прежнее custom-приложение сохранено в бэкап"
}
Ui-Info ("Бэкап: {0}" -f $backupDir)
Stop-TimerOk $swTotal "Резервные копии созданы"

# ---------- 6. Установка файлов ----------
Ui-Step 6 "Установка расширения"
$swTotal = Start-Timer

if (-not (Test-PathSafe $extensions)) {
    New-Item -ItemType Directory -Path $extensions -Force | Out-Null
    Ui-Info ("Создана папка: {0}" -f $extensions)
}

$extTarget = Join-Path $extensions $ExtFile
Copy-Item $extSource $extTarget -Force
Ui-Ok ("Файл скопирован: {0}" -f $extTarget)
Stop-TimerOk $swTotal "Файл установлен"

# ---------- 7. Миграция: убрать старое custom-приложение, если было ----------
Ui-Step 7 "Миграция со старой версии"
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

if (Test-InSpicetifyList -Key "custom_apps" -Value $AppName) {
    Ui-Info "Убираю прежнюю регистрацию custom-приложения..."
    $out = Invoke-SpicetifyCapture @("config", "custom_apps", "$AppName-")
    Ui-Ok "Custom-приложение снято с регистрации"
} else {
    Ui-Info "Прежняя custom-версия не зарегистрирована — миграция не требуется."
}
if (Test-PathSafe $oldAppDir) {
    Remove-Item $oldAppDir -Recurse -Force
    Ui-Ok ("Удалена старая папка приложения: {0}" -f $oldAppDir)
}
Stop-TimerOk $swTotal "Миграция завершена"

# ---------- 8. Регистрация расширения ----------
Ui-Step 8 "Регистрация расширения в Spicetify"
$swTotal = Start-Timer

if (Test-InSpicetifyList -Key "extensions" -Value $ExtFile) {
    Ui-Ok ("Расширение уже зарегистрировано: {0}" -f $ExtFile)
} else {
    $out = Invoke-SpicetifyCapture @("config", "extensions", $ExtFile)
    if ($LASTEXITCODE -ne 0) {
        Ui-Bad "spicetify config extensions вернул ошибку:"
        Write-Host ($out | Out-String)
        exit 1
    }
    # проверяем, что запись реально появилась в конфиге
    if (Test-InSpicetifyList -Key "extensions" -Value $ExtFile) {
        Ui-Ok ("extensions = {0} (запись добавлена)" -f $ExtFile)
    } else {
        Stop-With-Panel "ЗАПИСЬ НЕ ПОЯВИЛАСЬ В КОНФИГЕ" @(
            ((C $script:WHITE) + ("spicetify не записал {0} в config-xpui.ini." -f $ExtFile) + (CR)),
            "",
            ((C $script:GRAY) + ("Добавьте вручную: в {0}" -f $configIni) + (CR)),
            ((C $script:GRAY) + ("допишите {0} к строке 'extensions =' через |" -f $ExtFile) + (CR))
        )
    }
}
Stop-TimerOk $swTotal "Регистрация выполнена"

# ---------- 9. Применение ----------
Ui-Step 9 "Применение конфигурации (spicetify apply)"
$swTotal = Start-Timer

# v1.3.0: re-check that Spotify is REALLY gone. The client can relaunch
# during the 2s sleep after Stop-Process; apply through a running client
# fails through the generic error path below. A relauncher is stopped
# once more (best effort), no error is raised — apply just proceeds.
$spotifyAgain = Get-Process -Name "Spotify" -ErrorAction SilentlyContinue
if ($spotifyAgain) {
    Ui-Warn "Spotify перезапустился во время установки — закрываю повторно."
    try { $spotifyAgain | Stop-Process; Start-Sleep -Seconds 2 } catch { }
}

$backupMarker = Join-Path $configDir "Backup"
$applyOutput = $null
if (Test-PathSafe $backupMarker) {
    $applyOutput = Invoke-SpicetifyCapture @("apply")
} else {
    Ui-Info "Первый запуск Spicetify — создаю бэкап клиента (spicetify backup apply)..."
    $applyOutput = Invoke-SpicetifyCapture @("backup", "apply")
}

$applyText = ($applyOutput | Out-String)
if ($LASTEXITCODE -ne 0) {
    Ui-Bad "spicetify apply завершился с ошибкой:"
    Write-Host $applyText
    Ui-Info "Частые решения — в README-RU.md (раздел 6. Устранение неполадок)."
    Ui-Info "Откатить изменения: spicetify restore, затем снова spicetify apply."
    exit 1
}

# Компактный вывод успешного apply: каждая строка — приглушённо.
$applyLines = @($applyOutput | Where-Object { $_ -and ("$_".Trim() -ne "") })
foreach ($l in $applyLines) {
    Ui-Dim ("spicetify: " + ("$l").Trim())
}
Stop-TimerOk $swTotal ("spicetify apply — без ошибок ({0} строк)" -f $applyLines.Count)

# ---------- 10. Финальная самопроверка ----------
Ui-Step 10 "Финальная самопроверка"
$swTotal = Start-Timer

$checks = @()
$checks += [pscustomobject]@{
    Name = "Файл расширения в папке Extensions"
    Ok = (Test-PathSafe $extTarget)
}
$checks += [pscustomobject]@{
    Name = "Запись в config-xpui.ini (extensions)"
    Ok = (Test-InSpicetifyList -Key "extensions" -Value $ExtFile)
}
$checks += [pscustomobject]@{
    Name = "spicetify apply выполнен без ошибок"
    Ok = ($LASTEXITCODE -eq 0)
}
$failed = $false
foreach ($c in $checks) {
    if ($c.Ok) { Ui-Ok $c.Name } else { Ui-Bad $c.Name; $failed = $true }
}

# Показать итоговый список расширений, чтобы было видно соседей
$extLine = $null
Get-Content $configIni -Encoding UTF8 | ForEach-Object {
    if ($_ -match "^\s*extensions\s*=\s*(.+?)\s*$") { $extLine = $Matches[1] }
}
Ui-Info ("Список расширений Spicetify сейчас: {0}" -f $extLine)

if ($failed) {
    Stop-With-Panel "САМОПРОВЕРКА НЕ ПРОЙДЕНА" @(
        ((C $script:WHITE) + "Устраните проблему и запустите Install.bat снова." + (CR)),
        ((C $script:GRAY) + "Подробности — выше в выводе шагов 6-9." + (CR))
    )
}
Stop-TimerOk $swTotal "Самопроверка пройдена"

# ---------- Итоговая карточка ----------
Ui-Ok "Готово!"
Ui-Line ""
$okLines = @(
    ((C $script:GREEN -Bold) + "✓  УСТАНОВЛЕНО — Spotify Signature" + (CR)),
    "",
    ((C $script:GRAY) + "Проверки:" + (CR)),
    ("  " + (C $script:GREEN) + "✓" + (CR) + " Файл расширения в папке Extensions"),
    ("  " + (C $script:GREEN) + "✓" + (CR) + " Запись в config-xpui.ini (extensions)"),
    ("  " + (C $script:GREEN) + "✓" + (CR) + " spicetify apply выполнен без ошибок"),
    "",
    ((C $script:GRAY) + "Что дальше:" + (CR)),
    ("  1. " + (C $script:WHITE) + "Запустите Spotify" + (CR)),
    ("  2. " + (C $script:WHITE) + "Нажмите кнопку Signature рядом с микрофоном —" + (CR)),
    ("     " + (C $script:WHITE) + "откроется полноэкранный режим Lyrics с переводом" + (CR)),
    ("  3. Проверка загрузки: строка " + (C $script:TEAL) + "[Signature] Spotify Signature" + (CR)),
    ("     " + (C $script:TEAL) + "lyrics integration started" + (CR) + " в DevTools-консоли"),
    ("     (меню Spicetify → DevTools → Console)"),
    ("  4. Если тексты остались прежними: выполните в консоли"),
    ("     " + (C $script:TEAL) + "__SIG_DIAGNOSE()" + (CR) + " и пришлите вывод")
)
Ui-Panel -Title "" -Lines $okLines -Hex $script:GREEN
Ui-Line ""
