<#
Script: 02-since-breakfast/tests/Breakfast.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/Breakfast.ps1 on hand-built series. Covers the breakfast
  target (before 08:15 means yesterday, at or after means today, empty or malformed means a
  reason), the breakfast-point finder (last reading at or before, 10-minute window edge,
  nothing before), the sensor repeatability (fewer than 30 quiet differences gives a null bound,
  a deterministic quiet-hours series gives 3 times the sample standard deviation computed here
  independently, differences outside 01:00-05:00, over 15 minutes apart, or with a NaN end are
  ignored, the sensor step floors the bound), and every verdict of Build-BreakfastAnswer
  (colder, warmer, no change with the exact edge, yesterday wording, missing breakfast reading,
  missing bound, an injected -Repeatability used instead of measuring, the bound's decimals in
  the text). Two replay tests run the answer on the real 40-row slice
  (fixtures/replay-slice.csv) for the kitchen sensor T1.
Inputs:
  Hand-built readings made with New-HouseReading (kind 'fixture' with observed_utc, and kind
  'replay' with recorded_local), and fixtures/replay-slice.csv. Fixture instants are built from
  local wall-clock times converted to UTC, so the tests pass in any time zone. Never touches a
  sensor, the live clock, or the network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and the exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; changes in kelvin-sized degrees. Times are local wall-clock DateTime values.
  The degree and plus-minus signs are built from code points (0x00B0, 0x00B1) so this file
  stays 7-bit ASCII.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$slicePath = Join-Path (Join-Path $PSScriptRoot 'fixtures') 'replay-slice.csv'

. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HouseReading.ps1')
. (Join-Path $appDir 'Breakfast.ps1')
. (Join-Path (Join-Path $appDir 'sources') 'ReplaySource.ps1')

Reset-TestSuite

$degreeUnit = ([string][char]0x00B0) + 'C'
$plusMinus = [string][char]0x00B1
$invariant = [System.Globalization.CultureInfo]::InvariantCulture

