<#
Script: 01-fraction-clock/tests/FractionClockV2.Tests.ps1
What it does:
  Offline unit and integration tests for 01-fraction-clock v2 screens (Home, How We Know,
  Opinions Taken Off, The Ladder stub, Fix-it), 1-2-5 ruler maths, v2 JSON schema, VERSION
  consistency, logo drop pacing, and v1 -Detail backward compatibility.
Inputs:
  Sanitized offline fixtures in 01-fraction-clock/tests/fixtures/ and synthetic probe bundles.
  Never reads live system clock, live OS state, or the internet.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Offsets and uncertainties in ms or s; ruler positions in terminal columns; durations in ms.
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixturesDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'fraction-clock.ps1')

Reset-TestSuite

function New-V2TestProbe {
    <#
    What it does:
      Constructs a synthetic SNTP probe result hashtable for offline screen tests.
    Inputs:
      HostName, IpAddress, Status, Reason, Stratum, RefId, OffsetMs (ms), DelayMs (ms),
      UncToUtcMs (ms), ObservedAtUtc [DateTime].
    Outputs:
      Ordered SNTP probe hashtable populated with canonical Build-SntpProbeReadings entries.
    Units:
      Offsets, delays, and uncertainties in milliseconds (ms); stratum dimensionless (1..15).
    #>
    param(
        [string]$HostName = 'time.nist.gov',
        [string]$IpAddress = '132.163.96.3',
        [string]$Status = 'ok',
        [string]$Reason = '',
        [int]$Stratum = 1,
        [string]$RefId = 'NIST',
        [double]$OffsetMs = 360.0,
        [double]$DelayMs = 38.0,
        [double]$UncToUtcMs = 20.0,
        [DateTime]$ObservedAtUtc = (Parse-DiaryUtcTime '2026-12-11T19:19:19Z')
    )

    if ($Status -eq 'ok') {
        $leapCode = 0
        $leapText = '0 (no warning)'
        $effectiveStratum = $Stratum
        $effectiveRefId = $RefId
        $refIdKind = 'primary-ascii'
    } else {
        $leapCode = $null
        $leapText = $null
        $effectiveStratum = $null
        $effectiveRefId = $null
        $refIdKind = $null
    }

    $probeResult = [ordered]@{
        host             = $HostName
        ip               = $IpAddress
        port             = 123
        status           = $Status
        reason           = $Reason
        leapCode         = $leapCode
        leapText         = $leapText
        stratum          = $effectiveStratum
        refId            = $effectiveRefId
        refIdKind        = $refIdKind
        isKod            = $false
        kissCode         = $null
        precision        = -20
        rootDelayMs      = 0.24
        rootDispersionMs = 0.49
        offsetMs         = $OffsetMs
        delayMs          = $DelayMs
        delayQuantumMs   = 0.001
        uncToServerMs    = $DelayMs / 2.0
        uncToUtcMs       = $UncToUtcMs
        observedAtUtc    = $ObservedAtUtc
        readings         = @()
    }
    $probeResult.readings = Build-SntpProbeReadings -ProbeResult $probeResult
    return $probeResult
}

function New-V2TestBundle {
    <#
    What it does:
      Builds offline HostClock, W32Time, and SyncDiary collector snapshots from fixtures.
    Inputs:
      SyncedW32 [bool] - select synced vs CMOS w32tm fixtures.
      EmptyDiary [bool] - select empty vs captured 90-day event-log fixture.
      OnWindows [bool] - simulate Windows vs Linux host.
      NowUtc [DateTime] - deterministic UTC observation timestamp.
    Outputs:
      Ordered hashtable containing hostClk, w32, diary, and nowUtc.
    Units:
      Clock ticks in 100-ns units; Stopwatch frequency in Hz; timezone offset in hours.
    #>
    param(
        [bool]$SyncedW32 = $false,
        [bool]$EmptyDiary = $false,
        [bool]$OnWindows = $true,
        [DateTime]$NowUtc = (Parse-DiaryUtcTime '2026-12-11T19:19:19Z')
    )

    $bootUtc = $NowUtc.AddHours(-3)
    $customTimeZone = [TimeZoneInfo]::CreateCustomTimeZone('TestCST', [TimeSpan]::FromHours(-6), 'TestCST', 'TestCST')
    if ($SyncedW32) {
        $syncReason = 'whole-second display'
    } else {
        $syncReason = 'no recent sync'
    }

    $hostClockResult = Build-HostClockReadings `
        -NowUtc $NowUtc `
        -TimeZone $customTimeZone `
        -OnWindows $OnWindows `
        -TickIncrement100Ns 156250 `
        -TickAdjustment100Ns 156250 `
        -TickAdjustmentDisabled $true `
        -StopwatchFrequencyHz 10000000 `
        -StopwatchIsHighResolution $true `
        -LastBootUtc $bootUtc `
        -ProcUptimeText '10800.00 20000.00' `
        -SyncUncertaintyReason $syncReason

    if (-not $OnWindows) {
        $w32TimeResult = Build-W32TimeReadings -OnWindows $false -ObservedAtUtc $NowUtc
        $syncDiaryResult = Build-SyncDiaryReadings -NowUtc $NowUtc -OnWindows $false
    } else {
        if ($SyncedW32) {
            $statusLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-status-synced.txt')
            $sourceLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-source-ok.txt')
            $peersLines = @()
        } else {
            $statusLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-status-cmos.txt')
            $sourceLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-source-denied.txt')
            $peersLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-peers-pending.txt')
        }
        $w32TimeResult = Build-W32TimeReadings `
            -OnWindows $true `
            -ServiceStatus 'Running' `
            -ServiceStartType 'Automatic' `
            -RegistryType 'NTP' `
            -RegistryNtpServer 'time.windows.com,0x9' `
            -StatusLines $statusLines `
            -SourceLines $sourceLines `
            -PeersLines $peersLines `
            -ObservedAtUtc $NowUtc

        if ($EmptyDiary) {
            $syncDiaryResult = Build-SyncDiaryReadings -Events @() -NowUtc $NowUtc -OnWindows $true
        } else {
            $diaryJson = Get-Content -LiteralPath (Join-Path $fixturesDir 'sync-diary-90d.json') -Raw | ConvertFrom-Json
            $syncDiaryResult = Build-SyncDiaryReadings -Events $diaryJson.events -NowUtc $NowUtc -OnWindows $true
        }
    }

    return [ordered]@{
        hostClk = $hostClockResult
        w32     = $w32TimeResult
        diary   = $syncDiaryResult
        nowUtc  = $NowUtc
    }
}

