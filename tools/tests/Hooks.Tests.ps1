# tools/tests/Hooks.Tests.ps1
# Offline stdin/stdout contract tests for .agents/hooks.json and tools/hooks/*.ps1.
# Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$repoRoot = (Resolve-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$hooksDir = Join-Path (Join-Path $repoRoot 'tools') 'hooks'
$agentsDir = Join-Path $repoRoot '.agents'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

$isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
$currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$psExe = if ($currentExe -match '(?i)pwsh|powershell') {
    $currentExe
} elseif ($isUnix -or $PSVersionTable.PSEdition -eq 'Core') {
    'pwsh'
} else {
    'powershell.exe'
}

function Invoke-HookWithStdin {
    param(
        [string]$ScriptPath,
        [string]$StdinJson,
        [hashtable]$EnvOverrides = @{}
    )
    $argList = if ($isUnix) {
        @('-NoProfile', '-File', $ScriptPath)
    } else {
        @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ScriptPath)
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    if ($psi.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
        foreach ($a in $argList) { [void]$psi.ArgumentList.Add($a) }
    } else {
        $escaped = $argList | ForEach-Object {
            if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ }
        }
        $psi.Arguments = ($escaped -join ' ')
    }
    $psi.WorkingDirectory = $agentsDir
    $psi.UseShellExecute = $false
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    foreach ($k in $EnvOverrides.Keys) {
        $psi.EnvironmentVariables[$k] = [string]$EnvOverrides[$k]
    }

    $p = New-Object System.Diagnostics.Process
    $p.StartInfo = $psi
    [void]$p.Start()
    $p.StandardInput.Write($StdinJson)
    $p.StandardInput.Close()
    $outText = $p.StandardOutput.ReadToEnd()
    $errText = $p.StandardError.ReadToEnd()
    $p.WaitForExit()
    $code = $p.ExitCode
    $p.Dispose()
    return [pscustomobject]@{
        StdOut   = $outText.Trim()
        StdErr   = $errText.Trim()
        ExitCode = $code
    }
}

Test-Case 'hooks.json matches Antigravity PostToolUse, PreToolUse, and Stop schema' {
    $hooksJsonPath = Join-Path $agentsDir 'hooks.json'
    Assert-True (Test-Path -LiteralPath $hooksJsonPath)
    $obj = ConvertFrom-Json (Get-Content -LiteralPath $hooksJsonPath -Raw)
    Assert-Equal 'edit_file|write_file' $obj.'ps1-lint'.PostToolUse[0].matcher
    Assert-Equal 'command' $obj.'ps1-lint'.PostToolUse[0].hooks[0].type
    Assert-Equal 'run_command' $obj.'guard-git-push'.PreToolUse[0].matcher
    Assert-Equal 'command' $obj.'stop-tests'.Stop[0].type
}

Test-Case 'post-edit-lint returns {} on clean .ps1 and overwriteResult on non-ASCII .ps1' {
    $hook = Join-Path $hooksDir 'post-edit-lint.ps1'
    $cleanTarget = Join-Path $sharedDir 'TangoShell.ps1'
    $cleanPayload = ConvertTo-Json -InputObject ([ordered]@{
        hookEventName = 'PostToolUse'
        toolCall = [ordered]@{ name = 'edit_file'; args = [ordered]@{ Path = $cleanTarget } }
    }) -Compress -Depth 6
    $resClean = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $cleanPayload
    Assert-Equal 0 $resClean.ExitCode
    Assert-Equal '{}' $resClean.StdOut

    $tmpBad = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-hook-bad-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    try {
        [System.IO.File]::WriteAllBytes($tmpBad, [byte[]]@(35, 32, 0xE2, 0x96, 0xB8, 10))
        $badPayload = ConvertTo-Json -InputObject ([ordered]@{
            hookEventName = 'PostToolUse'
            toolCall = [ordered]@{ name = 'write_file'; args = [ordered]@{ Path = $tmpBad } }
        }) -Compress -Depth 6
        $resBad = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $badPayload
        Assert-Equal 0 $resBad.ExitCode
        $parsed = ConvertFrom-Json $resBad.StdOut
        Assert-Match $parsed.overwriteResult 'non-ascii:'
    } finally {
        if (Test-Path -LiteralPath $tmpBad) { Remove-Item -LiteralPath $tmpBad -Force -ErrorAction SilentlyContinue }
    }
}

