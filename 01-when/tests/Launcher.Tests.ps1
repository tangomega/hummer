# 01-when/tests/Launcher.Tests.ps1
# Offline tests for the double-click launchers. Never starts when.ps1 or a console window.
# Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$whenDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $whenDir '..')).Path
. (Join-Path (Join-Path $repoRoot 'shared') 'TestHarness.ps1')

Reset-TestSuite

$isWin = ($PSVersionTable.PSEdition -ne 'Core') -or $IsWindows
$files = @(
    (Join-Path $whenDir 'when.cmd'),
    (Join-Path $whenDir 'when.sh'),
    (Join-Path $whenDir 'when.desktop'),
    (Join-Path (Join-Path $repoRoot 'tools') 'install-shortcut.ps1')
)

function Read-Raw {
    param([string]$Path)
    return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::ASCII)
}

Test-Case 'launchers exist' {
    foreach ($f in $files) { Assert-True (Test-Path -LiteralPath $f) "missing $f" }
}

Test-Case 'launchers are 7-bit ascii' {
    foreach ($f in $files) {
        $bytes = [System.IO.File]::ReadAllBytes($f)
        foreach ($b in $bytes) {
            if ($b -gt 127) { throw "non-ascii byte in $f" }
        }
    }
}

Test-Case 'when.cmd points at when.ps1 with pwsh first, then windows powershell' {
    $t = Read-Raw (Join-Path $whenDir 'when.cmd')
    Assert-True ($t -match 'when\.ps1') 'no when.ps1'
    Assert-True ($t.Contains('C:\Program Files\PowerShell\7\pwsh.exe')) 'no pwsh 7 path'
    Assert-True ($t -match 'WindowsPowerShell\\v1\.0\\powershell\.exe') 'no windows powershell 5.1 fallback'
    Assert-True ($t.Contains('-NoProfile -ExecutionPolicy Bypass')) 'flags missing'
}

Test-Case 'when.cmd sets title, size, key wait, and passes the exit code' {
    $t = Read-Raw (Join-Path $whenDir 'when.cmd')
    Assert-True ($t.Contains('VERSION')) 'does not read VERSION'
    Assert-True ($t -match 'title when %VER%') 'title does not include %VER%'
    Assert-True ($t -match 'mode con: cols=100 lines=34') 'size not 100x34'
    Assert-True ($t.Contains('press any key to close')) 'no key prompt'
    Assert-True ($t.Contains('exit /b %RC%')) 'exit code not passed through'
}

Test-Case 'when.cmd uses CRLF line endings' {
    $t = Read-Raw (Join-Path $whenDir 'when.cmd')
    $bare = [regex]::Matches($t, "(?<!`r)`n").Count
    Assert-Equal 0 $bare 'bare LF count'
}

Test-Case 'when.sh and when.desktop point at when.ps1 and use LF' {
    $sh = Read-Raw (Join-Path $whenDir 'when.sh')
    Assert-True ($sh.StartsWith('#!/bin/sh')) 'no shebang'
    Assert-True ($sh.Contains('VERSION')) 'when.sh does not read VERSION'
    Assert-True ($sh -match 'pwsh .*when\.ps1') 'no pwsh when.ps1 call'
    Assert-True ($sh.Contains('press any key to close')) 'no key prompt'
    Assert-True ($sh.Contains('exit "$RC"')) 'exit code not passed through'
    Assert-False ($sh.Contains("`r")) 'CR in when.sh'
    $d = Read-Raw (Join-Path $whenDir 'when.desktop')
    Assert-True ($d.StartsWith('[Desktop Entry]')) 'no desktop entry header'
    Assert-True ($d -match '(?m)^Terminal=true\s*$') 'not run in a terminal'
    Assert-True ($d.Contains('when.sh')) 'no when.sh'
    Assert-False ($d.Contains("`r")) 'CR in when.desktop'
}

Test-Case 'install-shortcut makes when.lnk to when.cmd with a built-in icon' {
    if (-not $isWin) { return }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('when-lnk-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        $script = Join-Path (Join-Path $repoRoot 'tools') 'install-shortcut.ps1'
        $null = & $script -Desktop $tmp
        Assert-Equal 0 $LASTEXITCODE 'exit code'
        $link = Join-Path $tmp 'when.lnk'
        Assert-True (Test-Path -LiteralPath $link) 'when.lnk not made'
        $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
        Assert-Equal (Join-Path $whenDir 'when.cmd') $sc.TargetPath 'target'
        Assert-True ($sc.IconLocation -match 'timedate\.cpl') 'icon not built in'
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Test-Case 'install-shortcut fails cleanly on a missing folder' {
    if (-not $isWin) { return }
    $script = Join-Path (Join-Path $repoRoot 'tools') 'install-shortcut.ps1'
    $out = (& $script -Desktop (Join-Path ([System.IO.Path]::GetTempPath()) 'when-no-such-dir-xyz')) -join "`n"
    Assert-Equal 3 $LASTEXITCODE 'exit code'
    Assert-True ($out.Contains('why .....')) 'no why line'
    Assert-True ($out.Contains('try .....')) 'no try line'
}

Test-Case 'no binary icon files are added under 01-when or tools' {
    $bad = Get-ChildItem -LiteralPath $whenDir, (Join-Path $repoRoot 'tools') -Recurse -File |
        Where-Object { $_.Extension -in @('.ico', '.png', '.exe', '.dll', '.lnk') }
    Assert-Equal 0 @($bad).Count 'binary files'
}

Write-Output "launcher tests ..... $($Script:TestPassed) passed, $($Script:TestFailed) failed"
if ($Script:TestFailed -gt 0) { exit 3 }
exit 0