Test-Case 'Ruler maths scales 1-2-5, places slow left / fast right, handles zero collision and offline --' {
    # 0.36 + 0.02 = 0.38 s; 0.38 / 0.80 = 0.475 s -> smallest 1-2-5 decade >= 0.475 s is 0.5 s.
    Assert-Equal 0.5 (Select-FractionClockRulerHalfSpan -OffsetSec 0.36 -UncertaintySec 0.02)
    Assert-Equal 0.05 (Select-FractionClockRulerHalfSpan -OffsetSec 0.005 -UncertaintySec 0.01)
    Assert-Equal 2000.0 (Select-FractionClockRulerHalfSpan -OffsetSec 1000.0 -UncertaintySec 1.0)

    $slowRuler = Build-FractionClockRuler -OffsetSec 0.36 -UncertaintySec 0.02 -RulerWidth 51
    Assert-True $slowRuler.hasReading
    Assert-Equal 25 $slowRuler.centerCol
    Assert-Equal 7 $slowRuler.laptopCol
    Assert-Equal 6 $slowRuler.barStartCol
    Assert-Equal 8 $slowRuler.barEndCol
    Assert-Equal 3 $slowRuler.lines.Count

    $fastRuler = Build-FractionClockRuler -OffsetSec -0.25 -UncertaintySec 0.02 -RulerWidth 51
    Assert-Equal 0.5 $fastRuler.halfSpanSec
    Assert-True ($fastRuler.laptopCol -gt $fastRuler.centerCol) 'fast clock sits right of true time'

    $zeroRuler = Build-FractionClockRuler -OffsetSec 0.0 -UncertaintySec 0.01 -RulerWidth 51
    Assert-Equal 25 $zeroRuler.laptopCol
    Assert-Equal 4 $zeroRuler.lines.Count 'colliding you and true time labels split cleanly to two lines'

    $offlineRuler = Build-FractionClockRuler -OffsetSec $null -UncertaintySec $null -RulerWidth 51 -OfflineReason 'offline'
    Assert-False $offlineRuler.hasReading
    Assert-Equal $null $offlineRuler.laptopCol
    $offlineTextLines = New-Object System.Collections.Generic.List[string]
    foreach ($rulerLine in $offlineRuler.lines) {
        $offlineTextLines.Add((Format-TangoScreenLine -Line $rulerLine -Width 100))
    }
    $offlineRulerText = ($offlineTextLines.ToArray()) -join "`n"
    # Clarity pass: offline the ruler is replaced by one line instead of an empty scale.
    Assert-Match $offlineRulerText 'nothing to plot \(offline\)'
    Assert-NotMatch $offlineRulerText '\byou\b'
}

Test-Case 'Home screen -Plain renders answer, ruler, sync line, footer and passes width 100 TangoLint' {
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $testBundle = New-V2TestBundle -SyncedW32 $false -EmptyDiary $false
    $primaryProbe = New-V2TestProbe -OffsetMs 360.0 -UncToUtcMs 20.0 -DelayMs 38.0 -ObservedAtUtc $testBundle.nowUtc
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc
    $homeScreen = Build-FractionClockHomeScreen -V2Data $v2Report
    $renderedLines = Render-TangoScreen -Screen $homeScreen -Width 100 -Plain
    $joinedOutput = $renderedLines -join "`n"

    Assert-Match $joinedOutput 'what you are looking at:'
    Assert-Match $joinedOutput ("your laptop is 0\.36 s slow " + [regex]::Escape($plusMinusGlyph) + " 0\.02 s  M")
    Assert-Match $joinedOutput 'you'
    Assert-Match $joinedOutput 'true time'
    Assert-Match $joinedOutput 'set 2026-12-10T22:53:05Z \(diary id 35; w32tm unspecified\) - running on its own crystal since'
    Assert-Match $joinedOutput 'enter how we know   f fix it   \? why   q done'

    $lintViolations = Test-TangoOutputLint -Lines $renderedLines -Width 100 -Plain
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')
}

