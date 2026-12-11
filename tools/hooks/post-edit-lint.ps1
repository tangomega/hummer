# tools/hooks/post-edit-lint.ps1
# Antigravity PostToolUse hook: runs shared/TangoLint.ps1 on any edited .ps1 file.
# Works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux). Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

try {
    $raw = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        Write-Output '{}'
        exit 0
    }
    $payload = ConvertFrom-Json $raw
    $targetPath = $null
    if ($null -ne $payload.toolCall -and $null -ne $payload.toolCall.args) {
        if ($null -ne $payload.toolCall.args.Path) {
            $targetPath = [string]$payload.toolCall.args.Path
        }
    }
    if ([string]::IsNullOrWhiteSpace($targetPath) -or ($targetPath -notmatch '\.ps1$')) {
        Write-Output '{}'
        exit 0
    }
    if (-not (Test-Path -LiteralPath $targetPath)) {
        Write-Output '{}'
        exit 0
    }

    $repoRoot = (Resolve-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoLint.ps1')

    $issues = @(Test-TangoSourceAscii -Path @($targetPath))
    if ($issues.Count -eq 0) {
        Write-Output '{}'
        exit 0
    }

    $msg = "Edited $targetPath, but TangoLint found violations:`n- " + ($issues -join "`n- ")
    Write-Output (ConvertTo-Json -InputObject ([ordered]@{ overwriteResult = $msg }) -Compress)
} catch {
    Write-Output '{}'
}
exit 0