function ConvertTo-LocalStamp {
    <# Parses 'yyyy-MM-dd HH:mm' into a local wall-clock DateTime (Kind Unspecified). #>
    param([Parameter(Mandatory = $true)][string]$Text)
    return [DateTime]::ParseExact($Text, 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
}

function New-FixtureReading {
    <# A fixture house reading at a local wall-clock time (stored as the matching UTC instant). #>
    param([string]$LocalText, $Celsius)
    $localTime = ConvertTo-LocalStamp -Text $LocalText
    $utcInstant = [DateTime]::SpecifyKind($localTime, [System.DateTimeKind]::Local).ToUniversalTime()
    return (New-HouseReading -Room 'kitchen' -Sensor 'T1' -Quantity 'air' -Celsius $Celsius -UncertaintyReason 'accuracy not stated by source' `
            -Label 'S' -Source 'fixture' -Kind 'fixture' -ObservedUtc $utcInstant)
}

function New-ReplayFixtureReading {
    <# A replay house reading with a recorded local time text. #>
    param([string]$LocalText, $Celsius)
    return (New-HouseReading -Room 'kitchen' -Sensor 'T1' -Quantity 'air' -Celsius $Celsius -UncertaintyReason 'accuracy not stated by source' `
            -Label 'S' -Source 'REPLAY . test' -Kind 'replay' -RecordedLocal ($LocalText + ':00'))
}

function New-QuietArrays {
    <#
    Builds a quiet-hours test series: 5-minute steps from 01:00 to 04:55 (48 points, 47
    successive differences, all inside the quiet hours). Values follow a fixed pattern.
    #>
    $startTime = ConvertTo-LocalStamp -Text '2026-06-10 01:00'
    $times = New-Object 'DateTime[]' 48
    $values = New-Object 'double[]' 48
    for ($pointIndex = 0; $pointIndex -lt 48; $pointIndex++) {
        $times[$pointIndex] = $startTime.AddMinutes(5 * $pointIndex)
        $values[$pointIndex] = 20.0 + 0.1 * (($pointIndex * 7) % 5) + 0.05 * (($pointIndex * 3) % 4)
    }
    return @{ times = $times; values = $values }
}

function Get-IndependentBound {
    <# Independent 3-sigma of successive differences (sample std dev, n - 1) over the given pairs. #>
    param([double[]]$Values, [int[]]$FromIndex)
    $differences = New-Object System.Collections.Generic.List[double]
    foreach ($index in $FromIndex) { $differences.Add($Values[$index] - $Values[$index - 1]) }
    $sum = 0.0
    foreach ($difference in $differences) { $sum += $difference }
    $mean = $sum / $differences.Count
    $squares = 0.0
    foreach ($difference in $differences) { $squares += [Math]::Pow($difference - $mean, 2) }
    return (3.0 * [Math]::Sqrt($squares / ($differences.Count - 1)))
}

$noBound = @{ bound_c = $null; reason = 'too few quiet readings (0 of 30)'; inputs = @('x') }
$boundOneTenth = @{ bound_c = 0.1; reason = ''; inputs = @('x') }

# ---- Get-BreakfastTargetLocal --------------------------------------------------------------

Test-Case 'Get-BreakfastTargetLocal: now before 08:15 targets yesterday' {
    $result = Get-BreakfastTargetLocal -NowLocal (ConvertTo-LocalStamp '2026-06-10 08:14') -BreakfastTime '08:15'
    Assert-Equal 'yesterday' $result.which
    Assert-Equal (ConvertTo-LocalStamp '2026-06-09 08:15') $result.target
    Assert-Equal '' $result.reason
}

Test-Case 'Get-BreakfastTargetLocal: now at 08:15 and after targets today' {
    $atTime = Get-BreakfastTargetLocal -NowLocal (ConvertTo-LocalStamp '2026-06-10 08:15') -BreakfastTime '08:15'
    Assert-Equal 'today' $atTime.which 'at'
    Assert-Equal (ConvertTo-LocalStamp '2026-06-10 08:15') $atTime.target 'at target'
    $after = Get-BreakfastTargetLocal -NowLocal (ConvertTo-LocalStamp '2026-06-10 23:59') -BreakfastTime '08:15'
    Assert-Equal 'today' $after.which 'after'
    Assert-Equal (ConvertTo-LocalStamp '2026-06-10 08:15') $after.target 'after target'
}

Test-Case 'Get-BreakfastTargetLocal: an empty or blank breakfast time gives no target and the reason' {
    foreach ($blank in @('', '   ')) {
        $result = Get-BreakfastTargetLocal -NowLocal (ConvertTo-LocalStamp '2026-06-10 12:00') -BreakfastTime $blank
        Assert-True ($null -eq $result.target) 'target must be null'
        Assert-Equal 'breakfast time not set' $result.reason
    }
}

Test-Case 'Get-BreakfastTargetLocal: a bad format gives no target and a reason naming the text' {
    foreach ($bad in @('8am', '25:00', '8:15 pm', 'soon')) {
        $result = Get-BreakfastTargetLocal -NowLocal (ConvertTo-LocalStamp '2026-06-10 12:00') -BreakfastTime $bad
        Assert-True ($null -eq $result.target) ("target must be null for '$bad'")
        Assert-Match $result.reason 'is not HH:mm' ("reason for '$bad'")
        Assert-True ($result.reason.Contains($bad)) ("reason names '$bad'")
    }
}

# ---- Find-BreakfastPoint -------------------------------------------------------------------

Test-Case 'Find-BreakfastPoint: returns the last point at or before the target' {
    $series = ConvertTo-BreakfastSeries -Readings @(
        (New-FixtureReading '2026-06-10 08:00' 19.0),
        (New-FixtureReading '2026-06-10 08:05' 19.5),
        (New-FixtureReading '2026-06-10 08:20' 21.0))
    $between = Find-BreakfastPoint -Series $series -TargetLocal (ConvertTo-LocalStamp '2026-06-10 08:10')
    Assert-Equal 19.5 $between.point.celsius 'between'
    Assert-Equal '' $between.reason
    $exact = Find-BreakfastPoint -Series $series -TargetLocal (ConvertTo-LocalStamp '2026-06-10 08:05')
    Assert-Equal 19.5 $exact.point.celsius 'exact hit'
}

Test-Case 'Find-BreakfastPoint: exactly 10 minutes before the target is accepted' {
    $series = ConvertTo-BreakfastSeries -Readings @((New-FixtureReading '2026-06-10 08:00' 19.0))
    $result = Find-BreakfastPoint -Series $series -TargetLocal (ConvertTo-LocalStamp '2026-06-10 08:10')
    Assert-Equal 19.0 $result.point.celsius
    Assert-Equal '' $result.reason
}

Test-Case 'Find-BreakfastPoint: 11 minutes before the target gives no point and a window reason' {
    $series = ConvertTo-BreakfastSeries -Readings @((New-FixtureReading '2026-06-10 08:00' 19.0))
    $result = Find-BreakfastPoint -Series $series -TargetLocal (ConvertTo-LocalStamp '2026-06-10 08:11')
    Assert-True ($null -eq $result.point) 'point must be null'
    Assert-Match $result.reason 'no reading within 10 min of 08:11'
}

Test-Case 'Find-BreakfastPoint: nothing at or before the target gives no point and a reason' {
    $series = ConvertTo-BreakfastSeries -Readings @((New-FixtureReading '2026-06-10 08:20' 19.0))
    $result = Find-BreakfastPoint -Series $series -TargetLocal (ConvertTo-LocalStamp '2026-06-10 08:10')
    Assert-True ($null -eq $result.point) 'point must be null'
    Assert-Equal 'no reading at or before 08:10' $result.reason
    $empty = Find-BreakfastPoint -Series @() -TargetLocal (ConvertTo-LocalStamp '2026-06-10 08:10')
    Assert-True ($null -eq $empty.point) 'empty series gives null'
    Assert-Equal 'no reading at or before 08:10' $empty.reason 'empty reason'
}

Test-Case 'ConvertTo-BreakfastSeries: unknown values are gaps, order is by time, replay and fixture both read' {
    $unknown = New-HouseReading -Room 'kitchen' -Sensor 'T1' -Quantity 'air' -Reason 'no value in the recording' -Label 'S' -Source 'REPLAY . test' -Kind 'replay' -RecordedLocal '2026-06-10 08:05:00'
    $series = @(ConvertTo-BreakfastSeries -Readings @(
        (New-ReplayFixtureReading '2026-06-10 08:10' 3.0),
        $unknown,
        (New-ReplayFixtureReading '2026-06-10 08:00' 1.0)))
    Assert-Equal 2 @($series).Count 'unknown dropped'
    Assert-Equal 1.0 $series[0].celsius 'first by time'
    Assert-Equal 3.0 $series[1].celsius 'second by time'
    $fixtureSeries = @(ConvertTo-BreakfastSeries -Readings @((New-FixtureReading '2026-06-10 09:30' 7.0)))
    Assert-Equal (ConvertTo-LocalStamp '2026-06-10 09:30') $fixtureSeries[0].time 'fixture local time round trip'
}

# ---- Measure-SensorRepeatabilityFromArrays -------------------------------------------------

Test-Case 'Measure-SensorRepeatabilityFromArrays: fewer than 30 quiet differences gives a null bound' {
    $startTime = ConvertTo-LocalStamp '2026-06-10 01:00'
    $times = New-Object 'DateTime[]' 11
    $values = New-Object 'double[]' 11
    for ($pointIndex = 0; $pointIndex -lt 11; $pointIndex++) {
        $times[$pointIndex] = $startTime.AddMinutes(10 * $pointIndex)
        $values[$pointIndex] = 20.0 + 0.1 * ($pointIndex % 2)
    }
    $result = Measure-SensorRepeatabilityFromArrays -Times $times -Values $values
    Assert-True ($null -eq $result.bound_c) 'bound must be null'
    Assert-Match $result.reason 'too few quiet readings'
    Assert-Equal 10 $result.differences 'differences'
    Assert-Equal 'C' $result.label
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: empty input gives a null bound and zero differences' {
    $result = Measure-SensorRepeatabilityFromArrays -Times ([DateTime[]]@()) -Values ([double[]]@())
    Assert-True ($null -eq $result.bound_c) 'bound must be null'
    Assert-Equal 0 $result.differences
    Assert-Match $result.reason 'too few quiet readings \(0 of 30\)'
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: a quiet series gives 3 times the sample std dev of its differences' {
    $arrays = New-QuietArrays
    $result = Measure-SensorRepeatabilityFromArrays -Times $arrays.times -Values $arrays.values
    Assert-Equal 47 $result.differences 'differences'
    $expected = Get-IndependentBound -Values $arrays.values -FromIndex (1..47)
    Assert-True ([Math]::Abs($expected - $result.bound_raw_c) -lt 1e-9) "bound expected $expected, got $($result.bound_raw_c)"
    Assert-Equal 0.8 $result.bound_c "the bound is rounded up at its own decimals"
    Assert-True ([Math]::Abs($result.bound_raw_c - 3.0 * $result.sigma_c) -lt 1e-12) 'bound is 3 sigma'
    Assert-Equal '' $result.reason
    Assert-True (@($result.inputs | Where-Object { $_ -match '3 standard deviations' }).Count -eq 1) 'inputs name the 3 sigma convention'
    Assert-True (@($result.inputs | Where-Object { $_ -match 'does not cover drift' }).Count -eq 1) 'inputs name the drift limit'
    Assert-True (@($result.inputs | Where-Object { $_ -match 'floored' }).Count -eq 0) 'no floor note without a floor'
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: differences outside 01:00-05:00 are ignored' {
    $arrays = New-QuietArrays
    # Wild points before 01:00 (00:40, 00:50) and from 05:00 on (05:00, 05:10, 12:00).
    $allTimes = New-Object 'DateTime[]' 53
    $allValues = New-Object 'double[]' 53
    $allTimes[0] = ConvertTo-LocalStamp '2026-06-10 00:40'; $allValues[0] = 35.0
    $allTimes[1] = ConvertTo-LocalStamp '2026-06-10 00:50'; $allValues[1] = 5.0
    for ($pointIndex = 0; $pointIndex -lt 48; $pointIndex++) {
        $allTimes[$pointIndex + 2] = $arrays.times[$pointIndex]
        $allValues[$pointIndex + 2] = $arrays.values[$pointIndex]
    }
    $allTimes[50] = ConvertTo-LocalStamp '2026-06-10 05:00'; $allValues[50] = 40.0
    $allTimes[51] = ConvertTo-LocalStamp '2026-06-10 05:05'; $allValues[51] = -10.0
    $allTimes[52] = ConvertTo-LocalStamp '2026-06-10 12:00'; $allValues[52] = 25.0
    $result = Measure-SensorRepeatabilityFromArrays -Times $allTimes -Values $allValues
    $baseline = Measure-SensorRepeatabilityFromArrays -Times $arrays.times -Values $arrays.values
    Assert-Equal 47 $result.differences 'differences'
    Assert-True ([Math]::Abs($baseline.bound_c - $result.bound_c) -lt 1e-12) 'bound unchanged by outside points'
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: pairs more than 15 minutes apart are ignored, exactly 15 counts' {
    $arrays = New-QuietArrays
    # Dropping points 20 and 21 leaves one 15-minute pair (counts); dropping 20, 21 and 22 leaves
    # one 20-minute pair (ignored). 48 points give 47 pairs; each dropped point removes one
    # pair (45 and 44 left), and the 20-minute pair is then ignored (43).
    foreach ($case in @(@{ drop = @(20, 21); expected = 45; name = '15 minutes' }, @{ drop = @(20, 21, 22); expected = 43; name = '20 minutes' })) {
        $keptIndexes = @(0..47 | Where-Object { $case.drop -notcontains $_ })
        $caseTimes = New-Object 'DateTime[]' $keptIndexes.Count
        $caseValues = New-Object 'double[]' $keptIndexes.Count
        for ($keptIndex = 0; $keptIndex -lt $keptIndexes.Count; $keptIndex++) {
            $caseTimes[$keptIndex] = $arrays.times[$keptIndexes[$keptIndex]]
            $caseValues[$keptIndex] = $arrays.values[$keptIndexes[$keptIndex]]
        }
        $result = Measure-SensorRepeatabilityFromArrays -Times $caseTimes -Values $caseValues
        Assert-Equal $case.expected $result.differences $case.name
    }
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: a NaN value drops its two differences and nothing else' {
    $arrays = New-QuietArrays
    $withNan = [double[]]$arrays.values.Clone()
    $withNan[10] = [double]::NaN
    $result = Measure-SensorRepeatabilityFromArrays -Times $arrays.times -Values $withNan
    Assert-Equal 45 $result.differences 'differences'
    $kept = @(1..9) + @(12..47)
    $expected = Get-IndependentBound -Values $arrays.values -FromIndex $kept
    Assert-True ([Math]::Abs($expected - $result.bound_raw_c) -lt 1e-9) "bound expected $expected, got $($result.bound_raw_c)"
    Assert-False ([double]::IsNaN($result.bound_c)) 'bound is never NaN'
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: the sensor step floors a smaller bound and says so' {
    $startTime = ConvertTo-LocalStamp '2026-06-10 01:00'
    $times = New-Object 'DateTime[]' 48
    $values = New-Object 'double[]' 48
    for ($pointIndex = 0; $pointIndex -lt 48; $pointIndex++) {
        $times[$pointIndex] = $startTime.AddMinutes(5 * $pointIndex)
        $values[$pointIndex] = 20.0 + 0.01 * ($pointIndex % 2)
    }
    $unfloored = Measure-SensorRepeatabilityFromArrays -Times $times -Values $values
    Assert-True ($unfloored.bound_c -lt 0.1) 'measured bound is small'
    $floored = Measure-SensorRepeatabilityFromArrays -Times $times -Values $values -StepC 1
    Assert-Equal 1 $floored.bound_c 'bound floored at the step'
    Assert-True (@($floored.inputs | Where-Object { $_ -eq 'floored at the sensor step' }).Count -eq 1) 'inputs say floored'
    $stepBelow = Measure-SensorRepeatabilityFromArrays -Times $times -Values $values -StepC 0.001
    Assert-True ([Math]::Abs($stepBelow.bound_c - $unfloored.bound_c) -lt 1e-12) 'a step below the bound changes nothing'
    Assert-True (@($stepBelow.inputs | Where-Object { $_ -match 'floored' }).Count -eq 0) 'no floor note'
}

Test-Case 'Measure-SensorRepeatabilityFromArrays: a flat quiet series with no step gives no bound and says why' {
    $startTime = ConvertTo-LocalStamp '2026-06-10 01:00'
    $times = New-Object 'DateTime[]' 48
    $values = New-Object 'double[]' 48
    for ($pointIndex = 0; $pointIndex -lt 48; $pointIndex++) {
        $times[$pointIndex] = $startTime.AddMinutes(5 * $pointIndex)
        $values[$pointIndex] = 20.0
    }
    $result = Measure-SensorRepeatabilityFromArrays -Times $times -Values $values
    Assert-True ($null -eq $result.bound_c) 'bound must be null'
    Assert-Match $result.reason 'no spread in quiet hours'
    $withStep = Measure-SensorRepeatabilityFromArrays -Times $times -Values $values -StepC 1
    Assert-Equal 1 $withStep.bound_c 'a known step gives the floor'
}

Test-Case 'Measure-SensorRepeatability: the series wrapper agrees with the array form' {
    $arrays = New-QuietArrays
    $readings = New-Object System.Collections.Generic.List[object]
    for ($pointIndex = 0; $pointIndex -lt 48; $pointIndex++) {
        $readings.Add((New-ReplayFixtureReading ($arrays.times[$pointIndex].ToString('yyyy-MM-dd HH:mm', $invariant)) $arrays.values[$pointIndex]))
    }
    $series = ConvertTo-BreakfastSeries -Readings $readings.ToArray()
    $viaSeries = Measure-SensorRepeatability -Series $series
    $viaArrays = Measure-SensorRepeatabilityFromArrays -Times $arrays.times -Values $arrays.values
    Assert-True ([Math]::Abs($viaSeries.bound_c - $viaArrays.bound_c) -lt 1e-12) 'same bound'
}

# ---- Build-BreakfastAnswer -----------------------------------------------------------------

function New-AnswerReadings {
    <# Breakfast reading at 08:10 and now reading at 10:00 on 2026-06-10, as fixture readings. #>
    param([double]$BreakfastC, [double]$NowC)
    return @((New-FixtureReading '2026-06-10 08:10' $BreakfastC), (New-FixtureReading '2026-06-10 10:00' $NowC))
}

Test-Case 'Build-BreakfastAnswer: colder when the change is below minus the bound, text uses the bound decimals' {
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 18.2) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal 'colder' $answer.verdict
    Assert-True ([Math]::Abs($answer.change_c + 1.8) -lt 1e-9) 'change is -1.8'
    Assert-Equal 0.1 $answer.bound_c
    Assert-Equal 'today' $answer.which_breakfast
    Assert-Equal '2026-06-10 08:10' $answer.breakfast_time
    Assert-Equal '2026-06-10 10:00' $answer.now_time
    Assert-Equal "1.8 $degreeUnit colder than at 08:10 $plusMinus 0.1 $degreeUnit" $answer.text
    Assert-Equal 'C' $answer.label
}