Test-Case 'How We Know screen -Plain renders full clock chain and checks cleanly' {
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $primaryProbe = New-V2TestProbe -HostName 'time.nist.gov' -Stratum 1 -RefId 'NIST' -OffsetMs 360.0 -DelayMs 37.92 -UncToUtcMs 20.0 -ObservedAtUtc $testBundle.nowUtc
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc
    $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width 100
    $renderedLines = Render-TangoScreen -Screen $knowScreen -Width 100 -Plain
    $joinedOutput = $renderedLines -join "`n"

    Assert-Match $joinedOutput 'this laptop'
    Assert-Match $joinedOutput ("time\.nist\.gov \(stratum 1, rtt 38 ms, " + [regex]::Escape($plusMinusGlyph) + " 20 ms\)")
    Assert-Match $joinedOutput 'UTC\(NIST\)'
    Assert-Match $joinedOutput 'about 450 clocks in about 80 labs, computed near Paris a month later'
    Assert-Match $joinedOutput 'work login \(Kerberos\)'
    Assert-Match $joinedOutput 'w32time sync'
    Assert-Match $joinedOutput '\[ OK \]'
    Assert-Match $joinedOutput 'enter opinions taken off   b back   \? why   q done'

    # Confirm fractional delayMs (38.4110 ms) rounds cleanly to whole milliseconds (38 ms).
    $fractionalProbe = New-V2TestProbe -HostName 'time.nist.gov' -Stratum 1 -RefId 'NIST' -OffsetMs 120.0 -DelayMs 38.4110 -UncToUtcMs 20.0 -ObservedAtUtc $testBundle.nowUtc
    $v2Fractional = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult ([ordered]@{ probes = @($fractionalProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }) `
        -GeneratedAtUtc $testBundle.nowUtc
    $knowFractionalText = (Render-TangoScreen -Screen (Build-FractionClockHowWeKnowScreen -V2Data $v2Fractional -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $knowFractionalText ("time\.nist\.gov \(stratum 1, rtt 38 ms, " + [regex]::Escape($plusMinusGlyph) + " 20 ms\)")

    $lintViolations = Test-TangoOutputLint -Lines $renderedLines -Width 100 -Plain
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')
}

Test-Case 'Stratum > 1 chain stopping early degrades primary reference to -- instead of claiming UTC(NIST)' {
    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $stratum2Probe = New-V2TestProbe -HostName 'pool.ntp.org' -Stratum 2 -RefId '10.0.0.1' -OffsetMs 350.0 -DelayMs 30.0 -UncToUtcMs 45.0 -ObservedAtUtc $testBundle.nowUtc
    $stoppedChain = [ordered]@{
        startHost     = 'pool.ntp.org'
        hops          = @($stratum2Probe)
        stopReason    = 'upstream refid 10.0.0.1 is private; hidden upstream'
        reachedTop    = $false
        observedAtUtc = $testBundle.nowUtc
    }
    $sntpResult = [ordered]@{ probes = @($stratum2Probe); chains = @($stoppedChain); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc
    $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width 100
    $joinedOutput = (Render-TangoScreen -Screen $knowScreen -Width 100 -Plain) -join "`n"

    Assert-NotMatch $joinedOutput 'UTC\(NIST\)'
    Assert-Match $joinedOutput 'primary reference'
    Assert-Match $joinedOutput '-- \(upstream refid 10\.0\.0\.1 is private; hidden upstream\)'
    $knowSection = $v2Report.sections | Where-Object { $_.id -eq 'how-we-know' }
    $referenceReading = $knowSection.readings | Where-Object { $_.key -eq 'reference' }
    Assert-Equal $null $referenceReading.value
    Assert-Match $referenceReading.reason 'private'
}

Test-Case 'Offline How We Know names no specific lab (no UTC(NIST) claim without a server answer)' {
    $testBundle = New-V2TestBundle -SyncedW32 $false -EmptyDiary $true
    $offlineSntp = Build-FractionClockOfflineSntpResult -NowUtc $testBundle.nowUtc
    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $offlineSntp `
        -Offline `
        -GeneratedAtUtc $testBundle.nowUtc
    $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width 100
    $joinedOutput = (Render-TangoScreen -Screen $knowScreen -Width 100 -Plain) -join "`n"

    # No server answered, so which national lab sits upstream is unknown.
    Assert-NotMatch $joinedOutput 'UTC\(NIST\)'
    Assert-Match $joinedOutput "a lab's UTC\(k\) . not reached"
}

Test-Case 'Fix-it screen explains w32tm /resync needs admin and never modifies state' {
    $testBundle = New-V2TestBundle -SyncedW32 $false -EmptyDiary $true
    $offlineSntp = Build-FractionClockOfflineSntpResult -NowUtc $testBundle.nowUtc
    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $offlineSntp `
        -Offline `
        -GeneratedAtUtc $testBundle.nowUtc
    $fixScreen = Build-FractionClockFixScreen -V2Data $v2Report
    $renderedLines = Render-TangoScreen -Screen $fixScreen -Width 100 -Plain
    $joinedOutput = $renderedLines -join "`n"

    Assert-Match $joinedOutput 'read-only'
    Assert-Match $joinedOutput 'w32tm /resync requires an administrator terminal'
    Assert-Match $joinedOutput 'ask before running'
    $lintViolations = Test-TangoOutputLint -Lines $renderedLines -Width 100 -Plain
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')
}

Test-Case 'v2 -Json schema passes TangoLint, contains home/howWeKnow/ruler, and round-trips' {
    $testBundle = New-V2TestBundle -SyncedW32 $false -EmptyDiary $false
    $primaryProbe = New-V2TestProbe -OffsetMs 360.0 -UncToUtcMs 20.0 -ObservedAtUtc $testBundle.nowUtc
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc
    $lintViolations = Test-TangoOutputLint -Report $v2Report
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')

    $jsonText = ConvertTo-Json -InputObject $v2Report -Depth 10
    $roundTripped = $jsonText | ConvertFrom-Json
    Assert-Equal '01-fraction-clock' $roundTripped.instrument
    Assert-Equal 'fraction clock' $roundTripped.app
    Assert-Equal 2 ([int]$roundTripped.schemaVersion)
    Assert-Equal 'hummer-warn-1' $roundTripped.exitRule
    Assert-Equal 1 ([int]$roundTripped.exitCode)
    Assert-Equal 'slow' $roundTripped.home.direction
    Assert-Equal 'time.nist.gov' $roundTripped.home.primaryHost
    Assert-Equal 51 ([int]$roundTripped.home.ruler.width)
    Assert-Equal 4 ($roundTripped.howWeKnow.hops.Count)
    Assert-Equal 2 ($roundTripped.checks.Count)
}

Test-Case 'CLI offline -Plain renders v2 screens and -Detail preserves v1 full readout' {
    $isUnixHost = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($currentExePath -match '(?i)pwsh|powershell') {
        $powerShellExe = $currentExePath
    } elseif ($isUnixHost) {
        $powerShellExe = 'pwsh'
    } else {
        $powerShellExe = 'powershell.exe'
    }
    $appScriptPath = Join-Path $appDir 'fraction-clock.ps1'

    $invokeCliSubprocess = {
        param([string[]]$ExtraArgs)
        if ($isUnixHost) {
            $argList = @('-NoProfile', '-File', $appScriptPath) + $ExtraArgs
        } else {
            $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScriptPath) + $ExtraArgs
        }
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $powerShellExe
        if ($startInfo.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
            foreach ($argItem in $argList) {
                [void]$startInfo.ArgumentList.Add($argItem)
            }
        } else {
            $startInfo.Arguments = ($argList -join ' ')
        }
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.CreateNoWindow = $true

        $childProcess = New-Object System.Diagnostics.Process
        $childProcess.StartInfo = $startInfo
        [void]$childProcess.Start()
        $stdoutText = $childProcess.StandardOutput.ReadToEnd()
        $childProcess.WaitForExit()
        $childExitCode = $childProcess.ExitCode
        $childProcess.Dispose()
        return [ordered]@{ out = $stdoutText; code = $childExitCode }
    }

    $v2CliResult = & $invokeCliSubprocess @('-Offline', '-Plain')
    Assert-True (@(1, 3) -contains $v2CliResult.code) "offline exit code should be 1 or 3, got $($v2CliResult.code)"
    Assert-Match $v2CliResult.out 'what you are looking at:'
    Assert-Match $v2CliResult.out 'about 450 clocks in about 80 labs'
    Assert-Match $v2CliResult.out 'opinions taken off'
    Assert-Match $v2CliResult.out 'one instant, with each human or earthly convention removed in turn'

    $descentOnlyResult = & $invokeCliSubprocess @('-Offline', '-Plain', '-Screen', 'descent')
    Assert-Equal $v2CliResult.code $descentOnlyResult.code
    Assert-Match $descentOnlyResult.out 'opinions taken off'
    Assert-NotMatch $descentOnlyResult.out 'your laptop clock compared'

    $ladderOnlyResult = & $invokeCliSubprocess @('-Offline', '-Plain', '-Screen', 'ladder')
    Assert-Equal $v2CliResult.code $ladderOnlyResult.code
    Assert-Match $ladderOnlyResult.out 'SHORTER THAN A SECOND'
    Assert-Match $ladderOnlyResult.out 'LONGER THAN A SECOND'
    Assert-Match $ladderOnlyResult.out 'ALL OF TIME \(1 ys TO 13\.787 Ga\)'

    $v1CliResult = & $invokeCliSubprocess @('-Offline', '-Plain', '-Detail', '-Width', '80')
    Assert-Equal $v2CliResult.code $v1CliResult.code
    Assert-Match $v1CliResult.out 'HOST CLOCK'
    Assert-Match $v1CliResult.out 'SYNC DIARY \(90D\)'
}