Test-Case 'guard-git-push returns force_ask on git push (including via rec.ps1) and allow otherwise' {
    $hook = Join-Path $hooksDir 'guard-git-push.ps1'

    foreach ($pushCmd in @('git push origin main', '& c:\hummer\tools\rec.ps1 git -C c:\hummer push -u origin main', 'git -c core.autocrlf=false push')) {
        $payload = ConvertTo-Json -InputObject ([ordered]@{
            hookEventName = 'PreToolUse'
            toolCall = [ordered]@{ name = 'run_command'; args = [ordered]@{ CommandLine = $pushCmd } }
        }) -Compress -Depth 6
        $res = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $payload
        Assert-Equal 0 $res.ExitCode
        $out = ConvertFrom-Json $res.StdOut
        Assert-Equal 'force_ask' $out.decision "expected force_ask for: $pushCmd"
    }

    foreach ($safeCmd in @('git status', 'git commit -m "document git push hook"', 'run-tests.ps1')) {
        $payload = ConvertTo-Json -InputObject ([ordered]@{
            hookEventName = 'PreToolUse'
            toolCall = [ordered]@{ name = 'run_command'; args = [ordered]@{ CommandLine = $safeCmd } }
        }) -Compress -Depth 6
        $res = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $payload
        Assert-Equal 0 $res.ExitCode
        $out = ConvertFrom-Json $res.StdOut
        Assert-Equal 'allow' $out.decision "expected allow for: $safeCmd"
    }
}

Test-Case 'stop-tests blocks stop on failing suite and allows stop on pass, cancel, or loop cap' {
    $hook = Join-Path $hooksDir 'stop-tests.ps1'
    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-stop-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmpDir | Out-Null
    try {
        $passScript = Join-Path $tmpDir 'pass.ps1'
        $failScript = Join-Path $tmpDir 'fail.ps1'
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($passScript, "Write-Output 'all ok'`nexit 0`n", $utf8)
        [System.IO.File]::WriteAllText($failScript, "Write-Output 'suite failed'`nexit 3`n", $utf8)

        $normalStop = '{"hookEventName":"Stop","executionNum":0,"terminationReason":"NO_TOOL_CALL","fullyIdle":true,"continuationActive":false}'

        $resPass = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $normalStop -EnvOverrides @{ HUMMER_STOP_TEST_SCRIPT = $passScript }
        Assert-Equal 0 $resPass.ExitCode
        Assert-Equal 'stop' (ConvertFrom-Json $resPass.StdOut).decision

        $resFail = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $normalStop -EnvOverrides @{ HUMMER_STOP_TEST_SCRIPT = $failScript }
        Assert-Equal 0 $resFail.ExitCode
        $failOut = ConvertFrom-Json $resFail.StdOut
        Assert-Equal 'continue' $failOut.decision
        Assert-Match $failOut.reason 'exit 3'

        $canceledStop = '{"hookEventName":"Stop","executionNum":0,"terminationReason":"USER_CANCELED","fullyIdle":true,"continuationActive":false}'
        $resCancel = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $canceledStop -EnvOverrides @{ HUMMER_STOP_TEST_SCRIPT = $failScript }
        Assert-Equal 'stop' (ConvertFrom-Json $resCancel.StdOut).decision

        $loopStop = '{"hookEventName":"Stop","executionNum":2,"terminationReason":"NO_TOOL_CALL","fullyIdle":true,"continuationActive":true}'
        $resLoop = Invoke-HookWithStdin -ScriptPath $hook -StdinJson $loopStop -EnvOverrides @{ HUMMER_STOP_TEST_SCRIPT = $failScript }
        Assert-Equal 'stop' (ConvertFrom-Json $resLoop.StdOut).decision
    } finally {
        if (Test-Path -LiteralPath $tmpDir) { Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