Test-Case 'Build-BreakfastAnswer: warmer when the change is above the bound' {
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 21.5) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal 'warmer' $answer.verdict
    Assert-Equal "1.5 $degreeUnit warmer than at 08:10 $plusMinus 0.1 $degreeUnit" $answer.text
}

Test-Case 'Build-BreakfastAnswer: |change| equal to the bound is no change; just beyond it is colder or warmer' {
    $bound = @{ bound_c = 0.5; reason = ''; inputs = @('x') }
    $now = ConvertTo-LocalStamp '2026-06-10 10:05'
    $edgeCold = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 19.5) -NowLocal $now -BreakfastTime '08:10' -Repeatability $bound
    Assert-Equal 'no change' $edgeCold.verdict 'cold edge'
    Assert-Match $edgeCold.text '^no change larger than ' 'cold edge text'
    Assert-Match $edgeCold.text 'since 08:10$' 'cold edge text end'
    $edgeWarm = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 20.5) -NowLocal $now -BreakfastTime '08:10' -Repeatability $bound
    Assert-Equal 'no change' $edgeWarm.verdict 'warm edge'
    $justCold = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 19.25) -NowLocal $now -BreakfastTime '08:10' -Repeatability $bound
    Assert-Equal 'colder' $justCold.verdict 'just colder'
    $justWarm = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 20.75) -NowLocal $now -BreakfastTime '08:10' -Repeatability $bound
    Assert-Equal 'warmer' $justWarm.verdict 'just warmer'
    $same = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 20.0) -NowLocal $now -BreakfastTime '08:10' -Repeatability $bound
    Assert-Equal 'no change' $same.verdict 'identical'
}