Test-Case 'VERSION file matches screen headers, -Json, -Detail, and -Version switch' {
    $expectedVersion = [System.IO.File]::ReadAllText((Join-Path $appDir 'VERSION'), [System.Text.Encoding]::ASCII).Trim()
    Assert-Equal '2.0.0-dev' $expectedVersion
    Assert-Equal $expectedVersion (Get-FractionClockVersion)

    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $primaryProbe = New-V2TestProbe -OffsetMs 100.0 -UncToUtcMs 20.0 -ObservedAtUtc $testBundle.nowUtc
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc
    Assert-Equal $expectedVersion $v2Report.version
    $v2RoundTrip = (ConvertTo-Json -InputObject $v2Report -Depth 10) | ConvertFrom-Json
    Assert-Equal $expectedVersion $v2RoundTrip.version

    $markGlyph = 't' + [char]0x25B8
    $homeLines = Render-TangoScreen -Screen (Build-FractionClockHomeScreen -V2Data $v2Report) -Width 100 -Plain
    $knowLines = Render-TangoScreen -Screen (Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width 100) -Width 100 -Plain
    Assert-True ($homeLines[0].StartsWith("$markGlyph fraction clock $expectedVersion")) "home header missing version: $($homeLines[0])"
    Assert-True ($knowLines[0].StartsWith("$markGlyph fraction clock $expectedVersion")) "know header missing version: $($knowLines[0])"

    $v1Report = Build-FractionClockReport `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc
    Assert-Equal $expectedVersion $v1Report.version
    $v1Lines = Render-TangoReport -Report $v1Report -Width 80 -Plain -NowUtc $testBundle.nowUtc
    Assert-Equal "$markGlyph 01-FRACTION-CLOCK $expectedVersion" $v1Lines[0]

    $isUnixHost = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($currentExePath -match '(?i)pwsh|powershell') {
        $powerShellExe = $currentExePath
    } elseif ($isUnixHost) {
        $powerShellExe = 'pwsh'
    } else {
        $powerShellExe = 'powershell.exe'
    }
    $appScriptPath = Join-Path $appDir 'fraction-clock.ps1'
    if ($isUnixHost) {
        $argList = @('-NoProfile', '-File', $appScriptPath, '-Version')
    } else {
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScriptPath, '-Version')
    }
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $powerShellExe
    if ($startInfo.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
        foreach ($argItem in $argList) {
            [void]$startInfo.ArgumentList.Add($argItem)
        }
    } else {
        $startInfo.Arguments = ($argList -join ' ')
    }
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true

    $childProcess = New-Object System.Diagnostics.Process
    $childProcess.StartInfo = $startInfo
    [void]$childProcess.Start()
    $versionOutput = $childProcess.StandardOutput.ReadToEnd().Trim()
    $childProcess.WaitForExit()
    $versionExitCode = $childProcess.ExitCode
    $childProcess.Dispose()

    Assert-Equal 0 $versionExitCode
    Assert-Equal $expectedVersion $versionOutput
}

Test-Case 'Logo drop never appears in -Plain, returns instantly with -NoAnim, and finishes within 1.5 s paced' {
    $triangleGlyph = [string][char]0x25B8
    $midDotGlyph = [string][char]0x00B7

    $plainFrames = New-Object System.Collections.Generic.List[string]
    $plainResult = Show-FractionClockLogoDrop `
        -Version '2.0.0-dev' `
        -Plain `
        -ForceRender `
        -FrameWriter { param($frameText) $plainFrames.Add($frameText) }
    Assert-False $plainResult.shown
    Assert-Equal 0 $plainFrames.Count

    $fastFrames = New-Object System.Collections.Generic.List[string]
    $fastResult = Show-FractionClockLogoDrop `
        -Version '2.0.0-dev' `
        -NoAnim `
        -ForceRender `
        -FrameWriter { param($frameText) $fastFrames.Add($frameText) }
    Assert-True $fastResult.shown
    Assert-True ($fastResult.elapsedMs -lt 250) "expected instant -NoAnim logo drop (<250 ms), got $($fastResult.elapsedMs) ms"
    Assert-Equal 6 $fastFrames.Count
    Assert-Equal 't' $fastFrames[0]
    Assert-Equal ('t' + $triangleGlyph) $fastFrames[1]
    Assert-Equal ('t' + $triangleGlyph + 's') $fastFrames[2]
    Assert-Equal ('t' + $triangleGlyph + 's (tick)') $fastFrames[3]
    Assert-Equal ('t' + $triangleGlyph + 's') $fastFrames[4]
    Assert-Equal ("tangoSHELL $midDotGlyph fraction clock 2.0.0-dev") $fastFrames[5]

    $pacedFrames = New-Object System.Collections.Generic.List[string]
    $pacedResult = Show-FractionClockLogoDrop `
        -Version '2.0.0-dev' `
        -ForceRender `
        -FrameWriter { param($frameText) $pacedFrames.Add($frameText) }
    Assert-True $pacedResult.shown
    Assert-True ($pacedResult.elapsedMs -ge 800 -and $pacedResult.elapsedMs -lt 1500) "expected paced logo drop in 800..1499 ms, got $($pacedResult.elapsedMs) ms"
    Assert-Equal 6 $pacedFrames.Count

    $isUnixHost = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($currentExePath -match '(?i)pwsh|powershell') {
        $powerShellExe = $currentExePath
    } elseif ($isUnixHost) {
        $powerShellExe = 'pwsh'
    } else {
        $powerShellExe = 'powershell.exe'
    }
    $appScriptPath = Join-Path $appDir 'fraction-clock.ps1'
    if ($isUnixHost) {
        $argList = @('-NoProfile', '-File', $appScriptPath, '-Offline', '-Plain')
    } else {
        $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScriptPath, '-Offline', '-Plain')
    }
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $powerShellExe
    if ($startInfo.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
        foreach ($argItem in $argList) {
            [void]$startInfo.ArgumentList.Add($argItem)
        }
    } else {
        $startInfo.Arguments = ($argList -join ' ')
    }
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $startInfo.CreateNoWindow = $true

    $childProcess = New-Object System.Diagnostics.Process
    $childProcess.StartInfo = $startInfo
    [void]$childProcess.Start()
    $cliPlainOutput = $childProcess.StandardOutput.ReadToEnd()
    $childProcess.WaitForExit()
    $childProcess.Dispose()
    Assert-NotMatch $cliPlainOutput 'tangoSHELL'
}

