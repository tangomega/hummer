# tools/post-commit.ps1
# Invoked by .git/hooks/post-commit to append a "commit" record to buildlog/<yyyy-mm-dd>.jsonl.
# ASCII-only; works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$logDir = if ($env:HUMMER_BUILDLOG_DIR) { $env:HUMMER_BUILDLOG_DIR } else { Join-Path $repoRoot 'buildlog' }
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
}

$hash = (& git -C $repoRoot rev-parse HEAD).Trim()
$message = (& git -C $repoRoot log -1 --pretty=%s).Trim()
$rawFiles = & git -C $repoRoot diff-tree --no-commit-id --name-only -r --root HEAD
$files = @()
foreach ($f in $rawFiles) {
    if ($null -ne $f -and $f.Trim().Length -gt 0) {
        $files += $f.Trim()
    }
}

$utcNow = [DateTime]::UtcNow
$logFile = Join-Path $logDir ($utcNow.ToString('yyyy-MM-dd') + '.jsonl')

$record = [ordered]@{
    t       = $utcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    kind    = 'commit'
    cmd     = 'git commit'
    line    = $message
    hash    = $hash
    message = $message
    files   = $files
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$json = ConvertTo-Json -InputObject $record -Compress -Depth 6
[System.IO.File]::AppendAllText($logFile, $json + "`n", $utf8NoBom)