Test-Case 'Build-BreakfastAnswer: now before breakfast time compares with yesterday and says so' {
    $readings = @((New-FixtureReading '2026-06-09 08:10' 20.0), (New-FixtureReading '2026-06-10 07:00' 18.2))
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings $readings -NowLocal (ConvertTo-LocalStamp '2026-06-10 07:05') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal 'yesterday' $answer.which_breakfast
    Assert-Equal 'colder' $answer.verdict
    Assert-Equal '2026-06-09 08:10' $answer.breakfast_time
    Assert-Equal "1.8 $degreeUnit colder than at 08:10 yesterday $plusMinus 0.1 $degreeUnit" $answer.text
    $quiet = Build-BreakfastAnswer -Room 'kitchen' -Readings @((New-FixtureReading '2026-06-09 08:10' 20.0), (New-FixtureReading '2026-06-10 07:00' 20.05)) -NowLocal (ConvertTo-LocalStamp '2026-06-10 07:05') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal 'no change' $quiet.verdict 'no change yesterday'
    Assert-Match $quiet.text 'since 08:10 yesterday$' 'no change yesterday wording'
}

Test-Case 'Build-BreakfastAnswer: a missing breakfast reading gives -- with the reason' {
    $readings = @((New-FixtureReading '2026-06-10 10:00' 18.2))
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings $readings -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal '--' $answer.verdict
    Assert-True ($null -eq $answer.change_c) 'change must be null'
    Assert-Equal 'no reading at or before 08:10' $answer.reason
    Assert-Equal '-- (no reading at or before 08:10)' $answer.text
    $gap = Build-BreakfastAnswer -Room 'kitchen' -Readings @((New-FixtureReading '2026-06-10 07:50' 20.0), (New-FixtureReading '2026-06-10 10:00' 18.2)) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal '--' $gap.verdict 'window gap verdict'
    Assert-Match $gap.reason 'no reading within 10 min of 08:10' 'window gap reason'
}