Test-Case 'Opinions taken off screen -Plain renders stair, 6 opinion lines, M/C/S, footer, why, and matches -Json' {
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $fixedInstant = Parse-DiaryUtcTime '2026-12-11T20:40:07Z'
    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true -NowUtc $fixedInstant
    # +500 ms offset shifts the UTC instant to 2026-12-11T20:40:07.500Z at +-20 ms (0.02 s).
    $primaryProbe = New-V2TestProbe -HostName 'time.nist.gov' -Stratum 1 -RefId 'NIST' -OffsetMs 500.0 -DelayMs 38.0 -UncToUtcMs 20.0 -ObservedAtUtc $fixedInstant
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $fixedInstant
    $descentScreen = Build-FractionClockDescentScreen -V2Data $v2Report -Width 100
    $renderedLines = Render-TangoScreen -Screen $descentScreen -Width 100 -Plain
    $joinedOutput = $renderedLines -join "`n"

    Assert-Match $joinedOutput ("fraction clock 2\.0\.0-dev " + [regex]::Escape($midDotGlyph) + " opinions taken off")
    Assert-Match $joinedOutput 'what you are looking at: one instant, with each human or earthly convention removed in turn'
    # Multiline (?m) anchors ^/$ to each line; ERA displays 5 decimals to match |DUT1| < 0.9 s (+- 0.00001 turns).
    Assert-Match $joinedOutput '(?m)^wall\s+2026-12-11T14:40:07\.50-06:00 .* \.\.+ C$'
    Assert-Match $joinedOutput '- your time zone'
    Assert-Match $joinedOutput '(?m)^world\s+2026-12-11T20:40:07\.50Z .* \.\.+ M$'
    Assert-Match $joinedOutput '- months and years'
    Assert-Match $joinedOutput '(?m)^day count\s+JD 2461386\.3611979 .* 9868\.30499 turns .* \(spin taken as UTC\).* \.\.+ C$'
    # 27 leap seconds = TAI-UTC 37 s minus the 10 s UTC started with on 1972-01-01.
    Assert-Match $joinedOutput '- leap seconds \(27 so far, since 1972\)'
    Assert-Match $joinedOutput '(?m)^atoms\s+2026-12-11T20:40:44\.50 TAI .* \(TAI-UTC = 37 s, IERS table 158 d old\).* \.\.+ S$'
    Assert-Match $joinedOutput '\+ 32\.184 s, so TT carries on from the old ephemeris time'
    Assert-Match $joinedOutput '(?m)^astronomers\s+2026-12-11T20:41:16\.68 TT .* \(J2000 \+9841\.3619987 .* \.\.+ C$'
    Assert-Match $joinedOutput "- the solar system's gravity and Earth's motion around the Sun"
    Assert-Match $joinedOutput '(?m)^sun-free\s+2026-12-11T20:41:41\.12 TCB .* \(\+24\.44 s ahead of TT\).* \.\.+ C$'
    Assert-Match $joinedOutput '- every human unit \(back to TAI: count the caesium waves\)'
    Assert-Match $joinedOutput ("(?m)^caesium\s+7 816 436 666\.1 x 10\^9 " + [regex]::Escape($plusMinusGlyph) + " 0\.2 x 10\^9 \(TAI s since J2000 x 9 192 631 770\) \.\.+ C$")
    Assert-Match $joinedOutput 'enter the ladder   b back   \? why   q done'

    foreach ($screenLine in $renderedLines) {
        if ($screenLine -match '^(wall|world|day count|atoms|astronomers|sun-free|caesium)\s') {
            Assert-Equal 100 $screenLine.Length "stair line should right-align M/C/S to col 100: $screenLine"
        }
    }

    $lintViolations = Test-TangoOutputLint -Lines $renderedLines -Width 100 -Plain
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')

    $whyLines = Render-TangoScreen -Screen $descentScreen -Width 100 -Plain -ShowWhy
    $whyJoined = $whyLines -join "`n"
    Assert-Match $whyJoined 'WHY'
    Assert-Match $whyJoined 'IAU 2006 B3'
    Assert-Match $whyJoined '\|DUT1\| < 0\.9 s'
    $whyLint = Test-TangoOutputLint -Lines $whyLines -Width 100 -Plain
    Assert-Equal 0 $whyLint.Count ($whyLint -join '; ')

    $reportLint = Test-TangoOutputLint -Report $v2Report
    Assert-Equal 0 $reportLint.Count ($reportLint -join '; ')

    $roundTripped = (ConvertTo-Json -InputObject $v2Report -Depth 10) | ConvertFrom-Json
    Assert-Equal $roundTripped.descent.caesium.formattedValue '7 816 436 666.1 x 10^9'
    Assert-Equal 37 ([int]$roundTripped.descent.tai.taiMinusUtcSeconds)
}

