# run-tests.ps1
# Top-level offline test and lint runner for hummer.
# Runs every suite under all available PowerShell engines (Windows PowerShell 5.1 and pwsh 7).
# Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$repoRoot = $PSScriptRoot
$sharedDir = Join-Path $repoRoot 'shared'
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')

Set-TangoConsoleUtf8

$isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)

function Format-RunnerArg {
    param([string]$Arg)
    if ($null -eq $Arg -or $Arg.Length -eq 0) { return '""' }
    if ($Arg -notmatch '[\s"]') { return $Arg }
    return '"' + ($Arg -replace '"', '\"') + '"'
}

function Get-AvailableEngines {
    <# Discovers available PowerShell engines (winps-5.1 and/or pwsh-7). #>
    $list = New-Object System.Collections.Generic.List[object]

    if (-not $isUnix) {
        $winPs = Get-Command 'powershell.exe' -ErrorAction SilentlyContinue
        if ($null -ne $winPs) {
            $list.Add([ordered]@{ label = 'winps-5.1'; exe = $winPs.Source; bypass = $true })
        }
    }

    $pwshPath = $null
    if (-not $isUnix) {
        $stdPwsh = Join-Path (Join-Path (Join-Path $env:ProgramFiles 'PowerShell') '7') 'pwsh.exe'
        if (Test-Path -LiteralPath $stdPwsh) {
            $pwshPath = $stdPwsh
        }
    }
    if ([string]::IsNullOrWhiteSpace($pwshPath)) {
        $pwshCmd = Get-Command 'pwsh' -ErrorAction SilentlyContinue
        if ($null -ne $pwshCmd) {
            $pwshPath = $pwshCmd.Source
        }
    }
    if (-not [string]::IsNullOrWhiteSpace($pwshPath)) {
        $list.Add([ordered]@{ label = 'pwsh-7'; exe = $pwshPath; bypass = (-not $isUnix) })
    }

    return $list.ToArray()
}

function Test-EngineLaunch {
    <# Probes whether an engine binary can actually start and run a trivial exit-0 command. #>
    param([Parameter(Mandatory = $true)]$Engine)
    $argList = if ($Engine.bypass) {
        @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', 'exit 0')
    } else {
        @('-NoProfile', '-Command', 'exit 0')
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Engine.exe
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
    try {
        [void]$proc.Start()
        [void]$proc.StandardOutput.ReadToEnd()
        $errTxt = $proc.StandardError.ReadToEnd()
        $proc.WaitForExit()
        $code = $proc.ExitCode
        if ($code -ne 0) {
            $reason = if ([string]::IsNullOrWhiteSpace($errTxt)) { "exit code $code" } else { ($errTxt -replace '\r?\n', ' ').Trim() }
            return [ordered]@{ ok = $false; reason = $reason }
        }
        return [ordered]@{ ok = $true; reason = '' }
    } catch {
        $msg = ($_.Exception.Message -replace '\r?\n', ' ').Trim()
        if ([string]::IsNullOrWhiteSpace($msg)) { $msg = 'process failed to start' }
        return [ordered]@{ ok = $false; reason = $msg }
    } finally {
        $proc.Dispose()
    }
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

$engines = Get-AvailableEngines
if ($engines.Count -eq 0) {
    Write-Output 'engines ..... none found [FAIL]'
    exit 3
}

$totalFailed = 0
$totalWarned = 0
$totalRuns = 0

foreach ($eng in $engines) {
    Write-Output "engine ..... $($eng.label) ($($eng.exe))"
    $launch = Test-EngineLaunch -Engine $eng
    if (-not $launch.ok) {
        $totalWarned++
        $engName = if ($eng.label -eq 'pwsh-7') { 'pwsh 7' } else { $eng.label }
        Write-Output "engine [$($eng.label)] ..... -- ($engName could not start: $($launch.reason)) [WARN]"
        continue
    }
    foreach ($suite in $suites) {
        $rel = $suite.Substring($repoRoot.Length).TrimStart([char]92, [char]47)
        Write-Output "suite [$($eng.label)] ..... $rel"

        $argList = if ($eng.bypass) {
            @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $suite)
        } else {
            @('-NoProfile', '-File', $suite)
        }

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $eng.exe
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
        $totalRuns++
        if ($code -ne 0) {
            $totalFailed++
            Write-Output "$rel [$($eng.label)] ..... [FAIL]"
        } else {
            Write-Output "$rel [$($eng.label)] ..... [ OK ]"
        }
    }
}

$lintPaths = New-Object System.Collections.Generic.List[string]
foreach ($candidate in @('tools', 'shared', '01-fraction-clock', 'run-tests.ps1')) {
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

Write-Output "all suites ..... $totalRuns runs across $($engines.Count) engine(s), $totalFailed failed, $totalWarned warned"
if ($totalFailed -gt 0) { exit 3 }
if ($totalWarned -gt 0) { exit 1 }
exit 0