Test-Case 'Build-BreakfastAnswer: breakfast stays on the target day across midnight, and a missing yesterday breakfast says yesterday' {
    $crossMidnight = Build-BreakfastAnswer -Room 'kitchen' -Readings @((New-FixtureReading '2026-06-09 23:58' 20.0), (New-FixtureReading '2026-06-10 09:00' 18.0)) -NowLocal (ConvertTo-LocalStamp '2026-06-10 09:00') -BreakfastTime '00:05' -Repeatability $boundOneTenth
    Assert-Equal '--' $crossMidnight.verdict 'prior-day reading rejected'
    Assert-Equal 'no reading at or before 00:05' $crossMidnight.reason

    $missingYesterday = Build-BreakfastAnswer -Room 'kitchen' -Readings @((New-FixtureReading '2026-06-10 06:55' 18.2)) -NowLocal (ConvertTo-LocalStamp '2026-06-10 07:00') -BreakfastTime '08:15' -Repeatability $boundOneTenth
    Assert-Equal '--' $missingYesterday.verdict 'missing yesterday verdict'
    Assert-Equal 'no reading at or before 08:15 yesterday' $missingYesterday.reason
    Assert-Equal '-- (no reading at or before 08:15 yesterday)' $missingYesterday.text

    $gapYesterday = Build-BreakfastAnswer -Room 'kitchen' -Readings @((New-FixtureReading '2026-06-09 07:50' 20.0), (New-FixtureReading '2026-06-10 06:55' 18.2)) -NowLocal (ConvertTo-LocalStamp '2026-06-10 07:00') -BreakfastTime '08:15' -Repeatability $boundOneTenth
    Assert-Equal '--' $gapYesterday.verdict 'yesterday gap verdict'
    Assert-Equal 'no reading within 10 min of 08:15 yesterday' $gapYesterday.reason
}