Test-Case 'Enter from opinions-taken-off reaches the-ladder and navigates shorter, longer, all, and back exclusively' {
    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $primaryProbe = New-V2TestProbe -OffsetMs 500.0 -UncToUtcMs 20.0 -ObservedAtUtc $testBundle.nowUtc
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }
    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $testBundle.nowUtc

    $homeScreen = Build-FractionClockHomeScreen -V2Data $v2Report
    $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width 100
    $descentScreen = Build-FractionClockDescentScreen -V2Data $v2Report -Width 100
    $ladderScreen = Build-FractionClockLadderScreen -V2Data $v2Report -Width 100

    $capturedLines = New-Object System.Collections.Generic.List[string]
    $sessionResult = Invoke-TangoScreenSession `
        -Screens @($homeScreen, $knowScreen, $descentScreen, $ladderScreen) `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('enter', 'enter', 'enter', '[', 'b', ']', 'b', 'a', 'b', 'b', 'q') `
        -OutWriter { param($lineText) $capturedLines.Add($lineText) }

    Assert-Equal 'home,how-we-know,opinions-taken-off,the-ladder,the-ladder-shorter,the-ladder,the-ladder-longer,the-ladder,the-ladder-all,the-ladder,opinions-taken-off' ($sessionResult.visited -join ',')

    # Verify each individual ladder view keeps 'what you are looking at', view-accurate footer, and side separation.
    $ladderHomeLines = Render-TangoScreen -Screen $ladderScreen -Width 100 -Plain
    $ladderHomeText = $ladderHomeLines -join "`n"
    Assert-Match $ladderHomeText 'what you are looking at:'
    Assert-Match $ladderHomeText '(?m)^second\s'
    Assert-NotMatch $ladderHomeText '(?m)^minute\s'
    Assert-NotMatch $ladderHomeText '(?m)^millisecond\s'
    Assert-Match $ladderHomeText 'down/\[ shorter   up/\] longer   a all of time   b back   \? why   q done'
    Assert-Equal 0 (Test-TangoOutputLint -Lines $ladderHomeLines -Width 100 -Plain).Count

    $shorterLines = Render-TangoScreen -Screen $ladderScreen.subViews['shorter'] -Width 100 -Plain
    $shorterText = $shorterLines -join "`n"
    Assert-Match $shorterText 'what you are looking at:'
    Assert-NotMatch $shorterText '(?m)^minute\s'
    Assert-NotMatch $shorterText '(?m)^universe\s'
    Assert-Match $shorterText 'a all of time   b back   \? why   q done'
    $yoctoIdx = [Array]::FindIndex($shorterLines, [Predicate[string]]{ param($lineItem) $lineItem -match '^yoctosecond\s' })
    $milliIdx = [Array]::FindIndex($shorterLines, [Predicate[string]]{ param($lineItem) $lineItem -match '^millisecond\s' })
    $secondIdx = [Array]::FindIndex($shorterLines, [Predicate[string]]{ param($lineItem) $lineItem -match '^second\s' })
    Assert-True ($yoctoIdx -ge 0 -and $milliIdx -gt $yoctoIdx -and $secondIdx -eq ($milliIdx + 1)) 'shorter view must order yocto at top and milli immediately above second'
    Assert-Equal 0 (Test-TangoOutputLint -Lines $shorterLines -Width 100 -Plain).Count

    $longerLines = Render-TangoScreen -Screen $ladderScreen.subViews['longer'] -Width 100 -Plain
    $longerText = $longerLines -join "`n"
    Assert-Match $longerText 'what you are looking at:'
    Assert-NotMatch $longerText '(?m)^yoctosecond\s'
    Assert-NotMatch $longerText '(?m)^millisecond\s'
    Assert-Match $longerText 'from here up, '
    Assert-Match $longerText 'read through the standard model'
    Assert-Match $longerText 'a all of time   b back   \? why   q done'
    $longerSecondIdx = [Array]::FindIndex($longerLines, [Predicate[string]]{ param($lineItem) $lineItem -match '^second\s' })
    $longerMinuteIdx = [Array]::FindIndex($longerLines, [Predicate[string]]{ param($lineItem) $lineItem -match '^minute\s' })
    $longerUniverseIdx = [Array]::FindIndex($longerLines, [Predicate[string]]{ param($lineItem) $lineItem -match '^universe\s' })
    Assert-True ($longerSecondIdx -ge 0 -and $longerMinuteIdx -gt $longerSecondIdx -and $longerUniverseIdx -gt $longerMinuteIdx) 'longer view must put second at top and minute..universe below'
    Assert-Equal 0 (Test-TangoOutputLint -Lines $longerLines -Width 100 -Plain).Count

    $allLines = Render-TangoScreen -Screen $ladderScreen.subViews['all'] -Width 100 -Plain
    $allText = $allLines -join "`n"
    Assert-Match $allText 'what you are looking at:'
    Assert-Match $allText '1 ys'
    Assert-Match $allText '13\.787 Ga'
    Assert-Match $allText 'shorter than 1 ys'
    Assert-Match $allText 'over 13\.787 Ga'
    Assert-Match $allText 'b back   \? why   q done'
    Assert-Equal 0 (Test-TangoOutputLint -Lines $allLines -Width 100 -Plain).Count
}

