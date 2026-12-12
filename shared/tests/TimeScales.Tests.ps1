<#
Script: shared/tests/TimeScales.Tests.ps1
What it does:
  Offline unit tests verifying shared/TimeScales.ps1 against published IERS Bulletin C,
  IAU 2000/2006, IAU SOFA, and BIPM SI constants, uncertainty propagation, and TangoLint.
Inputs:
  Fixed UTC test instants (no live clock, no network) and shared/data/leap-seconds.json.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Test instants in UTC; uncertainties in seconds (s) or days (d); rotation in turns;
  caesium cycles in units of 10^9.
#>

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TimeScales.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

Test-Case 'J2000 epoch equals JD 2451545.0 and J2000 day 0.0' {
    # IAU SOFA defines J2000.0 as JD 2451545.0 at 2000-01-01 12:00:00 TT.
    $j2000Epoch = [DateTime]::SpecifyKind((New-Object DateTime(2000, 1, 1, 12, 0, 0)), [DateTimeKind]::Utc)
    $julianDateResult = ConvertTo-JulianDate -DateTime $j2000Epoch -UncertaintySec 0.02
    Assert-Equal 2451545.0 $julianDateResult.julianDate
    Assert-Equal 0.0 $julianDateResult.daysSinceJ2000

    $j2000DayResult = ConvertTo-J2000Day -TtDateTime $j2000Epoch -UncertaintySec 0.02
    Assert-Equal 0.0 $j2000DayResult.j2000Day
    Assert-Equal 2451545.0 $j2000DayResult.julianDateTt
}

Test-Case 'Leap-second table returns TAI-UTC 37 s (S with table age) and 32 s at J2000' {
    $leapTable = Get-TimeScaleLeapTable
    Assert-Match $leapTable.source 'IERS Bulletin C'
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    Assert-Equal '2026-07-06' $leapTable.issuedUtc.ToString('yyyy-MM-dd', $invariantCulture)
    Assert-Equal 28 $leapTable.entries.Count

    $fixedInstant = [DateTime]::SpecifyKind((New-Object DateTime(2026, 12, 11, 20, 40, 7, 500)), [DateTimeKind]::Utc)
    $taiResult = ConvertFrom-UtcToTai -Utc $fixedInstant -UncertaintySec 0.02 -Table $leapTable
    Assert-True $taiResult.valid
    # IERS Bulletin C 72 confirms TAI - UTC = 37 s since 2017-01-01 (158 days from 2026-07-06 to 2026-12-11).
    Assert-Equal 37 $taiResult.taiMinusUtcSeconds
    Assert-Equal 'S' $taiResult.provenance
    Assert-Match $taiResult.source 'IERS Bulletin C 72'
    Assert-Match $taiResult.source '2026-07-06'
    Assert-Equal '158 d ago' $taiResult.tableAgeText
    Assert-Equal '2026-12-11T20:40:44.500Z' $taiResult.taiDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $invariantCulture)

    $j2000Utc = [DateTime]::SpecifyKind((New-Object DateTime(2000, 1, 1, 12, 0, 0)), [DateTimeKind]::Utc)
    $taiAtJ2000 = ConvertFrom-UtcToTai -Utc $j2000Utc -Table $leapTable
    Assert-True $taiAtJ2000.valid
    # TAI-UTC was 32 s at J2000 (effective 1999-01-01): 10 s from 1972 plus 22 leap seconds.
    Assert-Equal 32 $taiAtJ2000.taiMinusUtcSeconds
}