Test-Case 'Build-BreakfastAnswer: no current reading and no breakfast time each give -- with a reason' {
    $stale = Build-BreakfastAnswer -Room 'kitchen' -Readings @((New-FixtureReading '2026-06-10 08:10' 20.0)) -NowLocal (ConvertTo-LocalStamp '2026-06-10 12:00') -BreakfastTime '08:10' -Repeatability $boundOneTenth
    Assert-Equal '--' $stale.verdict 'stale now'
    Assert-Match $stale.reason '^no current reading: no reading within 10 min of 12:00' 'stale reason'
    $unset = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 18.2) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '' -Repeatability $boundOneTenth
    Assert-Equal '--' $unset.verdict 'unset verdict'
    Assert-Equal 'breakfast time not set' $unset.reason 'unset reason'
    Assert-Equal '-- (breakfast time not set)' $unset.text 'unset text'
}

Test-Case 'Build-BreakfastAnswer: a missing bound gives -- with the no change bound reason, change not claimed' {
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 18.2) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $noBound
    Assert-Equal '--' $answer.verdict
    Assert-True ($null -eq $answer.change_c) 'change must be null'
    Assert-True ($null -eq $answer.bound_c) 'bound must be null'
    Assert-Equal 'no change bound: too few quiet readings (0 of 30)' $answer.reason
    Assert-Equal '-- (no change bound: too few quiet readings (0 of 30))' $answer.text
    Assert-True ($answer.inputs -contains 'x') 'inputs carry the bound inputs'
}