Test-Case 'Ladder -Plain lists shorter then longer labelled, -Json passes TangoLint, and transition animates ~300 ms' {
    $fixedInstant = Parse-DiaryUtcTime '2026-12-11T20:40:07Z'
    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true -NowUtc $fixedInstant
    $primaryProbe = New-V2TestProbe -OffsetMs 500.0 -UncToUtcMs 20.0 -ObservedAtUtc $fixedInstant
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $fixedInstant

    $plainLadderScreen = Build-FractionClockLadderPlainScreen -V2Data $v2Report -Width 100
    $plainLines = Render-TangoScreen -Screen $plainLadderScreen -Width 100 -Plain
    $plainJoined = $plainLines -join "`n"
    $shorterHeaderPos = $plainJoined.IndexOf('SHORTER THAN A SECOND')
    $longerHeaderPos = $plainJoined.IndexOf('LONGER THAN A SECOND')
    Assert-True ($shorterHeaderPos -ge 0 -and $longerHeaderPos -gt $shorterHeaderPos) 'plain ladder must print shorter list then longer list'
    Assert-Match $plainJoined '(?m)^gigayear\s+.*oldest meteorite grains \(U-Pb\)$'
    # Handover divider must stay on one 100-column line with trailing rule glyphs and no orphan rule line.
    $handoverLineIdx = [Array]::FindIndex($plainLines, [Predicate[string]]{ param($lineItem) $lineItem -match 'from here up,' })
    Assert-True ($handoverLineIdx -ge 0) 'plain ladder must include the handover divider'
    Assert-True ($plainLines[$handoverLineIdx].Length -le 100) 'handover divider must not exceed 100 columns'
    Assert-Match $plainLines[$handoverLineIdx] 'so no % '
    Assert-Match $plainLines[$handoverLineIdx + 1] '^age\s+'
    Assert-Equal 0 (Test-TangoOutputLint -Lines $plainLines -Width 100 -Plain -Report $v2Report).Count

    $jsonRoundTrip = (ConvertTo-Json -InputObject $v2Report -Depth 10) | ConvertFrom-Json
    Assert-Equal 25 ([int]$jsonRoundTrip.ladder.totalRungs)

    # Animation skipped in -Plain and redirected output; ~300 ms paced when ForceRender is set.
    $plainAnim = Show-FractionClockLadderTransition -Direction 'shorter' -SecondRowText 'second' -Plain -ForceRender -FrameWriter { param($frameInfo) }
    Assert-False $plainAnim.shown

    $fallFrames = New-Object System.Collections.Generic.List[object]
    $fallPaced = Show-FractionClockLadderTransition -Direction 'shorter' -SecondRowText 'second' -ForceRender -FrameWriter { param($frameInfo) $fallFrames.Add($frameInfo) }
    Assert-True $fallPaced.shown
    Assert-Equal 5 $fallFrames.Count
    Assert-True ($fallFrames[4].row -gt $fallFrames[0].row) 'fall moves downward'
    Assert-True ($fallPaced.elapsedMs -ge 200 -and $fallPaced.elapsedMs -lt 800) "expected ~300 ms fall animation, got $($fallPaced.elapsedMs) ms"

    $riseFrames = New-Object System.Collections.Generic.List[object]
    $riseFast = Show-FractionClockLadderTransition -Direction 'longer' -SecondRowText 'second' -NoAnim -ForceRender -FrameWriter { param($frameInfo) $riseFrames.Add($frameInfo) }
    Assert-True $riseFast.shown
    Assert-Equal 5 $riseFrames.Count
    Assert-True ($riseFrames[4].row -lt $riseFrames[0].row) 'rise moves upward'
    Assert-True ($riseFast.elapsedMs -lt 150)
}

