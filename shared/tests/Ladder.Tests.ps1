<#
Script: shared/tests/Ladder.Tests.ps1
What it does:
  Offline unit tests for shared/Ladder.ps1 and shared/data/ladder-rungs.json:
    - Fixed instant 2026-12-11 14:40:07.5 Central (20:40:07.5 UTC) with +- 0.02 s
    - Dynamic sub-second unit counts at +- 0.02 s and +- 0.05 s (no hard-coding)
    - Total rung count = 25 (8 shorter + second + 9 calendar + 7 rock/cosmos)
    - NOAA solar sunrise/sunset for Kansas City stand-in (+- 2 min)
    - Meeus chapter 49 lunar phase & textbook Feb 1977 New Moon check
    - Meeus chapter 27 solstice & textbook June 1962 solstice check
    - ISO 8601 week boundary edge cases (2026-12-31, 2025-12-29)
    - Offline (-- uncertainty) honest degradation without invented decimals
    - All-of-time log ruler bounds (Z boson and universe)
Inputs:
  Fixed deterministic UTC timestamps and shared/data/ladder-rungs.json.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Offsets/uncertainties in seconds (s) or minutes (min); percentages (%).
#>

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TimeScales.ps1')
. (Join-Path $sharedDir 'Ladder.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

function Get-LadderTestRungById {
    <#
    What it does:
      Finds a rung record matching RungId inside a Build-LadderData result.
    Inputs:
      LadderData [hashtable] - output from Build-LadderData.
      RungId [string] - rung identifier (e.g. 'minute', 'month', 'epoch').
    Outputs:
      Matching rung hashtable or $null.
    Units:
      None.
    #>
    param(
        [Parameter(Mandatory = $true)]$LadderData,
        [Parameter(Mandatory = $true)][string]$RungId
    )

    foreach ($rungItem in $LadderData.allRungs) {
        if ($rungItem.id -eq $RungId) {
            return $rungItem
        }
    }
    return $null
}

Test-Case 'Fixed instant 2026-12-11 14:40:07.5 Central (20:40:07.5 UTC) matches all calendar, rock, and cosmos test values' {
    $plusMinusGlyph = [string][char]0x00B1
    $midDotGlyph = [string][char]0x00B7
    $centralOffset = [TimeSpan]::FromHours(-6)
    # Construct 2026-12-11T20:40:07.500Z via integer ticks (5,000,000 ticks = 0.5 s).
    $fixedInstantUtc = (New-Object DateTime(2026, 12, 11, 20, 40, 7, [DateTimeKind]::Utc)).AddTicks(5000000L)

    $ladderData = Build-LadderData `
        -Utc $fixedInstantUtc `
        -LocalUtcOffset $centralOffset `
        -UncertaintySec 0.02 `
        -ObservedAtUtc $fixedInstantUtc `
        -Source 'sntp:time.nist.gov'

    Assert-Equal 25 $ladderData.totalRungs
    Assert-Equal 8 $ladderData.shorterRungs.Count
    Assert-Equal 16 $ladderData.longerRungs.Count

    $secondRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'second'
    $minuteRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'minute'
    $hourRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'hour'
    $dayRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'day'
    $weekRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'week'
    $monthRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'month'
    $yearRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'year'
    $decadeRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'decade'
    $centuryRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'century'
    $millenniumRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'millennium'
    $ageRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'age'
    $epochRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'epoch'
    $periodRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'period'
    $eraRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'era'
    $eonRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'eon'
    $gigayearRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'gigayear'
    $universeRung = Get-LadderTestRungById -LadderData $ladderData -RungId 'universe'

    Assert-Equal '50 %' $secondRung.percentText
    Assert-Equal '12.50 %' $minuteRung.percentText
    Assert-Equal '66.875 %' $hourRung.percentText
    Assert-Equal '61.12 %' $dayRung.percentText
    Assert-Match $dayRung.detailNote 'Kansas City stands in for yours'
    Assert-Match $dayRung.detailNote '\(UTC[+-]\d\d:\d\d, '
    Assert-Match $dayRung.detailNote 'sunrise 07:2[78]'
    Assert-Match $dayRung.detailNote 'sunset 16:5[56]'

    Assert-Equal '2026-W50-5' $weekRung.isoWeek
    Assert-Equal '65.87 %' $weekRung.percentText

    Assert-True ($monthRung.lunarAgeDays -gt 2.7 -and $monthRung.lunarAgeDays -lt 3.0) "expected ~2.8 d lunar age, got $($monthRung.lunarAgeDays)"
    Assert-Equal '2.83 d' $monthRung.lunarAgeText
    Assert-Equal '9.5 %' $monthRung.percentText
    Assert-Match $monthRung.detailNote 'next new moon 2027-01-07'
    Assert-Equal "$plusMinusGlyph 2 min" $monthRung.uncertaintyText

    Assert-Equal 345 $yearRung.dayOfYear
    Assert-Equal 365 $yearRung.daysInYear
    Assert-Equal '94.41 %' $yearRung.percentText
    Assert-Match $yearRung.detailNote 'December solstice 2026-12-21'

    Assert-Equal '69.44 %' $decadeRung.percentText
    Assert-Equal '2021-2030' $ladderData.decadeAlt.label
    Assert-Equal '59.44 %' $ladderData.decadeAlt.percentText

    Assert-Equal '25.94 %' $centuryRung.percentText
    Assert-Equal '2.594 %' $millenniumRung.percentText

    Assert-Equal '4 277' $ageRung.yearsInText
    Assert-Equal "$plusMinusGlyph 30 yr" $ageRung.uncertaintyText
    Assert-Equal '--' $ageRung.percentText

    Assert-Equal '11 727' $epochRung.yearsInText
    Assert-Equal "$plusMinusGlyph 99 yr" $epochRung.uncertaintyText
    Assert-Equal '--' $epochRung.percentText

    Assert-Match $periodRung.valueText 'Quaternary 2\.58 Ma'
    Assert-Equal "$plusMinusGlyph -- (none given)" $periodRung.uncertaintyText
    Assert-Match $periodRung.uncertaintyReason 'the ICS chart gives no uncertainty'
    Assert-Equal '--' $periodRung.percentText

    # Sprain et al. 2019: K-Pg boundary 66.052 +/- 0.043 Ma, shown at the +/- precision.
    Assert-Equal "$plusMinusGlyph 0.04 Ma" $eraRung.uncertaintyText
    Assert-Match $eraRung.keeper 'Sprain et al\. 2019'
    Assert-Match $eonRung.source 'International Chronostratigraphic Chart'

    Assert-Equal '--' $eraRung.percentText

    # ICS chart: Cambrian (Phanerozoic) base 538.8 +/- 0.2 Ma.
    Assert-Equal "$plusMinusGlyph 0.2 Ma" $eonRung.uncertaintyText
    Assert-Equal '--' $eonRung.percentText

    Assert-Equal '56.73 %' $gigayearRung.percentText
    Assert-Equal "$plusMinusGlyph 0.16 Ma" $gigayearRung.uncertaintyText

    Assert-Match $universeRung.valueText '13\.787 Ga'
    Assert-Equal "$plusMinusGlyph 0.020 Ga" $universeRung.uncertaintyText
    Assert-Equal 'read through the standard model' $universeRung.detailNote
    Assert-Equal "start $midDotGlyph --" $universeRung.leftEdge
    Assert-Equal '--' $universeRung.percentText
}

Test-Case 'Short rungs compute dynamic unit counts from live +- (0.02 s and 0.05 s) and show which one: --' {
    $fixedInstantUtc = New-Object DateTime(2026, 12, 11, 20, 40, 7, [DateTimeKind]::Utc)
    $ladder02 = Build-LadderData -Utc $fixedInstantUtc -UncertaintySec 0.02 -ObservedAtUtc $fixedInstantUtc
    $expected02 = @{
        yocto = '2 x 10^22 ys'
        zepto = '2 x 10^19 zs'
        atto  = '2 x 10^16 as'
        femto = '2 x 10^13 fs'
        pico  = '2 x 10^10 ps'
        nano  = '2 x 10^7 ns'
        micro = '2 x 10^4 us'
        milli = '20 ms'
    }
    foreach ($shorterEntry in $ladder02.shorterRungs) {
        Assert-Equal 'which one: --' $shorterEntry.positionText
        # Clarity pass: the value column says the unit is finer than the +-; the count lives in the +- column.
        Assert-Equal "-- (finer than your $([char]0x00B1))" $shorterEntry.valueText
        Assert-Equal "$([char]0x00B1) $($expected02[$shorterEntry.id])" $shorterEntry.uncertaintyText
        Assert-True (-not $shorterEntry.hasPosition)
    }
    # Order check: yocto at top (index 0), milli just above second (index 7).
    Assert-Equal 'yocto' $ladder02.shorterRungs[0].id
    Assert-Equal 'milli' $ladder02.shorterRungs[7].id

    # Verify counts recompute dynamically for +- 0.05 s.
    $ladder05 = Build-LadderData -Utc $fixedInstantUtc -UncertaintySec 0.05 -ObservedAtUtc $fixedInstantUtc
    $milli05 = Get-LadderTestRungById -LadderData $ladder05 -RungId 'milli'
    $yocto05 = Get-LadderTestRungById -LadderData $ladder05 -RungId 'yocto'
    Assert-Equal "$([char]0x00B1) 50 ms" $milli05.uncertaintyText
    Assert-Equal "$([char]0x00B1) 5 x 10^22 ys" $yocto05.uncertaintyText

    # A unit coarser than the +- (milli with +- 0.2 ms) is placed: bar position and a % value.
    $ladderFine = Build-LadderData -Utc $fixedInstantUtc.AddTicks(1234567) -UncertaintySec 0.0002 -ObservedAtUtc $fixedInstantUtc
    $milliFine = Get-LadderTestRungById -LadderData $ladderFine -RungId 'milli'
    Assert-True $milliFine.hasPosition
    Assert-Match $milliFine.valueText ' %$'
}

Test-Case 'Meeus astronomical benchmarks (Feb 1977 New Moon, Jun 1962 solstice) and ISO week boundaries' {
    # Meeus ch. 49 Example 49.a: New Moon of February 1977 (k = -283) -> 1977-02-18 03:37:42 TD.
    $feb1977Jde = Get-LadderMeeusNewMoonJde -LunationK -283
    Assert-True ([Math]::Abs($feb1977Jde - 2443192.65118) -lt 0.0005) "Meeus 1977 New Moon JDE mismatch: $feb1977Jde"

    # Meeus ch. 27 Example 27.a: June 1962 solstice -> 1962-06-21 21:24:42 TD (JDE 2437837.39215).
    $jun1962Jde = Get-LadderMeeusSolsticeJde -Year 1962 -MonthKind 'June'
    Assert-True ([Math]::Abs($jun1962Jde - 2437837.39215) -lt 0.0005) "Meeus 1962 Solstice JDE mismatch: $jun1962Jde"

    # ISO week boundary edge cases around year change.
    $dec29Week = Get-LadderIsoWeekInfo -LocalDateTime (New-Object DateTime(2025, 12, 29, 12, 0, 0))
    Assert-Equal '2026-W01-1' $dec29Week.label
    $dec31Week = Get-LadderIsoWeekInfo -LocalDateTime (New-Object DateTime(2026, 12, 31, 12, 0, 0))
    Assert-Equal '2026-W53-4' $dec31Week.label
}

Test-Case 'Offline mode (null uncertainty) degrades short/second rungs to -- without inventing decimals and passes TangoLint' {
    $fixedInstantUtc = New-Object DateTime(2026, 12, 11, 20, 40, 7, [DateTimeKind]::Utc)
    $offlineLadder = Build-LadderData `
        -Utc $fixedInstantUtc `
        -LocalUtcOffset ([TimeSpan]::FromHours(-6)) `
        -UncertaintySec $null `
        -UncertaintyReason 'offline' `
        -ObservedAtUtc $fixedInstantUtc

    $secondOffline = Get-LadderTestRungById -LadderData $offlineLadder -RungId 'second'
    $minuteOffline = Get-LadderTestRungById -LadderData $offlineLadder -RungId 'minute'
    $monthOffline = Get-LadderTestRungById -LadderData $offlineLadder -RungId 'month'
    $yoctoOffline = Get-LadderTestRungById -LadderData $offlineLadder -RungId 'yocto'
    # Clarity pass: offline the second is placed from the laptop's reading, like the minute (+- --).
    Assert-Equal '0 %' $secondOffline.valueText
    Assert-Equal "$([char]0x00B1) --" $secondOffline.uncertaintyText
    Assert-Equal '12 %' $minuteOffline.percentText
    Assert-Equal '3 d' $monthOffline.lunarAgeText
    # Offline unverified clock degrades +- to -- and drops decimals (9.476 % -> 9 %); online with +- 2 min shows 9.5 %.
    Assert-Equal '9 %' $monthOffline.percentText
    Assert-Match $monthOffline.uncertaintyText '--$'
    Assert-Equal '--' $yoctoOffline.valueText
    Assert-Equal $null $offlineLadder.allOfTime.liveUncNormalized

    $testReport = New-TangoReport `
        -Instrument '01-fraction-clock' `
        -Sections @((New-TangoSection -Id 'the-ladder' -Label 'THE LADDER' -Readings $offlineLadder.readings)) `
        -Checks @() `
        -GeneratedAtUtc $fixedInstantUtc
    $lintIssues = Test-TangoOutputLint -Report $testReport
    Assert-Equal 0 $lintIssues.Count ($lintIssues -join '; ')
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
