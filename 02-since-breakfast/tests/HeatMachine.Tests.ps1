<#
Script: 02-since-breakfast/tests/HeatMachine.Tests.ps1
What it does:
  Offline unit tests for 02-since-breakfast/HeatMachine.ps1: Newton's-law cooling windows, the
  OLS fit of ln(excess), the per-room summary and the leakiness ranking.
Inputs:
  Hand-written synthetic series built in this file (no live sensors, clock or network).
  Noise comes from a small linear congruential generator with fixed seeds (no Get-Random).
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Time in hours, temperatures in degrees Celsius, tau in hours.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7.
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HeatMachine.ps1')

Reset-TestSuite

# Ten-minute spacing in hours (1/6 h), the ledger's usual spacing.
$testStepHours = 1.0 / 6.0

function New-TestCoolingSeries {
    <#
    What it does:
      Builds an exact exponential cooling series: room(t) = outside + excessStart * exp(-t / tau).
    Inputs:
      PointCount, TauHours, OutsideC (constant), StartC (room at t = 0).
      NoiseAmplitudeC and Seed: when the amplitude is above 0, adds deterministic pseudo-noise
      in [-amplitude, +amplitude] from a linear congruential generator (Numerical Recipes
      constants a = 1664525, c = 1013904223, m = 2^32), so every run gives the same numbers.
    Outputs:
      Hashtable with Times, Room, Outside arrays.
    #>
    param([int]$PointCount, [double]$TauHours, [double]$OutsideC, [double]$StartC,
        [double]$NoiseAmplitudeC = 0.0, [long]$Seed = 1)
    $timeValues = New-Object 'double[]' $PointCount
    $roomValues = New-Object 'double[]' $PointCount
    $outsideValues = New-Object 'double[]' $PointCount
    $generatorState = [long]$Seed
    for ($index = 0; $index -lt $PointCount; $index++) {
        $hours = $index * $testStepHours
        $noise = 0.0
        if ($NoiseAmplitudeC -gt 0.0) {
            $generatorState = (($generatorState * 1664525L) + 1013904223L) % 4294967296L
            $unitValue = [double]$generatorState / 4294967296.0
            $noise = $NoiseAmplitudeC * ((2.0 * $unitValue) - 1.0)
        }
        $timeValues[$index] = $hours
        $outsideValues[$index] = $OutsideC
        $roomValues[$index] = $OutsideC + (($StartC - $OutsideC) * [Math]::Exp(-$hours / $TauHours)) + $noise
    }
    return @{ Times = $timeValues; Room = $roomValues; Outside = $outsideValues }
}

Test-Case 'Exact exponential (tau 7.5 h, outside 5 C, start 21 C) recovers tau to 1e-6' {
    $series = New-TestCoolingSeries -PointCount 40 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $excessValues = New-Object 'double[]' 40
    for ($index = 0; $index -lt 40; $index++) { $excessValues[$index] = $series.Room[$index] - $series.Outside[$index] }
    $fit = Measure-HeatMachineCoolingFit -Times $series.Times -Excess $excessValues
    Assert-True $fit.valid ([string]$fit.reason)
    Assert-True ([Math]::Abs($fit.tau_h - 7.5) -lt 1e-6) ('tau was ' + $fit.tau_h)
    Assert-True ([Math]::Abs($fit.slope + (1.0 / 7.5)) -lt 1e-9) 'slope should be -1/7.5'
    Assert-True ($fit.r_squared -gt 0.999999) 'R^2 should be 1 for exact data'
    Assert-Equal 40 $fit.n
    # Exact data leaves no scatter, so the 2-sigma fit bound is essentially zero.
    Assert-True ($fit.tau_bound_h -lt 1e-5) ('bound was ' + $fit.tau_bound_h)
}

Test-Case 'Room summary on exact data finds one accepted window and tau 7.5 h' {
    $series = New-TestCoolingSeries -PointCount 40 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $labels = New-Object 'string[]' 40
    for ($index = 0; $index -lt 40; $index++) { $labels[$index] = 'p' + $index.ToString([System.Globalization.CultureInfo]::InvariantCulture) }
    $summary = Build-HeatMachineRoomSummary -Room 'kitchen' -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $series.Outside -RepeatabilityC 0.1 -TimeLabels $labels
    Assert-Equal 'kitchen' $summary.room
    Assert-Equal 'C' $summary.label
    Assert-True ($summary.inputs.Count -ge 2) 'a computed reading lists its inputs'
    Assert-Equal 1 $summary.accepted_count
    Assert-Equal 0 $summary.rejected_count
    Assert-True ([Math]::Abs($summary.tau_median_h - 7.5) -lt 1e-6) ('median was ' + $summary.tau_median_h)
    Assert-Equal 'p0' $summary.windows[0].start_text
    Assert-Equal 'p39' $summary.windows[0].end_text
    Assert-Match $summary.tau_text '^7\.5'
    Assert-Match $summary.bound_meaning '2 standard errors'
}

