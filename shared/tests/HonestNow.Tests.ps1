<#
Script: shared/tests/HonestNow.Tests.ps1
What it does:
  Offline unit tests for shared/HonestNow.ps1 verifying online SNTP-backed stamps,
  primary-probe selection and tie-breaking, offline -- degradation, unreachable-server
  degradation, expired leap-second table handling, and TangoLint compliance.
Inputs:
  Fixed UTC instants, synthetic SNTP probe/chain bundles, and shared/data/leap-seconds.json.
  Never touches the live clock or the network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Offsets and uncertainties in ms (probe inputs) or s (stamp outputs); ages in s;
  JD/J2000 in days; ERA in Earth turns.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TimeScales.ps1')
. (Join-Path $sharedDir 'HonestNow.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

function New-HonestNowTestProbe {
    <#
    What it does:
      Constructs a synthetic SNTP probe record matching SntpClient.ps1 schema for offline tests.
    Inputs:
      HostName [string], Status [string], Stratum [int], RefId [string], OffsetMs [double ms],
      UncToUtcMs [double ms], DelayQuantumMs [double ms], ObservedAtUtc [DateTime].
    Outputs:
      Ordered hashtable matching an Invoke-SntpProbe result.
    Units:
      OffsetMs, UncToUtcMs, DelayQuantumMs in milliseconds (ms); stratum dimensionless (1..15).
    #>
    param(
        [string]$HostName = 'time.nist.gov',
        [string]$Status = 'ok',
        [int]$Stratum = 1,
        [string]$RefId = 'NIST',
        [double]$OffsetMs = 360.0,
        [double]$UncToUtcMs = 20.0,
        [double]$DelayQuantumMs = 0.001,
        [DateTime]$ObservedAtUtc = (New-Object DateTime(2026, 12, 11, 20, 40, 4, 140, [DateTimeKind]::Utc))
    )

    return [ordered]@{
        host           = $HostName
        status         = $Status
        stratum        = if ($Status -eq 'ok') { $Stratum } else { $null }
        refId          = if ($Status -eq 'ok') { $RefId } else { $null }
        offsetMs       = if ($Status -eq 'ok') { $OffsetMs } else { $null }
        uncToUtcMs     = if ($Status -eq 'ok') { $UncToUtcMs } else { $null }
        delayQuantumMs = if ($Status -eq 'ok') { $DelayQuantumMs } else { $null }
        observedAtUtc  = $ObservedAtUtc
    }
}

Test-Case 'Build-HonestNow returns utc, uncertainty_s, source, stratum, age_s, label M, chain, and all 6 scales online' {
    # Laptop reads 20:40:07.140Z while server is +360 ms ahead -> true UTC is 20:40:07.500Z +/- 0.02 s.
    $laptopInstant = New-Object DateTime(2026, 12, 11, 20, 40, 7, 140, [DateTimeKind]::Utc)
    $probeObserved = New-Object DateTime(2026, 12, 11, 20, 40, 4, 140, [DateTimeKind]::Utc)
    $nistProbe = New-HonestNowTestProbe -HostName 'time.nist.gov' -Stratum 1 -RefId 'NIST' -OffsetMs 360.0 -UncToUtcMs 20.0 -ObservedAtUtc $probeObserved
    $syntheticSntp = [ordered]@{
        probes = @($nistProbe)
        chains = @(
            [ordered]@{
                startHost  = 'time.nist.gov'
                hops       = @($nistProbe)
                reachedTop = $true
                stopReason = 'stratum 1 primary reference (NIST); top of ntp chain'
            }
        )
    }

    $stamp = Build-HonestNow -NowUtc $laptopInstant -SntpResult $syntheticSntp
    Assert-Equal '2026-12-11T20:40:07.50Z' $stamp.utc
    Assert-Equal 0.02 $stamp.uncertainty_s
    Assert-Equal '' $stamp.uncertainty_reason
    Assert-Equal 'sntp:time.nist.gov' $stamp.source
    Assert-Equal 1 $stamp.stratum
    Assert-Equal 3 $stamp.age_s
    Assert-Equal 'M' $stamp.label
    Assert-True ($null -ne $stamp.chain)
    Assert-True $stamp.chain.reached_top
    Assert-Equal 1 $stamp.chain.hop_count

    # All 6 scales must reflect the same corrected instant 2026-12-11T20:40:07.500Z.
    Assert-Equal '2026-12-11T20:40:44.50 TAI' $stamp.scales.tai.text
    Assert-Equal 'S' $stamp.scales.tai.provenance
    Assert-Equal '2026-12-11T20:41:16.68 TT' $stamp.scales.tt.text
    Assert-Equal 'C' $stamp.scales.tt.provenance
    Assert-Match $stamp.scales.tcb.text '^2026-12-11T20:41:41\.1[23] TCB$'
    Assert-Equal '2461386.3611979' $stamp.scales.jd.text
    Assert-Equal '+9841.3619987' $stamp.scales.j2000_day.text
    Assert-Equal '9868.30499' $stamp.scales.era_turns.text
    # ERA uncertainty must include |DUT1| < 0.9 s -> > 1e-5 turns.
    Assert-True ([double]$stamp.scales.era_turns.uncertainty -gt 1.0e-5) 'ERA uncertainty must carry |DUT1| < 0.9 s bound'

    $lintReport = [ordered]@{ sections = @([ordered]@{ readings = $stamp.readings }); errors = @() }
    $lintIssues = Test-TangoOutputLint -Report $lintReport
    Assert-Equal 0 $lintIssues.Count ($lintIssues -join '; ')
}

Test-Case 'Select-HonestNowPrimaryProbe picks tightest bound to UTC and breaks ties by lowest stratum' {
    $timeoutProbe = New-HonestNowTestProbe -HostName 'timeout.example' -Status 'timeout'
    $wideProbe = New-HonestNowTestProbe -HostName 'pool.ntp.org' -Stratum 2 -UncToUtcMs 54.0
    $tightStratum2 = New-HonestNowTestProbe -HostName 's2.example' -Stratum 2 -UncToUtcMs 20.0
    $tightStratum1 = New-HonestNowTestProbe -HostName 'time.nist.gov' -Stratum 1 -UncToUtcMs 20.0

    $picked = Select-HonestNowPrimaryProbe -Probes @($timeoutProbe, $wideProbe, $tightStratum2, $tightStratum1)
    Assert-Equal 'time.nist.gov' $picked.host
    Assert-Equal 1 $picked.stratum

    # Even if stratum 2 appears first with a strictly tighter bound, tighter bound wins.
    $tighterStratum2 = New-HonestNowTestProbe -HostName 'local-s2.example' -Stratum 2 -UncToUtcMs 12.0
    $pickedTighter = Select-HonestNowPrimaryProbe -Probes @($tightStratum1, $tighterStratum2)
    Assert-Equal 'local-s2.example' $pickedTighter.host
}

Test-Case 'Get-HonestNow -Offline returns local clock whole-second utc, uncertainty -- with reason offline, and degrades scales' {
    $fixedInstant = New-Object DateTime(2026, 12, 11, 20, 40, 7, 500, [DateTimeKind]::Utc)
    $stamp = Get-HonestNow -Offline -NowUtc $fixedInstant

    Assert-Equal '2026-12-11T20:40:07Z' $stamp.utc
    Assert-Equal '--' $stamp.uncertainty_s
    Assert-Equal 'offline' $stamp.uncertainty_reason
    Assert-Equal 'dotnet:DateTime.UtcNow' $stamp.source
    Assert-Equal $null $stamp.stratum
    Assert-Equal 'offline' $stamp.stratum_reason
    Assert-Equal 0 $stamp.age_s
    Assert-Equal 'M' $stamp.label
    Assert-Equal $null $stamp.chain

    # Scales drop sub-second / fractional digits when +- is unknown.
    Assert-Equal '2026-12-11T20:40:44 TAI' $stamp.scales.tai.text
    Assert-Equal '--' $stamp.scales.tai.uncertainty
    Assert-Equal '2026-12-11T20:41:16 TT' $stamp.scales.tt.text
    Assert-Equal '2461386' $stamp.scales.jd.text
    Assert-Equal '+9841' $stamp.scales.j2000_day.text
    Assert-Equal '9868' $stamp.scales.era_turns.text

    $lintReport = [ordered]@{ sections = @([ordered]@{ readings = $stamp.readings }); errors = @() }
    $lintIssues = Test-TangoOutputLint -Report $lintReport
    Assert-Equal 0 $lintIssues.Count ($lintIssues -join '; ')
}

Test-Case 'Build-HonestNow degrades cleanly when no SNTP server answered' {
    $fixedInstant = New-Object DateTime(2026, 12, 11, 20, 40, 7, 500, [DateTimeKind]::Utc)
    $failedSntp = [ordered]@{
        probes = @(
            (New-HonestNowTestProbe -HostName 'time.nist.gov' -Status 'timeout'),
            (New-HonestNowTestProbe -HostName 'pool.ntp.org' -Status 'error')
        )
        chains = @()
    }

    $stamp = Build-HonestNow -NowUtc $fixedInstant -SntpResult $failedSntp
    Assert-Equal '2026-12-11T20:40:07Z' $stamp.utc
    Assert-Equal '--' $stamp.uncertainty_s
    Assert-Equal 'no server answered' $stamp.uncertainty_reason
    Assert-Equal $null $stamp.stratum
    Assert-Equal 'no server answered' $stamp.stratum_reason

    $lintReport = [ordered]@{ sections = @([ordered]@{ readings = $stamp.readings }); errors = @() }
    $lintIssues = Test-TangoOutputLint -Report $lintReport
    Assert-Equal 0 $lintIssues.Count ($lintIssues -join '; ')
}

Test-Case 'Expired leap-second table degrades tai, tt, tcb, and j2000_day to -- with reason' {
    $pastExpiry = New-Object DateTime(2027, 7, 1, 0, 0, 0, [DateTimeKind]::Utc)
    $nistProbe = New-HonestNowTestProbe -HostName 'time.nist.gov' -Stratum 1 -OffsetMs 0.0 -UncToUtcMs 20.0 -ObservedAtUtc $pastExpiry
    $syntheticSntp = [ordered]@{ probes = @($nistProbe); chains = @() }

    $stamp = Build-HonestNow -NowUtc $pastExpiry -SntpResult $syntheticSntp
    Assert-Equal $null $stamp.scales.tai.value
    Assert-Match $stamp.scales.tai.reason 'expired'
    Assert-Equal $null $stamp.scales.tt.value
    Assert-Equal $null $stamp.scales.tcb.value
    Assert-Equal $null $stamp.scales.j2000_day.value
    # UTC-derived JD and ERA remain valid even when the leap-second table expires.
    Assert-True ($null -ne $stamp.scales.jd.value)
    Assert-True ($null -ne $stamp.scales.era_turns.value)

    $lintReport = [ordered]@{ sections = @([ordered]@{ readings = $stamp.readings }); errors = @() }
    $lintIssues = Test-TangoOutputLint -Report $lintReport
    Assert-Equal 0 $lintIssues.Count ($lintIssues -join '; ')
}

Test-Case 'Get-HonestNow accepts injected SntpResult and NowUtc without touching network' {
    $laptopInstant = New-Object DateTime(2026, 12, 11, 20, 40, 7, 140, [DateTimeKind]::Utc)
    $nistProbe = New-HonestNowTestProbe -HostName 'time.nist.gov' -Stratum 1 -OffsetMs 360.0 -UncToUtcMs 20.0 -ObservedAtUtc $laptopInstant
    $syntheticSntp = [ordered]@{ probes = @($nistProbe); chains = @() }

    $stamp = Get-HonestNow -SntpResult $syntheticSntp -NowUtc $laptopInstant
    Assert-Equal '2026-12-11T20:40:07.50Z' $stamp.utc
    Assert-Equal 0.02 $stamp.uncertainty_s
    Assert-Equal 'sntp:time.nist.gov' $stamp.source
    Assert-Equal 0 $stamp.age_s
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