Test-Case 'Expired leap-second table degrades descent readings cleanly inside Build-FractionClockV2Data' {
    # 2027-07-02 is past IERS Bulletin C 72 expiration date 2027-06-28.
    $futureInstant = Parse-DiaryUtcTime '2027-07-02T00:00:00Z'
    $testBundle = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true -NowUtc $futureInstant
    $primaryProbe = New-V2TestProbe -OffsetMs 100.0 -UncToUtcMs 20.0 -ObservedAtUtc $futureInstant
    $sntpResult = [ordered]@{ probes = @($primaryProbe); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2Report = Build-FractionClockV2Data `
        -HostClockResult $testBundle.hostClk `
        -W32TimeResult $testBundle.w32 `
        -SyncDiaryResult $testBundle.diary `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $futureInstant
    $descentScreen = Build-FractionClockDescentScreen -V2Data $v2Report -Width 100
    $renderedLines = Render-TangoScreen -Screen $descentScreen -Width 100 -Plain
    $joinedOutput = $renderedLines -join "`n"

    Assert-Match $joinedOutput 'atoms\s+-- \(leap-second table expired 2027-06-28'
    Assert-Match $joinedOutput 'caesium\s+-- \(leap-second table expired 2027-06-28'
    $lintViolations = Test-TangoOutputLint -Lines $renderedLines -Width 100 -Plain -Report $v2Report
    Assert-Equal 0 $lintViolations.Count
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