Test-Case 'Expired leap-second table degrades TAI, TT, TCB, and caesium cleanly to -- with reason' {
    $leapTable = Get-TimeScaleLeapTable
    # 2027-07-01 is past IERS leap-seconds.list expiration 2027-06-28.
    $pastExpiryInstant = [DateTime]::SpecifyKind((New-Object DateTime(2027, 7, 1, 0, 0, 0)), [DateTimeKind]::Utc)
    $taiResult = ConvertFrom-UtcToTai -Utc $pastExpiryInstant -UncertaintySec 0.02 -Table $leapTable
    Assert-False $taiResult.valid
    Assert-Equal $null $taiResult.taiDateTime
    Assert-Equal $null $taiResult.taiMinusUtcSeconds
    Assert-Match $taiResult.reason 'expired'
    Assert-Match $taiResult.reason '2027-06-28'

    $descentResult = Build-TimeScaleDescent `
        -Utc $pastExpiryInstant `
        -UncertaintySec 0.02 `
        -UtcSource 'sntp:time.nist.gov' `
        -ObservedAtUtc $pastExpiryInstant `
        -Table $leapTable
    Assert-False $descentResult.tai.valid
    Assert-False $descentResult.tt.valid
    Assert-False $descentResult.tcb.valid
    Assert-False $descentResult.caesium.valid

    $atomsRow = $descentResult.stair | Where-Object { $_.id -eq 'atoms' }
    Assert-Match $atomsRow.text '^-- \(leap-second table expired'
    $lintReport = [ordered]@{
        sections = @([ordered]@{ readings = $descentResult.readings })
        errors   = @()
    }
    $lintViolations = Test-TangoOutputLint -Report $lintReport
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')
}

Test-Case 'TT equals TAI + 32.184 s exactly and TCB - TT matches IAU 2006 B3 (~24.4 s at end of 2026)' {
    $fixedInstant = [DateTime]::SpecifyKind((New-Object DateTime(2026, 12, 11, 20, 40, 7, 500)), [DateTimeKind]::Utc)
    $taiResult = ConvertFrom-UtcToTai -Utc $fixedInstant -UncertaintySec 0.02
    $ttResult = ConvertFrom-TaiToTt -TaiDateTime $taiResult.taiDateTime -UncertaintySec 0.02

    Assert-True $ttResult.valid
    Assert-True $ttResult.defined
    Assert-Equal 32.184 $ttResult.ttMinusTaiSeconds
    $ttMinusTaiSeconds = ($ttResult.ttDateTime - $taiResult.taiDateTime).TotalSeconds
    Assert-True ([Math]::Abs($ttMinusTaiSeconds - 32.184) -lt 1e-9) "TT - TAI mismatch: $ttMinusTaiSeconds"

    $tcbResult = ConvertFrom-TtToTcb -TtDateTime $ttResult.ttDateTime -UncertaintySec 0.02
    Assert-True $tcbResult.valid
    Assert-True $tcbResult.defined
    Assert-Equal 'C' $tcbResult.provenance
    # IAU 2006 B3 secular TCB - TT grows at ~0.489 s/year from 1977-01-01, reaching ~24.44 s by late 2026.
    Assert-True ([Math]::Abs($tcbResult.tcbMinusTtSeconds - 24.4) -lt 0.1) "expected TCB-TT within 0.1 s of 24.4 s, got $($tcbResult.tcbMinusTtSeconds)"

    $end2026Utc = [DateTime]::SpecifyKind((New-Object DateTime(2026, 12, 31, 23, 59, 59)), [DateTimeKind]::Utc)
    $taiEnd2026 = ConvertFrom-UtcToTai -Utc $end2026Utc -UncertaintySec 0.02
    $ttEnd2026 = ConvertFrom-TaiToTt -TaiDateTime $taiEnd2026.taiDateTime -UncertaintySec 0.02
    $tcbEnd2026 = ConvertFrom-TtToTcb -TtDateTime $ttEnd2026.ttDateTime -UncertaintySec 0.02
    Assert-True ([Math]::Abs($tcbEnd2026.tcbMinusTtSeconds - 24.4) -lt 0.1) "expected end-2026 TCB-TT within 0.1 s of 24.4 s, got $($tcbEnd2026.tcbMinusTtSeconds)"
}

Test-Case 'Fixed instant 2026-12-11T20:40:07.5Z gives JD 2461386.3611979, exact IAU 2000 ERA turns, and caesium 7 816 436 666.1 x 10^9 +- 0.2 x 10^9' {
    $fixedInstant = [DateTime]::SpecifyKind((New-Object DateTime(2026, 12, 11, 20, 40, 7, 500)), [DateTimeKind]::Utc)
    $julianDateResult = ConvertTo-JulianDate -DateTime $fixedInstant -UncertaintySec 0.02
    Assert-Equal 2461386.3611979 ([Math]::Round($julianDateResult.julianDate, 7))
    Assert-Equal '2461386.3611979' (Format-TimeScaleDecimal -Value $julianDateResult.julianDate -Uncertainty $julianDateResult.uncertaintyDays -MaxDecimals 9)
    Assert-Equal '0.0000002' (Format-TimeScaleDecimal -Value $julianDateResult.uncertaintyDays -Uncertainty $julianDateResult.uncertaintyDays -MaxDecimals 9)

    $eraResult = ConvertTo-EraTurns -Utc $fixedInstant -UncertaintySec 0.02
    Assert-True $eraResult.ut1EqualsUtc
    Assert-Equal 0.9 $eraResult.dut1BoundSeconds
    Assert-Equal 0.92 ([Math]::Round($eraResult.ut1UncertaintySec, 6))
    # Exact IAU 2000 rate (1.00273781191135448 turns/UT1 day) x exact Du (9841.361197916667 d) = 9868.3049938 turns.
    Assert-Equal 9868.3049938 ([Math]::Round($eraResult.turnsSinceJ2000, 7))
    Assert-True ($eraResult.uncertaintyTurns -gt 1.0e-5) 'ERA uncertainty must include |DUT1| < 0.9 s bound'

    $taiResult = ConvertFrom-UtcToTai -Utc $fixedInstant -UncertaintySec 0.02
    $caesiumResult = ConvertTo-CaesiumCount -Utc $fixedInstant -TaiMinusUtcSeconds $taiResult.taiMinusUtcSeconds -UncertaintySec 0.02
    Assert-True $caesiumResult.valid
    Assert-Equal 5 $caesiumResult.leapSecondsSinceJ2000
    Assert-Equal '7 816 436 666.1 x 10^9' $caesiumResult.formattedValue
    Assert-Equal '0.2 x 10^9' $caesiumResult.formattedUncertainty
}

Test-Case 'Uncertainty propagates proportionally and offline null uncertainty emits no invented decimals' {
    $fixedInstant = [DateTime]::SpecifyKind((New-Object DateTime(2026, 12, 11, 20, 40, 7, 500)), [DateTimeKind]::Utc)

    $caesiumWide = ConvertTo-CaesiumCount -Utc $fixedInstant -TaiMinusUtcSeconds 37 -UncertaintySec 0.5
    Assert-Equal '7 816 436 666 x 10^9' $caesiumWide.formattedValue
    Assert-Equal '5 x 10^9' $caesiumWide.formattedUncertainty

    $descentOnline = Build-TimeScaleDescent `
        -Utc $fixedInstant `
        -LocalUtcOffset ([TimeSpan]::FromHours(-6)) `
        -TimeZoneLabel 'CST' `
        -UncertaintySec 0.02 `
        -UtcSource 'sntp:time.nist.gov' `
        -ObservedAtUtc $fixedInstant
    $lintOnline = Test-TangoOutputLint -Report ([ordered]@{ sections = @([ordered]@{ readings = $descentOnline.readings }); errors = @() })
    Assert-Equal 0 $lintOnline.Count ($lintOnline -join '; ')

    $descentOffline = Build-TimeScaleDescent `
        -Utc $fixedInstant `
        -LocalUtcOffset ([TimeSpan]::FromHours(-6)) `
        -TimeZoneLabel 'CST' `
        -UncertaintySec $null `
        -UncertaintyReason 'offline' `
        -UtcSource 'dotnet:DateTime.UtcNow' `
        -ObservedAtUtc $fixedInstant
    Assert-Equal '7 816 436 666 x 10^9' $descentOffline.caesium.formattedValue
    Assert-Equal '--' $descentOffline.caesium.formattedUncertainty
    $worldRow = $descentOffline.stair | Where-Object { $_.id -eq 'world' }
    Assert-Match $worldRow.text '2026-12-11T20:40:07Z'
    Assert-Match $worldRow.text '\(offline\)'
    $lintOffline = Test-TangoOutputLint -Report ([ordered]@{ sections = @([ordered]@{ readings = $descentOffline.readings }); errors = @() })
    Assert-Equal 0 $lintOffline.Count ($lintOffline -join '; ')
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
