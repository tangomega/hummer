# run-tests.ps1
# Top-level offline test and lint runner for hummer.
# Works in Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux). Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$sharedDir = Join-Path $repoRoot 'shared'
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')

Set-TangoConsoleUtf8

$isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
$psExe = if ($isUnix -or $PSVersionTable.PSEdition -eq 'Core') { 'pwsh' } else { 'powershell.exe' }

function Format-RunnerArg {
    param([string]$Arg)
    if ($null -eq $Arg -or $Arg.Length -eq 0) { return '""' }
    if ($Arg -notmatch '[\s"]') { return $Arg }
    return '"' + ($Arg -replace '"', '\"') + '"'
}

$suites = New-Object System.Collections.Generic.List[string]
foreach ($dir in (Get-ChildItem -LiteralPath $repoRoot -Directory | Sort-Object Name)) {
    $testsSub = Join-Path $dir.FullName 'tests'
    if (Test-Path -LiteralPath $testsSub) {
        foreach ($tf in (Get-ChildItem -LiteralPath $testsSub -Filter '*.Tests.ps1' | Sort-Object Name)) {
            $suites.Add($tf.FullName)
        }
    }
}

$totalFailed = 0
$suitesRun = 0

foreach ($suite in $suites) {
    $rel = $suite.Substring($repoRoot.Length).TrimStart([char]92, [char]47)
    Write-Output "suite ..... $rel"

    $argList = if ($isUnix) {
        @('-NoProfile', '-File', $suite)
    } else {
        @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $suite)
    }

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    if ($psi.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
        foreach ($a in $argList) { [void]$psi.ArgumentList.Add($a) }
    } else {
        $psi.Arguments = (($argList | ForEach-Object { Format-RunnerArg $_ }) -join ' ')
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

    if (-not [string]::IsNullOrEmpty($outText)) {
        foreach ($ln in (($outText -replace "`r`n", "`n").TrimEnd("`n") -split "`n")) {
            Write-Output "  $ln"
        }
    }
    if (-not [string]::IsNullOrEmpty($errText)) {
        foreach ($ln in (($errText -replace "`r`n", "`n").TrimEnd("`n") -split "`n")) {
            [Console]::Error.WriteLine("  $ln")
        }
    }
    $suitesRun++
    if ($code -ne 0) {
        $totalFailed++
        Write-Output "$rel ..... [FAIL]"
    } else {
        Write-Output "$rel ..... [ OK ]"
    }
}

$lintPaths = New-Object System.Collections.Generic.List[string]
foreach ($candidate in @('tools', 'shared', '01-when', 'run-tests.ps1')) {
    $full = Join-Path $repoRoot $candidate
    if (Test-Path -LiteralPath $full) {
        $lintPaths.Add($full)
    }
}

$sourceIssues = Test-TangoSourceAscii -Path ($lintPaths.ToArray())
if ($sourceIssues.Count -gt 0) {
    $totalFailed++
    Write-Output 'repo source lint ..... [FAIL]'
    foreach ($issue in $sourceIssues) {
        Write-Output "  why ..... $issue"
    }
} else {
    Write-Output 'repo source lint ..... [ OK ]'
}

Write-Output "all suites ..... $suitesRun run, $totalFailed failed"
if ($totalFailed -gt 0) { exit 3 }
exit 0
