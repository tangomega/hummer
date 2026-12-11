# tools/hooks/stop-tests.ps1
# Antigravity Stop hook: runs run-tests.ps1 and asks the agent to continue if any test fails.
# Works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux). Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

try {
    $raw = [Console]::In.ReadToEnd()
    if (-not [string]::IsNullOrWhiteSpace($raw)) {
        $payload = ConvertFrom-Json $raw
        if ($null -ne $payload.terminationReason -and [string]$payload.terminationReason -ne '' -and [string]$payload.terminationReason -ne 'NO_TOOL_CALL') {
            Write-Output '{"decision":"stop"}'
            exit 0
        }
        if ($null -ne $payload.fullyIdle -and -not [bool]$payload.fullyIdle) {
            Write-Output '{"decision":"stop"}'
            exit 0
        }
        if ($null -ne $payload.continuationActive -and [bool]$payload.continuationActive) {
            $execNum = if ($null -ne $payload.executionNum) { [int]$payload.executionNum } else { 0 }
            if ($execNum -ge 2) {
                Write-Output '{"decision":"stop"}'
                exit 0
            }
        }
    }

    $repoRoot = (Resolve-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') '..')).Path
    $testScript = if ($env:HUMMER_STOP_TEST_SCRIPT) { $env:HUMMER_STOP_TEST_SCRIPT } else { Join-Path $repoRoot 'run-tests.ps1' }
    if (-not (Test-Path -LiteralPath $testScript)) {
        Write-Output '{"decision":"stop"}'
        exit 0
    }

    $isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psExe = if ($currentExe -match '(?i)pwsh|powershell') {
        $currentExe
    } elseif ($isUnix -or $PSVersionTable.PSEdition -eq 'Core') {
        'pwsh'
    } else {
        'powershell.exe'
    }

    $argList = if ($isUnix) {
        @('-NoProfile', '-File', $testScript)
    } else {
        @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $testScript)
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
    $psi.WorkingDirectory = $repoRoot
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $outText = $proc.StandardOutput.ReadToEnd()
    $errText = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    $code = $proc.ExitCode
    $proc.Dispose()

    if ($code -eq 0) {
        Write-Output '{"decision":"stop"}'
        exit 0
    }

    $combined = (($outText + "`n" + $errText) -replace "`r`n", "`n") -split "`n" | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $tail = @($combined | Select-Object -Last 4) -join ' | '
    if ($tail.Length -gt 240) { $tail = $tail.Substring(0, 240) }
    $reason = "run-tests.ps1 failed (exit $code): $tail. Fix failing tests before finishing."
    Write-Output (ConvertTo-Json -InputObject ([ordered]@{ decision = 'continue'; reason = $reason }) -Compress)
} catch {
    Write-Output '{"decision":"stop"}'
}
exit 0