Test-Case 'Noisy deterministic series gives a 2-sigma bound that contains the true tau' {
    $series = New-TestCoolingSeries -PointCount 60 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0 -NoiseAmplitudeC 0.02 -Seed 12345
    $summary = Build-HeatMachineRoomSummary -Room 'bedroom' -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $series.Outside -RepeatabilityC 0.1
    Assert-Equal 1 $summary.accepted_count ([string]$summary.reason)
    $window = $summary.windows[0]
    Assert-True ($window.tau_bound_h -gt 1e-6) 'noisy data must carry a real bound'
    $lowerEdge = $window.tau_h - $window.tau_bound_h
    $upperEdge = $window.tau_h + $window.tau_bound_h
    Assert-True (($lowerEdge -le 7.5) -and ($upperEdge -ge 7.5)) ('bound ' + $lowerEdge + ' .. ' + $upperEdge + ' misses 7.5')
}

Test-Case 'Bound coverage over 20 fixed seeds is at least 17 of 20 (about 95 percent expected)' {
    $containedCount = 0
    for ($seed = 1; $seed -le 20; $seed++) {
        $series = New-TestCoolingSeries -PointCount 60 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0 -NoiseAmplitudeC 0.02 -Seed ($seed * 7919)
        $excessValues = New-Object 'double[]' 60
        for ($index = 0; $index -lt 60; $index++) { $excessValues[$index] = $series.Room[$index] - $series.Outside[$index] }
        $fit = Measure-HeatMachineCoolingFit -Times $series.Times -Excess $excessValues
        if ($fit.valid -and ([Math]::Abs($fit.tau_h - 7.5) -le $fit.tau_bound_h)) { $containedCount++ }
    }
    Assert-True ($containedCount -ge 17) ('only ' + $containedCount + ' of 20 contained the true tau')
}

Test-Case 'A slowly warming segment is rejected with a reason and gives no tau' {
    # Room rises 0.01 C per step: under the 0.05 C repeatability, so one run, but the excess grows.
    $pointCount = 30
    $timeValues = New-Object 'double[]' $pointCount
    $roomValues = New-Object 'double[]' $pointCount
    $outsideValues = New-Object 'double[]' $pointCount
    for ($index = 0; $index -lt $pointCount; $index++) {
        $timeValues[$index] = $index * $testStepHours
        $roomValues[$index] = 18.0 + (0.01 * $index)
        $outsideValues[$index] = 5.0
    }
    $summary = Build-HeatMachineRoomSummary -Room 'attic' -Times $timeValues -RoomCelsius $roomValues `
        -OutsideCelsius $outsideValues -RepeatabilityC 0.05
    Assert-Equal 0 $summary.accepted_count
    Assert-Equal 1 $summary.rejected_count
    Assert-Equal $null $summary.tau_median_h
    Assert-Match $summary.windows[0].reason_if_rejected 'slope is not negative'
    Assert-Match $summary.reason 'no cooling window accepted'
    Assert-Equal '--' $summary.tau_text
}

Test-Case 'A rise above the repeatability bound ends a window and splits the run' {
    $first = New-TestCoolingSeries -PointCount 20 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $second = New-TestCoolingSeries -PointCount 20 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $timeValues = New-Object 'double[]' 40
    $roomValues = New-Object 'double[]' 40
    $outsideValues = New-Object 'double[]' 40
    for ($index = 0; $index -lt 20; $index++) {
        $timeValues[$index] = $index * $testStepHours
        $roomValues[$index] = $first.Room[$index]
        $outsideValues[$index] = 5.0
        $timeValues[$index + 20] = ($index + 20) * $testStepHours
        # second half restarts from 21 C: a jump of several degrees at index 20.
        $roomValues[$index + 20] = $second.Room[$index]
        $outsideValues[$index + 20] = 5.0
    }
    $windows = @(Find-HeatMachineCoolingWindows -Times $timeValues -RoomCelsius $roomValues `
        -OutsideCelsius $outsideValues -RepeatabilityC 0.1)
    Assert-Equal 2 $windows.Count
    Assert-Equal 0 $windows[0].start_index
    Assert-Equal 19 $windows[0].end_index
    Assert-Equal 20 $windows[1].start_index
    Assert-Equal 39 $windows[1].end_index
    Assert-Equal $null $windows[0].reason_if_rejected
}

Test-Case 'Too-short series gives no fit, no tau, and a reason' {
    $fitTwo = Measure-HeatMachineCoolingFit -Times @(0.0, 0.5) -Excess @(10.0, 9.0)
    Assert-False $fitTwo.valid
    Assert-Equal $null $fitTwo.tau_h
    Assert-Match $fitTwo.reason 'fewer than 3'

    $series = New-TestCoolingSeries -PointCount 10 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $windows = @(Find-HeatMachineCoolingWindows -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $series.Outside -RepeatabilityC 0.1)
    Assert-Equal 1 $windows.Count
    Assert-Match $windows[0].reason_if_rejected 'shorter than 18'

    $summary = Build-HeatMachineRoomSummary -Room 'hall' -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $series.Outside -RepeatabilityC 0.1
    Assert-Equal $null $summary.tau_median_h
    Assert-Match $summary.reason 'shorter than 18'
}

