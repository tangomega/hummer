# tools/rec.ps1
# Runs any command, passes stdout/stderr and exit code through unchanged,
# and appends each event/output line as JSONL to buildlog/<yyyy-mm-dd>.jsonl.
# ASCII-only; works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).

$ErrorActionPreference = 'Stop'

if ($args.Count -eq 0) {
    [Console]::Error.WriteLine('usage: tools/rec.ps1 <command> [args...]')
    exit 2
}

$repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$logDir = if ($env:HUMMER_BUILDLOG_DIR) { $env:HUMMER_BUILDLOG_DIR } else { Join-Path $repoRoot 'buildlog' }
if (-not (Test-Path -LiteralPath $logDir)) {
    New-Item -ItemType Directory -Force -Path $logDir | Out-Null
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Protect-RecText {
    <# Scrubs email addresses (including JSON-escaped angle brackets) and local user home paths before writing buildlog JSONL. #>
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $out = [regex]::Replace($Text, '(?i)\\u003c\s*[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\s*\\u003e', '\u003cemail\u003e')
    $out = [regex]::Replace($out, '[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}', '<email>')
    $out = [regex]::Replace($out, '(?i)([A-Za-z]:\\+Users\\+)[^\\/\s"''>]+', '${1}USER')
    $out = [regex]::Replace($out, '(?i)(/home/)[^\\/\s"''>]+', '${1}USER')
    $out = [regex]::Replace($out, '(?i)(/Users/)[^\\/\s"''>]+', '${1}USER')
    return $out
}

function Write-RecJsonLine {
    param([System.Collections.IDictionary]$Record)
    $utcNow = [DateTime]::UtcNow
    $logFile = Join-Path $logDir ($utcNow.ToString('yyyy-MM-dd') + '.jsonl')
    if ($Record.Contains('cmd')) { $Record['cmd'] = Protect-RecText ([string]$Record['cmd']) }
    if ($Record.Contains('line')) { $Record['line'] = Protect-RecText ([string]$Record['line']) }
    $json = ConvertTo-Json -InputObject $Record -Compress -Depth 6
    [System.IO.File]::AppendAllText($logFile, $json + "`n", $utf8NoBom)
}

function Format-Win32Arg {
    param([string]$Arg)
    if ($null -eq $Arg -or $Arg.Length -eq 0) {
        return '""'
    }
    if ($Arg -notmatch '[\s"]') {
        return $Arg
    }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $backslashes = 0
    for ($i = 0; $i -lt $Arg.Length; $i++) {
        $ch = $Arg[$i]
        if ($ch -eq '\') {
            $backslashes++
        } elseif ($ch -eq '"') {
            if ($backslashes -gt 0) {
                [void]$sb.Append(('\' * ($backslashes * 2)))
                $backslashes = 0
            }
            [void]$sb.Append('\"')
        } else {
            if ($backslashes -gt 0) {
                [void]$sb.Append(('\' * $backslashes))
                $backslashes = 0
            }
            [void]$sb.Append($ch)
        }
    }
    if ($backslashes -gt 0) {
        [void]$sb.Append(('\' * ($backslashes * 2)))
    }
    [void]$sb.Append('"')
    return $sb.ToString()
}

$rawCmd = [string]$args[0]
$rawArgs = @()
if ($args.Count -gt 1) {
    for ($i = 1; $i -lt $args.Count; $i++) {
        $rawArgs += [string]$args[$i]
    }
}

$cmdDisplayParts = @((Format-Win32Arg $rawCmd))
foreach ($a in $rawArgs) {
    $cmdDisplayParts += (Format-Win32Arg $a)
}
$cmdDisplay = $cmdDisplayParts -join ' '

$isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
$fileName = $rawCmd
$execArgs = $rawArgs

if ($rawCmd -match '\.ps1$') {
    $resolvedScript = $rawCmd
    if (Test-Path -LiteralPath $rawCmd) {
        $resolvedScript = (Resolve-Path -LiteralPath $rawCmd).Path
    }
    $currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($currentExe -match '(?i)pwsh|powershell') {
        $fileName = $currentExe
    } elseif ($isUnix) {
        $fileName = 'pwsh'
    } else {
        $fileName = if ($PSVersionTable.PSEdition -eq 'Core') { 'pwsh' } else { 'powershell.exe' }
    }
    if ($isUnix) {
        $execArgs = @('-NoProfile', '-File', $resolvedScript) + $rawArgs
    } else {
        $execArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $resolvedScript) + $rawArgs
    }
} else {
    $cmdInfo = Get-Command -Name $rawCmd -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $cmdInfo) {
        $fileName = $cmdInfo.Source
    }
}

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $fileName
if ($psi.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
    foreach ($a in $execArgs) {
        [void]$psi.ArgumentList.Add($a)
    }
} else {
    $psi.Arguments = (($execArgs | ForEach-Object { Format-Win32Arg $_ }) -join ' ')
}
$psi.WorkingDirectory = (Get-Location).Path
$psi.UseShellExecute = $false
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.CreateNoWindow = $true
$psi.StandardOutputEncoding = $utf8NoBom
$psi.StandardErrorEncoding = $utf8NoBom

Write-RecJsonLine ([ordered]@{
    t    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    kind = 'start'
    cmd  = $cmdDisplay
    line = ''
})

$proc = New-Object System.Diagnostics.Process
$proc.StartInfo = $psi

try {
    [void]$proc.Start()
} catch {
    $errMsg = $_.Exception.Message
    Write-RecJsonLine ([ordered]@{
        t    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        kind = 'err'
        cmd  = $cmdDisplay
        line = $errMsg
    })
    [Console]::Error.WriteLine($errMsg)
    Write-RecJsonLine ([ordered]@{
        t    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
        kind = 'exit'
        cmd  = $cmdDisplay
        line = ''
        exit = 127
    })
    exit 127
}

$outTask = $proc.StandardOutput.ReadLineAsync()
$errTask = $proc.StandardError.ReadLineAsync()
$outDone = $false
$errDone = $false

while (-not ($outDone -and $errDone)) {
    $pending = New-Object 'System.Collections.Generic.List[System.Threading.Tasks.Task]'
    if (-not $outDone) { [void]$pending.Add($outTask) }
    if (-not $errDone) { [void]$pending.Add($errTask) }

    if ($pending.Count -gt 0) {
        [void][System.Threading.Tasks.Task]::WaitAny($pending.ToArray(), 50)
    }

    if (-not $outDone -and $outTask.IsCompleted) {
        $line = $outTask.Result
        if ($null -eq $line) {
            $outDone = $true
        } else {
            Write-RecJsonLine ([ordered]@{
                t    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                kind = 'out'
                cmd  = $cmdDisplay
                line = $line
            })
            Write-Output $line
            $outTask = $proc.StandardOutput.ReadLineAsync()
        }
    }

    if (-not $errDone -and $errTask.IsCompleted) {
        $line = $errTask.Result
        if ($null -eq $line) {
            $errDone = $true
        } else {
            Write-RecJsonLine ([ordered]@{
                t    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                kind = 'err'
                cmd  = $cmdDisplay
                line = $line
            })
            [Console]::Error.WriteLine($line)
            $errTask = $proc.StandardError.ReadLineAsync()
        }
    }
}

$proc.WaitForExit()
$exitCode = $proc.ExitCode
$proc.Dispose()

Write-RecJsonLine ([ordered]@{
    t    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    kind = 'exit'
    cmd  = $cmdDisplay
    line = ''
    exit = $exitCode
})

exit $exitCode
