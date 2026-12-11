# tools/tests/Rec.Tests.ps1
# Offline tests for tools/rec.ps1 and tools/post-commit.ps1.
# Verifies unchanged stdout, stderr, exit codes, JSONL schema, and ASCII-only sources.

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') '..')).Path
$recPath = Join-Path (Join-Path $repoRoot 'tools') 'rec.ps1'
$postCommitPath = Join-Path (Join-Path $repoRoot 'tools') 'post-commit.ps1'

$isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
$currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$psExe = if ($currentExe -match '(?i)pwsh|powershell') {
    $currentExe
} elseif ($isUnix -or $PSVersionTable.PSEdition -eq 'Core') {
    'pwsh'
} else {
    'powershell.exe'
}

function Format-TestWin32Arg {
    param([string]$Arg)
    if ($null -eq $Arg -or $Arg.Length -eq 0) { return '""' }
    if ($Arg -notmatch '[\s"]') { return $Arg }
    return '"' + ($Arg -replace '"', '\"') + '"'
}

$passed = 0
$failed = 0

function Run-ChildProcess {
    param(
        [string]$FileName,
        [string[]]$ArgList,
        [hashtable]$EnvOverrides = @{}
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FileName
    if ($psi.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
        foreach ($a in $ArgList) { [void]$psi.ArgumentList.Add($a) }
    } else {
        $psi.Arguments = (($ArgList | ForEach-Object { Format-TestWin32Arg $_ }) -join ' ')
    }
    $psi.WorkingDirectory = $repoRoot
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    foreach ($k in $EnvOverrides.Keys) {
        $psi.EnvironmentVariables[$k] = [string]$EnvOverrides[$k]
    }
    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    $outText = $p.StandardOutput.ReadToEnd()
    $errText = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    $code = $p.ExitCode
    $p.Dispose()
    return [pscustomobject]@{
        StdOut   = $outText
        StdErr   = $errText
        ExitCode = $code
    }
}

function Split-Lines {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return @() }
    $norm = $Text -replace "`r`n", "`n"
    $norm = $norm.TrimEnd("`n")
    if ($norm.Length -eq 0) { return @() }
    return $norm -split "`n"
}

function Assert-Test {
    param([string]$Name, [scriptblock]$Body)
    try {
        & $Body
        $script:passed++
        Write-Output "$Name ..... [ OK ]"
    } catch {
        $script:failed++
        Write-Output "$Name ..... [FAIL]"
        Write-Output "  why ..... $($_.Exception.Message)"
    }
}

$tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-rec-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $tempDir | Out-Null