Test-Case 'No outside data gives no tau and says so' {
    $series = New-TestCoolingSeries -PointCount 40 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $missingOutside = New-Object 'double[]' 40
    for ($index = 0; $index -lt 40; $index++) { $missingOutside[$index] = [double]::NaN }
    $summary = Build-HeatMachineRoomSummary -Room 'cellar' -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $missingOutside -RepeatabilityC 0.1
    Assert-Equal $null $summary.tau_median_h
    Assert-Match $summary.reason 'no outside data'
    Assert-Equal 0 @($summary.windows).Count
}

Test-Case 'Outside gap in the middle ends the window (outside must exist at every point)' {
    $series = New-TestCoolingSeries -PointCount 40 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $series.Outside[20] = [double]::NaN
    $windows = @(Find-HeatMachineCoolingWindows -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $series.Outside -RepeatabilityC 0.1)
    Assert-Equal 2 $windows.Count
    Assert-Equal 19 $windows[0].end_index
    Assert-Equal 21 $windows[1].start_index
}

Test-Case 'Excess below the minimum ends a window' {
    # tau 2 h from 21 C to outside 5 C: excess falls under 2 C after about 4.2 h (25 points).
    $series = New-TestCoolingSeries -PointCount 60 -TauHours 2.0 -OutsideC 5.0 -StartC 21.0
    $windows = @(Find-HeatMachineCoolingWindows -Times $series.Times -RoomCelsius $series.Room `
        -OutsideCelsius $series.Outside -RepeatabilityC 0.1)
    Assert-Equal 1 $windows.Count
    Assert-True ($windows[0].end_index -lt 30) 'window must stop where excess falls under 2 C'
    $lastExcess = $series.Room[$windows[0].end_index] - 5.0
    Assert-True ($lastExcess -ge 2.0) 'every point in the window keeps the minimum excess'
}

Test-Case 'Ranking orders rooms by median tau ascending; ties and empty rooms get -- with reason' {
    $fast = New-TestCoolingSeries -PointCount 40 -TauHours 4.0 -OutsideC 5.0 -StartC 21.0
    $slow = New-TestCoolingSeries -PointCount 40 -TauHours 12.0 -OutsideC 5.0 -StartC 21.0
    $middle = New-TestCoolingSeries -PointCount 40 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $middleTwin = New-TestCoolingSeries -PointCount 40 -TauHours 7.5 -OutsideC 5.0 -StartC 21.0
    $summaryList = @(
        (Build-HeatMachineRoomSummary -Room 'slow room' -Times $slow.Times -RoomCelsius $slow.Room -OutsideCelsius $slow.Outside -RepeatabilityC 0.1),
        (Build-HeatMachineRoomSummary -Room 'fast room' -Times $fast.Times -RoomCelsius $fast.Room -OutsideCelsius $fast.Outside -RepeatabilityC 0.1),
        (Build-HeatMachineRoomSummary -Room 'empty room' -Times $fast.Times -RoomCelsius (New-Object 'double[]' 0) -OutsideCelsius (New-Object 'double[]' 0) -RepeatabilityC 0.1),
        (Build-HeatMachineRoomSummary -Room 'middle a' -Times $middle.Times -RoomCelsius $middle.Room -OutsideCelsius $middle.Outside -RepeatabilityC 0.1),
        (Build-HeatMachineRoomSummary -Room 'middle b' -Times $middleTwin.Times -RoomCelsius $middleTwin.Room -OutsideCelsius $middleTwin.Outside -RepeatabilityC 0.1)
    )
    $ranking = @(Build-HeatMachineRanking -Summaries $summaryList)
    Assert-Equal 5 $ranking.Count
    Assert-Equal 'fast room' $ranking[0].room
    Assert-Equal 1 $ranking[0].rank
    Assert-Equal '1' $ranking[0].rank_text
    # The two equal rooms are tied: order not known, so '--' with a reason.
    Assert-Equal '--' $ranking[1].rank_text
    Assert-Equal '--' $ranking[2].rank_text
    Assert-Match $ranking[1].reason 'tied with'
    Assert-Equal 'slow room' $ranking[3].room
    Assert-Equal 4 $ranking[3].rank
    Assert-Equal 'empty room' $ranking[4].room
    Assert-Equal '--' $ranking[4].rank_text
    Assert-Match $ranking[4].reason 'length'
}

Test-Case 'Source stays strictly 7-bit ASCII' {
    foreach ($fileName in @((Join-Path $chapterDir 'HeatMachine.ps1'), (Join-Path (Join-Path $chapterDir 'tests') 'HeatMachine.Tests.ps1'))) {
        $fileBytes = [System.IO.File]::ReadAllBytes($fileName)
        foreach ($byteValue in $fileBytes) {
            if ($byteValue -gt 127) { throw ('non-ASCII byte in ' + $fileName) }
        }
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
