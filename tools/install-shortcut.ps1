# tools/install-shortcut.ps1
# Makes a desktop shortcut "fraction clock" that points at 01-fraction-clock/fraction-clock.cmd.
# Runs only when the user runs it. Uses a built-in Windows icon, so no binary
# files are kept in the repo. Windows only. ASCII-only; Windows PowerShell 5.1 and 7.
# usage: tools/install-shortcut.ps1 [-Desktop <folder>]

param(
    [string]$Desktop = ''
)

$ErrorActionPreference = 'Stop'

$ex = [string][char]0x2715

function Write-ShortcutError {
    param([string]$Word, [string]$Why, [string]$Try)
    Write-Output "$ex $Word"
    Write-Output "why ..... $Why"
    Write-Output "try ..... $Try"
}

$isWin = ($PSVersionTable.PSEdition -ne 'Core') -or $IsWindows
if (-not $isWin) {
    Write-ShortcutError 'unsupported' 'desktop shortcuts are made on Windows only' 'on the Pi, copy 01-fraction-clock/fraction-clock.desktop to your desktop'
    exit 3
}

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$target = Join-Path (Join-Path $repoRoot '01-fraction-clock') 'fraction-clock.cmd'
if (-not (Test-Path -LiteralPath $target)) {
    Write-ShortcutError 'missing' "launcher not found: $target" 'run this from a complete checkout'
    exit 3
}

if ([string]::IsNullOrWhiteSpace($Desktop)) {
    $Desktop = [Environment]::GetFolderPath('Desktop')
}
if ([string]::IsNullOrWhiteSpace($Desktop) -or -not (Test-Path -LiteralPath $Desktop)) {
    Write-ShortcutError 'no desktop' 'the desktop folder was not found' 'pass -Desktop <folder>'
    exit 3
}

$linkPath = Join-Path $Desktop 'fraction clock.lnk'
try {
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut($linkPath)
    $lnk.TargetPath = $target
    $lnk.WorkingDirectory = Split-Path -Parent $target
    $lnk.Description = 'fraction clock: how does my computer know what time it is'
    $lnk.IconLocation = (Join-Path (Join-Path $env:SystemRoot 'System32') 'timedate.cpl') + ',0'
    $lnk.WindowStyle = 1
    $lnk.Save()
} catch {
    Write-ShortcutError 'failed' ($_.Exception.Message -replace '\r?\n', ' ') 'check that the desktop folder is writable'
    exit 3
}

Write-Output "shortcut ..... $linkPath"
Write-Output "target ..... $target"
Write-Output 'icon ..... timedate.cpl (built into Windows)'
exit 0