try {
    $helperScript = Join-Path $tempDir 'emit.ps1'
    $helperBody = @'
param([string]$Mode = 'ok', [int]$Code = 0)
if ($Mode -eq 'stdout') {
    Write-Output '  alpha line  '
    Write-Output 'beta: 123'
} elseif ($Mode -eq 'stderr') {
    [Console]::Error.WriteLine('err one')
    [Console]::Error.WriteLine('  err two')
} elseif ($Mode -eq 'mixed') {
    Write-Output 'out line 1'
    [Console]::Error.WriteLine('err line 1')
    Write-Output 'out line 2'
} elseif ($Mode -eq 'email') {
    Write-Output 'Author: Alice <alice.dev+1@example.org>'
    Write-Output 'Author: Carol \u003ccarol.dev@example.net\u003e'
    Write-Output 'contact bob@example.com for details'
    Write-Output 'bin: C:\Users\JaneDoe\AppData\pwsh.exe and /home/janedoe/bin'
}
exit $Code
'@
    [System.IO.File]::WriteAllText($helperScript, $helperBody, (New-Object System.Text.UTF8Encoding($false)))

    function Build-PsArgs {
        param([string[]]$TailArgs)
        if ($isUnix) { return @('-NoProfile', '-File') + $TailArgs }
        return @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File') + $TailArgs
    }

    Assert-Test 'stdout passthrough unchanged and exit 0' {
        $logDir = Join-Path $tempDir 'log-stdout'
        $argList = Build-PsArgs @($recPath, $helperScript, '-Mode', 'stdout', '-Code', '0')
        $res = Run-ChildProcess -FileName $psExe -ArgList $argList -EnvOverrides @{ HUMMER_BUILDLOG_DIR = $logDir }
        if ($res.ExitCode -ne 0) { throw "expected exit 0, got $($res.ExitCode)" }
        if ($res.StdErr.Length -ne 0) { throw "expected empty stderr, got '$($res.StdErr)'" }
        $lines = Split-Lines $res.StdOut
        if ($lines.Count -ne 2) { throw "expected 2 stdout lines, got $($lines.Count)" }
        if ($lines[0] -ne '  alpha line  ') { throw "line 0 changed: '$($lines[0])'" }
        if ($lines[1] -ne 'beta: 123') { throw "line 1 changed: '$($lines[1])'" }

        $jsonlFiles = Get-ChildItem -LiteralPath $logDir -Filter '*.jsonl'
        if ($jsonlFiles.Count -ne 1) { throw "expected 1 jsonl file, got $($jsonlFiles.Count)" }
        $records = Get-Content -LiteralPath $jsonlFiles[0].FullName | ForEach-Object { ConvertFrom-Json $_ }
        if ($records.Count -ne 4) { throw "expected 4 jsonl records (start, 2 out, exit), got $($records.Count)" }
        if ($records[0].kind -ne 'start') { throw "record 0 kind expected start, got $($records[0].kind)" }
        if ($records[1].kind -ne 'out' -or $records[1].line -ne '  alpha line  ') { throw 'record 1 mismatch' }
        if ($records[2].kind -ne 'out' -or $records[2].line -ne 'beta: 123') { throw 'record 2 mismatch' }
        if ($records[3].kind -ne 'exit' -or $records[3].exit -ne 0) { throw 'record 3 exit mismatch' }
    }

    Assert-Test 'stderr passthrough unchanged and non-zero exit preserved' {
        $logDir = Join-Path $tempDir 'log-stderr'
        $argList = Build-PsArgs @($recPath, $helperScript, '-Mode', 'stderr', '-Code', '42')
        $res = Run-ChildProcess -FileName $psExe -ArgList $argList -EnvOverrides @{ HUMMER_BUILDLOG_DIR = $logDir }
        if ($res.ExitCode -ne 42) { throw "expected exit 42, got $($res.ExitCode)" }
        if ($res.StdOut.Length -ne 0) { throw "expected empty stdout, got '$($res.StdOut)'" }
        $errLines = Split-Lines $res.StdErr
        if ($errLines.Count -ne 2) { throw "expected 2 stderr lines, got $($errLines.Count)" }
        if ($errLines[0] -ne 'err one') { throw "stderr line 0 changed: '$($errLines[0])'" }
        if ($errLines[1] -ne '  err two') { throw "stderr line 1 changed: '$($errLines[1])'" }

        $jsonlFile = (Get-ChildItem -LiteralPath $logDir -Filter '*.jsonl')[0].FullName
        $records = Get-Content -LiteralPath $jsonlFile | ForEach-Object { ConvertFrom-Json $_ }
        $errRecs = @($records | Where-Object { $_.kind -eq 'err' })
        if ($errRecs.Count -ne 2) { throw "expected 2 err records, got $($errRecs.Count)" }
        if ($records[-1].kind -ne 'exit' -or $records[-1].exit -ne 42) { throw "expected exit 42 record" }
    }

    Assert-Test 'mixed stdout/stderr separation and JSONL field rules' {
        $logDir = Join-Path $tempDir 'log-mixed'
        $argList = Build-PsArgs @($recPath, $helperScript, '-Mode', 'mixed', '-Code', '3')
        $res = Run-ChildProcess -FileName $psExe -ArgList $argList -EnvOverrides @{ HUMMER_BUILDLOG_DIR = $logDir }
        if ($res.ExitCode -ne 3) { throw "expected exit 3, got $($res.ExitCode)" }
        $outLines = Split-Lines $res.StdOut
        $errLines = Split-Lines $res.StdErr
        if ($outLines.Count -ne 2 -or $errLines.Count -ne 1) { throw "stream split mismatch" }

        $jsonlFile = (Get-ChildItem -LiteralPath $logDir -Filter '*.jsonl')[0].FullName
        $rawLines = Get-Content -LiteralPath $jsonlFile
        $isoJsonPattern = '"t"\s*:\s*"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z"'
        foreach ($rawLine in $rawLines) {
            if ($rawLine -notmatch $isoJsonPattern) { throw "bad timestamp format in raw JSONL: $rawLine" }
            $r = ConvertFrom-Json $rawLine
            $propNames = @($r.PSObject.Properties.Name)
            if ($r.kind -eq 'exit') {
                if ($propNames -notcontains 'exit') { throw 'exit record missing exit field' }
            } else {
                if ($propNames -contains 'exit') { throw "non-exit record ($($r.kind)) must not have exit field" }
            }
            if ($propNames -notcontains 'cmd' -or $propNames -notcontains 'line') {
                throw "record missing cmd or line"
            }
        }
    }

    Assert-Test 'email and user home paths are scrubbed in JSONL without altering stdout' {
        $logDir = Join-Path $tempDir 'log-email'
        $argList = Build-PsArgs @($recPath, $helperScript, '-Mode', 'email', '-Code', '0')
        $res = Run-ChildProcess -FileName $psExe -ArgList $argList -EnvOverrides @{ HUMMER_BUILDLOG_DIR = $logDir }
        if ($res.ExitCode -ne 0) { throw "expected exit 0, got $($res.ExitCode)" }
        $outLines = Split-Lines $res.StdOut
        if ($outLines.Count -ne 4) { throw "expected 4 stdout lines, got $($outLines.Count)" }
        if ($outLines[0] -ne 'Author: Alice <alice.dev+1@example.org>') { throw "stdout line 0 was altered: '$($outLines[0])'" }
        if ($outLines[1] -ne 'Author: Carol \u003ccarol.dev@example.net\u003e') { throw "stdout line 1 was altered: '$($outLines[1])'" }
        if ($outLines[2] -ne 'contact bob@example.com for details') { throw "stdout line 2 was altered: '$($outLines[2])'" }
        if ($outLines[3] -ne 'bin: C:\Users\JaneDoe\AppData\pwsh.exe and /home/janedoe/bin') { throw "stdout line 3 was altered: '$($outLines[3])'" }

        $jsonlFile = (Get-ChildItem -LiteralPath $logDir -Filter '*.jsonl')[0].FullName
        $rawText = Get-Content -LiteralPath $jsonlFile -Raw
        if ($rawText -match 'alice\.dev|carol\.dev|bob@example\.com|JaneDoe|janedoe') { throw 'raw email or username leaked into JSONL log' }
        $outRecs = @(Get-Content -LiteralPath $jsonlFile | ForEach-Object { ConvertFrom-Json $_ } | Where-Object { $_.kind -eq 'out' })
        if ($outRecs.Count -ne 4) { throw "expected 4 out records, got $($outRecs.Count)" }
        if ($outRecs[0].line -ne 'Author: Alice <<email>>') { throw "unexpected scrubbed line 0: $($outRecs[0].line)" }
        if ($outRecs[1].line -ne 'Author: Carol \u003cemail\u003e') { throw "unexpected scrubbed line 1: $($outRecs[1].line)" }
        if ($outRecs[2].line -ne 'contact <email> for details') { throw "unexpected scrubbed line 2: $($outRecs[2].line)" }
        if ($outRecs[3].line -ne 'bin: C:\Users\USER\AppData\pwsh.exe and /home/USER/bin') { throw "unexpected scrubbed line 3: $($outRecs[3].line)" }
    }

    Assert-Test 'post-commit script logs commit record with hash, message, files' {
        $logDir = Join-Path $tempDir 'log-commit'
        $argList = Build-PsArgs @($postCommitPath)
        $res = Run-ChildProcess -FileName $psExe -ArgList $argList -EnvOverrides @{ HUMMER_BUILDLOG_DIR = $logDir }
        if ($res.ExitCode -ne 0) { throw "post-commit exited $($res.ExitCode): $($res.StdErr)" }

        $jsonlFile = (Get-ChildItem -LiteralPath $logDir -Filter '*.jsonl')[0].FullName
        $rec = ConvertFrom-Json (Get-Content -LiteralPath $jsonlFile -Raw).Trim()
        if ($rec.kind -ne 'commit') { throw "expected kind=commit, got $($rec.kind)" }
        if ($rec.hash.Length -ne 40) { throw "expected 40-char hash, got $($rec.hash)" }
        if ([string]::IsNullOrWhiteSpace($rec.message)) { throw 'commit message empty' }
        if (@($rec.files).Count -lt 1) { throw 'commit files empty' }
        if (@($rec.PSObject.Properties.Name) -contains 'exit') { throw 'commit record must not have exit field' }
    }

    Assert-Test 'tools scripts are strictly 7-bit ASCII' {
        $psFiles = Get-ChildItem -LiteralPath (Join-Path $repoRoot 'tools') -Recurse -Filter '*.ps1'
        foreach ($f in $psFiles) {
            $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
            $bad = ($bytes | Where-Object { $_ -gt 127 }).Count
            if ($bad -gt 0) { throw "$($f.Name) contains $bad non-ASCII bytes" }
        }
    }
} finally {
    if (Test-Path -LiteralPath $tempDir) {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Write-Output "summary ..... $passed passed, $failed failed"
if ($failed -gt 0) { exit 3 }
exit 0
