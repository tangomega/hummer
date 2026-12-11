# tools/hooks/guard-git-push.ps1
# Antigravity PreToolUse hook: forces interactive user confirmation for any "git push" command.
# Works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux). Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

function Test-GitPushCommand {
    <# Returns $true when a shell command invokes git with subcommand "push". #>
    param([string]$CommandLine)
    if ([string]::IsNullOrWhiteSpace($CommandLine)) { return $false }
    $matches = [regex]::Matches($CommandLine, '(?i)\bgit(?:\.exe)?\b([^\r\n;|&]*)')
    foreach ($m in $matches) {
        $tail = $m.Groups[1].Value.Trim()
        $tokens = @([regex]::Matches($tail, '("[^"]*"|''[^'']*''|\S+)') | ForEach-Object { $_.Value })
        $i = 0
        while ($i -lt $tokens.Count) {
            $tok = $tokens[$i]
            if ($tok -eq '-C' -or $tok -eq '-c' -or $tok -eq '--git-dir' -or $tok -eq '--work-tree') {
                $i += 2
                continue
            }
            if ($tok.StartsWith('-')) {
                $i += 1
                continue
            }
            if ($tok.ToLowerInvariant() -eq 'push') {
                return $true
            }
            break
        }
    }
    return $false
}

try {
    $raw = [Console]::In.ReadToEnd()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        Write-Output '{"decision":"allow"}'
        exit 0
    }
    $payload = ConvertFrom-Json $raw
    $cmdLine = ''
    if ($null -ne $payload.toolCall -and $null -ne $payload.toolCall.args -and $null -ne $payload.toolCall.args.CommandLine) {
        $cmdLine = [string]$payload.toolCall.args.CommandLine
    }

    if (Test-GitPushCommand -CommandLine $cmdLine) {
        $resp = [ordered]@{
            decision = 'force_ask'
            reason   = 'git push publishes commits to GitHub; confirm before pushing.'
        }
        Write-Output (ConvertTo-Json -InputObject $resp -Compress)
    } else {
        Write-Output '{"decision":"allow"}'
    }
} catch {
    Write-Output '{"decision":"allow"}'
}
exit 0