Test-Case 'Build-BreakfastAnswer: without -Repeatability it measures from the readings (too few quiet readings here)' {
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 18.2) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10'
    Assert-Equal '--' $answer.verdict
    Assert-Match $answer.reason '^no change bound: too few quiet readings'
    Assert-Equal 0 $answer.repeatability.differences
}

Test-Case 'Build-BreakfastAnswer: a passed -Repeatability is used as is and the same object is returned' {
    $custom = @{ bound_c = 0.3; reason = ''; inputs = @('measured elsewhere') }
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 19.0) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $custom
    Assert-Equal 0.3 $answer.bound_c
    Assert-True ([object]::ReferenceEquals($custom, $answer.repeatability)) 'repeatability object passed through'
    Assert-True ($answer.inputs -contains 'measured elsewhere') 'its inputs are listed'
    Assert-Equal "1.0 $degreeUnit colder than at 08:10 $plusMinus 0.3 $degreeUnit" $answer.text
}

Test-Case 'Build-BreakfastAnswer: -RepeatabilitySeries is measured instead of the readings, and StepC floors it' {
    $arrays = New-QuietArrays
    $longReadings = New-Object System.Collections.Generic.List[object]
    for ($pointIndex = 0; $pointIndex -lt 48; $pointIndex++) {
        $longReadings.Add((New-FixtureReading ($arrays.times[$pointIndex].ToString('yyyy-MM-dd HH:mm', $invariant)) $arrays.values[$pointIndex]))
    }
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 18.2) -RepeatabilitySeries $longReadings.ToArray() -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10'
    $expected = Get-IndependentBound -Values $arrays.values -FromIndex (1..47)
    Assert-True ([Math]::Abs((Get-TangoBoundRoundedUp -Bound $expected) - $answer.bound_c) -lt 1e-9) 'bound from the longer series, rounded up'
    Assert-Equal 'colder' $answer.verdict
    $floored = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 18.2) -RepeatabilitySeries $longReadings.ToArray() -StepC 1 -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10'
    Assert-Equal 1 $floored.bound_c 'floored bound'
    Assert-True ($floored.inputs -contains 'floored at the sensor step') 'floor listed in inputs'
}

