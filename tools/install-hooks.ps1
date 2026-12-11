# tools/install-hooks.ps1
# Installs the untracked .git/hooks/post-commit hook pointing to tools/post-commit.ps1.
# ASCII-only; works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$hooksDir = Join-Path (Join-Path $repoRoot '.git') 'hooks'
if (-not (Test-Path -LiteralPath $hooksDir)) {
    [Console]::Error.WriteLine("git hooks directory not found: $hooksDir")
    exit 3
}

$hookPath = Join-Path $hooksDir 'post-commit'
$lines = @(
    '#!/bin/sh',
    'REPO_ROOT="$(git rev-parse --show-toplevel)"',
    'if command -v pwsh >/dev/null 2>&1; then',
    '  pwsh -NoProfile -File "$REPO_ROOT/tools/post-commit.ps1"',
    'else',
    '  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$REPO_ROOT/tools/post-commit.ps1"',
    'fi'
)
$content = ($lines -join "`n") + "`n"

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($hookPath, $content, $utf8NoBom)

$isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
if ($isUnix) {
    & chmod +x $hookPath
}

Write-Output "installed post-commit hook at $hookPath"
exit 0