Test-Case 'Build-BreakfastAnswer: the bound drives the text decimals (1 gives no decimals)' {
    $one = @{ bound_c = 1.0; reason = ''; inputs = @('x') }
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings (New-AnswerReadings 20.0 17.2) -NowLocal (ConvertTo-LocalStamp '2026-06-10 10:05') -BreakfastTime '08:10' -Repeatability $one
    Assert-Equal 'colder' $answer.verdict
    Assert-Equal "3 $degreeUnit colder than at 08:10 $plusMinus 1 $degreeUnit" $answer.text
}

# ---- replay slice --------------------------------------------------------------------------

Test-Case 'replay slice: kitchen T1 at 2016-01-12 11:30 is warmer than at 08:10, change 0.2 within bound 0.1' {
    $table = ConvertFrom-ReplayCsvLines -Lines ([System.IO.File]::ReadAllLines($slicePath))
    Assert-Equal 40 $table.count 'rows'
    $readings = @(Build-ReplayReadings -Table $table -FirstIndex 0 -LastIndex 39 -Columns @('T1'))
    Assert-Equal 40 $readings.Count 'T1 readings'
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings $readings -NowLocal (ConvertTo-LocalStamp '2016-01-12 11:30') -BreakfastTime '08:10' -Repeatability @{ bound_c = 0.1; reason = ''; inputs = @('x') }
    Assert-Equal 'warmer' $answer.verdict
    Assert-Equal 'today' $answer.which_breakfast
    Assert-Equal '2016-01-12 08:10' $answer.breakfast_time
    Assert-Equal '2016-01-12 11:30' $answer.now_time
    Assert-Equal 19.79 $answer.breakfast_c 'breakfast value from the data'
    Assert-Equal 20.0 $answer.now_c 'now value from the data'
    Assert-Equal 0.2 ([Math]::Round($answer.change_c, 1)) 'change rounded to 0.2'
    Assert-Equal "0.2 $degreeUnit warmer than at 08:10 $plusMinus 0.1 $degreeUnit" $answer.text
}

Test-Case 'replay slice: the slice has no quiet hours, so measuring its own bound gives -- (never an invented bound)' {
    $table = ConvertFrom-ReplayCsvLines -Lines ([System.IO.File]::ReadAllLines($slicePath))
    $readings = @(Build-ReplayReadings -Table $table -FirstIndex 0 -LastIndex 39 -Columns @('T1'))
    $answer = Build-BreakfastAnswer -Room 'kitchen' -Readings $readings -NowLocal (ConvertTo-LocalStamp '2016-01-12 11:30') -BreakfastTime '08:10'
    Assert-Equal '--' $answer.verdict
    Assert-Match $answer.reason '^no change bound: too few quiet readings \(0 of 30\)$'
    $viaArrays = Measure-SensorRepeatabilityFromArrays -Times $table.times -Values $table.columns['T1']
    Assert-Equal 0 $viaArrays.differences 'array form agrees'
    Assert-True ($null -eq $viaArrays.bound_c) 'array form bound null'
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
