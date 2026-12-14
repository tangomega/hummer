<#
Script: 02-since-breakfast/tests/Prints.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/Prints.ps1: builds the daily fridge chart and the weekly
  almanac from (a) a small hand-made 'fixture' readings array with a deliberate gap and (b) the
  real replay day 2016-01-12 and the replay week from the trimmed recording, then checks the
  rules the pages must keep: the REPLAY first line only for replay, a gap breaks the line, no
  NaN or Infinity text, every room present with outside last, no scripts, no requests, a
  breakfast marker, UTF-8 saving without a byte-order mark, 7-bit ASCII sources, and the replay
  samples writer taking no invented breakfast time (it must be given; empty prints '--').
Inputs:
  Hand-made readings built here (local times converted to UTC, so the tests do not depend on the
  machine's time zone), and 02-since-breakfast/data/replay/uci-appliances-energy-2016.csv.
  No live sensors, no live clock, no network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; times are local wall-clock.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7.
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path $chapterDir 'Breakfast.ps1')
. (Join-Path (Join-Path $chapterDir 'sources') 'ReplaySource.ps1')
. (Join-Path $chapterDir 'Prints.ps1')

Reset-TestSuite

$replayCsvPath = Join-Path (Join-Path (Join-Path $chapterDir 'data') 'replay') 'uci-appliances-energy-2016.csv'

function New-FixtureReading {
    <#
    What it does:
      One fixture reading at a LOCAL wall-clock time (converted to UTC for the reading, which is
      how live and fixture rows carry time).
    Inputs:
      Room, Quantity, Sensor, Celsius (or $null for a gap with a reason), Hour, Minute, Day.
    Outputs:
      A New-HouseReading hashtable with kind 'fixture'.
    #>
    param([string]$Room, [string]$Quantity, [string]$Sensor, $Celsius, [int]$Hour, [int]$Minute, [int]$Day = 12)
    $localTime = New-Object DateTime 2016, 1, $Day, $Hour, $Minute, 0, ([DateTimeKind]::Local)
    $missingReason = ''
    if ($null -eq $Celsius) { $missingReason = 'fixture: sensor did not answer' }
    return (New-HouseReading -Room $Room -Sensor $Sensor -Quantity $Quantity -Celsius $Celsius `
            -UncertaintyReason 'fixture: no stated bound' -Reason $missingReason -Label 'M' `
            -Source 'hand-made fixture' -Kind 'fixture' -ObservedUtc $localTime.ToUniversalTime())
}

function New-FixtureDay {
    <#
    What it does:
      A small hand-made day: kitchen (with a one-hour hole and one missing value), bedroom
      (unbroken) and one outside sensor (unbroken), a reading every 10 minutes from 07:00 to 12:00.
    Inputs:
      Day [int] day of January 2016.
    Outputs:
      [object[]] readings.
    #>
    param([int]$Day = 12)
    $readingList = New-Object System.Collections.Generic.List[object]
    for ($minuteOfDay = 7 * 60; $minuteOfDay -le 12 * 60; $minuteOfDay += 10) {
        $hourValue = [int][Math]::Floor($minuteOfDay / 60)
        $minuteValue = $minuteOfDay % 60
        $stepCount = ($minuteOfDay - 420) / 10.0
        # The kitchen has no readings from 09:10 to 10:20 (a hole of an hour and a half).
        $inKitchenHole = ($minuteOfDay -gt 9 * 60 + 0) -and ($minuteOfDay -lt 10 * 60 + 30)
        if (-not $inKitchenHole) {
            $kitchenValue = 19.0 + (0.01 * $stepCount)
            $readingList.Add((New-FixtureReading -Room 'kitchen' -Quantity 'air' -Sensor 'K1' -Celsius $kitchenValue -Hour $hourValue -Minute $minuteValue -Day $Day))
        }
        $readingList.Add((New-FixtureReading -Room 'bedroom' -Quantity 'air' -Sensor 'B1' -Celsius (17.5 - (0.005 * $stepCount)) -Hour $hourValue -Minute $minuteValue -Day $Day))
        $readingList.Add((New-FixtureReading -Room 'garden' -Quantity 'outside air' -Sensor 'G1' -Celsius (4.0 + (0.02 * $stepCount)) -Hour $hourValue -Minute $minuteValue -Day $Day))
    }
    return $readingList.ToArray()
}

function Get-TextCount {
    <# Counts non-overlapping occurrences of a literal text. #>
    param([string]$Text, [string]$Needle)
    $foundCount = 0
    $searchFrom = 0
    while ($true) {
        $foundIndex = $Text.IndexOf($Needle, $searchFrom, [System.StringComparison]::Ordinal)
        if ($foundIndex -lt 0) { break }
        $foundCount++
        $searchFrom = $foundIndex + $Needle.Length
    }
    return $foundCount
}

function Assert-PageIsClean {
    <#
    What it does:
      The checks every page must pass: no NaN or Infinity text, no script, no external request,
      ASCII only, A4 page rule, one document.
    Inputs:
      Html [string].
    Outputs:
      none; throws on the first failure.
    #>
    param([string]$Html)
    Assert-NotMatch -Text $Html -Pattern '(?i)\bNaN\b|Infinity|1\.#' -Message 'NaN or Infinity text'
    Assert-NotMatch -Text $Html -Pattern '(?i)<script' -Message 'script tag'
    Assert-NotMatch -Text $Html -Pattern '(?i)src="http|src=.http|@import|url\(\s*[''"]?http|href="http|href=.http|<link|<iframe|<img|//fonts\.' -Message 'external request'
    Assert-NotMatch -Text $Html -Pattern '(?i)\son[a-z]+\s*=' -Message 'event handler attribute'
    foreach ($oneChar in $Html.ToCharArray()) {
        if ([int]$oneChar -gt 126 -or ([int]$oneChar -lt 32 -and $oneChar -ne "`n" -and $oneChar -ne "`r")) { throw ('non-ASCII or control character code ' + [int]$oneChar) }
    }
    Assert-Match -Text $Html -Pattern 'size: A4 portrait' -Message 'A4 page rule'
    Assert-Equal 1 (Get-TextCount -Text $Html -Needle '</html>') 'one document'
}

$fixtureRepeatability = @{
    'kitchen|K1' = @{ bound_c = 0.2; reason = ''; inputs = @('fixture bound') }
    'garden|G1'  = @{ bound_c = 0.2; reason = ''; inputs = @('fixture bound') }
    # bedroom|B1 is left out on purpose: its change must print '--' with a reason.
}

$fixtureReadings = New-FixtureDay -Day 12
$fixtureFridge = Build-DailyFridgeChartHtml -Readings $fixtureReadings -DayLabel '2016-01-12 fixture' -BreakfastTime '08:15' -Repeatability $fixtureRepeatability -Version '0.1.0-test'
$fixtureAlmanac = Build-WeeklyAlmanacHtml -Readings $fixtureReadings -WeekLabel 'fixture week' -Version '0.1.0-test'

Test-Case 'fixture fridge: clean page, no REPLAY line, title and breakfast marker' {
    Assert-PageIsClean -Html $fixtureFridge
    Assert-False $fixtureFridge.Contains('REPLAY') 'fixture page must not say REPLAY'
    Assert-Match -Text $fixtureFridge -Pattern 'since breakfast \. 2016-01-12 fixture'
    Assert-Equal 3 (Get-TextCount -Text $fixtureFridge -Needle 'class="breakfast"') 'one breakfast line per panel'
    Assert-Match -Text $fixtureFridge -Pattern 'breakfast 08:15'
    Assert-Match -Text $fixtureFridge -Pattern 'absolute accuracy not stated by source; changes carry a measured bound'
}

Test-Case 'fixture fridge: every room present, outside last and labelled outside' {
    foreach ($roomName in @('kitchen', 'bedroom', 'garden')) { Assert-Match -Text $fixtureFridge -Pattern $roomName }
    Assert-Match -Text $fixtureFridge -Pattern 'outside: garden'
    Assert-True ($fixtureFridge.IndexOf('outside: garden') -gt $fixtureFridge.IndexOf('>bedroom<')) 'outside panel comes after the inside panels'
}

Test-Case 'fixture fridge: the kitchen hole breaks its line (4 polylines: 2 + 1 + 1)' {
    Assert-Equal 4 (Get-TextCount -Text $fixtureFridge -Needle '<polyline class="trace"') 'polyline count'
    Assert-Match -Text $fixtureFridge -Pattern '1 gaps'
}

Test-Case 'fixture fridge: bound text, no-change wording and unknown bound' {
    # garden rises 0.02 per step: 07:00 to 12:00 gives 3.0 C... the change since breakfast is
    # larger than 0.2, so it is a warmer, not a no-change.
    Assert-Match -Text $fixtureFridge -Pattern 'warmer than at 08:10|warmer than at 08:15'
    # bedroom has no bound passed: the page says so instead of inventing one.
    Assert-Match -Text $fixtureFridge -Pattern '-- \(no change bound: no measured bound passed for this sensor\)'
}

Test-Case 'fixture fridge: a change within the bound says no change larger than' {
    $flatReadings = @()
    for ($minuteOfDay = 7 * 60; $minuteOfDay -le 12 * 60; $minuteOfDay += 10) {
        $flatReadings += (New-FixtureReading -Room 'hall' -Quantity 'air' -Sensor 'H1' -Celsius 18.1 -Hour ([int][Math]::Floor($minuteOfDay / 60)) -Minute ($minuteOfDay % 60))
    }
    $flatHtml = Build-DailyFridgeChartHtml -Readings $flatReadings -DayLabel 'flat' -BreakfastTime '08:15' -Repeatability @{ 'hall|H1' = @{ bound_c = 0.3; reason = '' } } -Version 'x'
    Assert-Match -Text $flatHtml -Pattern 'no change larger than &#177; 0\.3 &#176;C since 08:10'
    Assert-PageIsClean -Html $flatHtml
}

Test-Case 'fixture fridge: no breakfast time means no marker and a stated reason' {
    $noBreakfastHtml = Build-DailyFridgeChartHtml -Readings $fixtureReadings -DayLabel 'none' -BreakfastTime '' -Repeatability $fixtureRepeatability -Version 'x'
    Assert-Equal 0 (Get-TextCount -Text $noBreakfastHtml -Needle 'class="breakfast"') 'no breakfast line'
    Assert-Match -Text $noBreakfastHtml -Pattern 'breakfast time not set'
    Assert-PageIsClean -Html $noBreakfastHtml
}

Test-Case 'fixture almanac: clean, no REPLAY, lows and highs with times, sun line, difference at 08:15' {
    Assert-PageIsClean -Html $fixtureAlmanac
    Assert-False $fixtureAlmanac.Contains('REPLAY') 'fixture almanac must not say REPLAY'
    Assert-Match -Text $fixtureAlmanac -Pattern 'sunrise and sunset</span><i></i><span class="v">-- \(location not set\)'
    foreach ($roomName in @('kitchen', 'bedroom', 'garden')) { Assert-Match -Text $fixtureAlmanac -Pattern $roomName }
    # kitchen day 12: lowest 19.0 at 07:00, highest 19.3 at 12:00 (steps 0..30 of 0.01).
    Assert-Match -Text $fixtureAlmanac -Pattern '19\.0 07:00'
    Assert-Match -Text $fixtureAlmanac -Pattern '19\.3 12:00'
    # kitchen at 08:10 = 19.0 + 0.01 * 7 = 19.07; garden at 08:10 = 4.0 + 0.02 * 7 = 4.14; 19.07 - 4.14 = 14.93 -> +14.9
    Assert-Match -Text $fixtureAlmanac -Pattern '\+14\.9'
    Assert-Match -Text $fixtureAlmanac -Pattern 'in-out 08:15'
}

Test-Case 'fixture almanac: a day with no readings shows -- and sun times appear when passed' {
    $sunHtml = Build-WeeklyAlmanacHtml -Readings $fixtureReadings -WeekLabel 'sun' -Version 'x' -SunTimes @{ '2016-01-12' = @{ sunrise = '08:26'; sunset = '16:44' }; 'source' = 'fixture almanac' }
    Assert-Match -Text $sunHtml -Pattern 'tu 08:26/16:44'
    Assert-NotMatch -Text $sunHtml -Pattern 'location not set'
    Assert-Match -Text $fixtureAlmanac -Pattern '<td>--</td>'
    Assert-PageIsClean -Html $sunHtml
}

Test-Case 'empty readings give a page that says none, never an invented axis' {
    $emptyHtml = Build-DailyFridgeChartHtml -Readings @() -DayLabel 'empty' -BreakfastTime '08:15' -Repeatability @{} -Version 'x'
    Assert-Match -Text $emptyHtml -Pattern '-- \(none given\)'
    Assert-Equal 0 (Get-TextCount -Text $emptyHtml -Needle '<svg')
    $emptyAlmanac = Build-WeeklyAlmanacHtml -Readings @() -WeekLabel 'empty' -Version 'x'
    Assert-Match -Text $emptyAlmanac -Pattern '-- \(none given\)'
}

Test-Case 'Save-PrintHtml writes UTF-8 without a byte-order mark' {
    $temporaryPath = Join-Path ([System.IO.Path]::GetTempPath()) ('prints-test-' + [guid]::NewGuid().ToString('N') + '.html')
    try {
        [void](Save-PrintHtml -Html $fixtureFridge -Path $temporaryPath)
        $savedBytes = [System.IO.File]::ReadAllBytes($temporaryPath)
        Assert-True ($savedBytes.Length -gt 1000) 'file has content'
        $startsWithBom = ($savedBytes[0] -eq 0xEF -and $savedBytes[1] -eq 0xBB -and $savedBytes[2] -eq 0xBF)
        Assert-False $startsWithBom 'no byte-order mark'
        Assert-Equal '<!DOCTYPE html>' ([System.Text.Encoding]::UTF8.GetString($savedBytes, 0, 15))
    } finally {
        if (Test-Path -LiteralPath $temporaryPath) { Remove-Item -LiteralPath $temporaryPath -Force }
    }
}

# ---- the real replay day and week ---------------------------------------------------------------

$replayTable = Get-ReplaySourceTable -Path $replayCsvPath
$replayRepeatability = Get-ReplayPrintRepeatability -Table $replayTable
$replayWeek = Read-ReplaySource -FromLocal ([DateTime]'2016-01-12 00:00:00') -ToLocal ([DateTime]'2016-01-18 23:59:59') -Path $replayCsvPath
$replayDay = @($replayWeek | Where-Object { ([string]$_.recorded_local).StartsWith('2016-01-12') })
$replayFridge = Build-DailyFridgeChartHtml -Readings $replayDay -DayLabel '2016-01-12 tuesday' -BreakfastTime '08:15' -Repeatability $replayRepeatability -Version '0.1.0-test'
$replayAlmanac = Build-WeeklyAlmanacHtml -Readings $replayWeek -WeekLabel '2016-01-12 to 2016-01-18' -Version '0.1.0-test'
$replayRoomNames = @('kitchen', 'living room', 'laundry room', 'office', 'bathroom', 'ironing room', 'teenager room 2', 'parents room', 'outside, north side', 'airport station')

Test-Case 'replay fridge: REPLAY is the first line of the page, with date and attribution in the footer' {
    Assert-PageIsClean -Html $replayFridge
    Assert-Match -Text $replayFridge -Pattern '<body>\s*<div class="page">\s*<div class="head">\s*<p class="replay">REPLAY \. a low-energy house in Belgium, 2016-01-12 \. not this house</p>'
    Assert-Match -Text $replayFridge -Pattern 'Candanedo, Feldheim, Deramaix 2017, CC BY 4\.0'
    Assert-Match -Text $replayFridge -Pattern 'UCI appliances energy prediction'
}

Test-Case 'replay fridge: all ten rooms present, outside last, a breakfast line in every panel' {
    foreach ($roomName in $replayRoomNames) { Assert-True ($replayFridge.Contains('>' + $roomName + '<') -or $replayFridge.Contains('outside: ' + $roomName)) ('room missing: ' + $roomName) }
    Assert-True ($replayFridge.IndexOf('outside: airport station') -gt $replayFridge.IndexOf('>parents room<')) 'airport station after parents room'
    Assert-True ($replayFridge.IndexOf('>outside, north side<') -gt $replayFridge.IndexOf('>parents room<')) 'north side after parents room'
    Assert-Equal 10 (Get-TextCount -Text $replayFridge -Needle 'class="breakfast"') 'breakfast line per panel'
    Assert-True ((Get-TextCount -Text $replayFridge -Needle '<polyline class="trace"') -ge 10) 'at least one trace per room'
}

Test-Case 'replay fridge: changes carry a measured bound (a number, or -- with the reason)' {
    Assert-Match -Text $replayFridge -Pattern '(colder|warmer) than at 08:1\d|no change larger than'
}

Test-Case 'replay almanac: REPLAY first with the real range, all rooms, a strip each, no sun times' {
    Assert-PageIsClean -Html $replayAlmanac
    Assert-Match -Text $replayAlmanac -Pattern '<body>\s*<div class="page">\s*<div class="head">\s*<p class="replay">REPLAY \. a low-energy house in Belgium, 2016-01-12 to 2016-01-18 \. not this house</p>'
    Assert-Match -Text $replayAlmanac -Pattern 'Candanedo, Feldheim, Deramaix 2017, CC BY 4\.0'
    Assert-Match -Text $replayAlmanac -Pattern '-- \(location not set\)'
    foreach ($roomName in $replayRoomNames) { Assert-True ($replayAlmanac.Contains($roomName)) ('room missing: ' + $roomName) }
    Assert-Equal 10 (Get-TextCount -Text $replayAlmanac -Needle '<div class="room">') 'one block per sensor'
    Assert-Equal 10 (Get-TextCount -Text $replayAlmanac -Needle '<svg') 'one strip per sensor'
}

Test-Case 'replay pages carry the stated-accuracy sentence' {
    Assert-Match -Text $replayFridge -Pattern 'absolute accuracy not stated by source; changes carry a measured bound'
    Assert-Match -Text $replayAlmanac -Pattern 'absolute accuracy not stated by source; changes carry a measured bound'
}

Test-Case 'replay fridge: every absolute value carries S and plus-minus --, the reason once per panel' {
    # 10 panels, each with one recorded line (S, two values, each with a missing bound) and one reason line.
    Assert-Equal 10 (Get-TextCount -Text $replayFridge -Needle 'class="absolute-reason"') 'one reason line per panel'
    Assert-Equal 10 (Get-TextCount -Text $replayFridge -Needle 'absolute &#177; -- (accuracy not stated by source)') 'reason text per panel'
    Assert-Equal 10 (Get-TextCount -Text $replayFridge -Needle '>S breakfast 08:10 ') 'S label per panel'
    Assert-Equal 20 (Get-TextCount -Text $replayFridge -Needle ' C &#177; --') 'every absolute value has plus-minus --'
    Assert-Match -Text $replayFridge -Pattern '>S breakfast 08:10 19\.8 C &#177; -- \. last 23:50 19\.5 C &#177; --<'
    Assert-NotMatch -Text $replayFridge -Pattern '\d C \. last|\d C<' -Message 'a bare absolute value with no bound'
}

Test-Case 'replay almanac: absolute rows say S and plus-minus -- in the row name, computed rows say C' {
    Assert-Equal 10 (Get-TextCount -Text $replayAlmanac -Needle '<td class="k">lowest S &#177;--</td>') 'lowest row names'
    Assert-Equal 10 (Get-TextCount -Text $replayAlmanac -Needle '<td class="k">highest S &#177;--</td>') 'highest row names'
    Assert-Equal 10 (Get-TextCount -Text $replayAlmanac -Needle '<td class="k">range C</td>') 'range row names'
    Assert-Match -Text $replayAlmanac -Pattern '<td class="k">in-out 08:15 C</td>'
}

Test-Case 'replay fridge: each panel sentence is exactly the app answer, keyed by room and sensor' {
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        $sensorReadings = @($replayDay | Where-Object { $_.room -eq $columnInfo.room -and $_.sensor -eq $columnInfo.sensor })
        $lastReading = $sensorReadings[$sensorReadings.Count - 1]
        $lastLocal = Get-HouseReadingLocalTime -Reading $lastReading
        $appAnswer = Build-BreakfastAnswer -Room $columnInfo.room -Readings $sensorReadings -NowLocal $lastLocal -BreakfastTime '08:15' -Repeatability $replayRepeatability[($columnInfo.room + '|' + $columnInfo.sensor)]
        $expectedText = '>' + (ConvertTo-PrintHtmlText $appAnswer.text) + '</text>'
        Assert-True $replayFridge.Contains($expectedText) ('panel text differs from the app for ' + $columnInfo.room + ': ' + $appAnswer.text)
    }
}

Test-Case 'a raw bound is rounded up at its own decimals: sentence and band both use 0.2, never 0.1' {
    $risingReadings = @()
    for ($minuteOfDay = 7 * 60; $minuteOfDay -le 12 * 60; $minuteOfDay += 10) {
        # 0.0007 per step: from 08:10 to 12:00 the change is 0.161, between a raw 0.1033 and 0.2.
        $risingReadings += (New-FixtureReading -Room 'hall' -Quantity 'air' -Sensor 'H1' -Celsius (18.0 + (0.0007 * ($minuteOfDay - 420))) -Hour ([int][Math]::Floor($minuteOfDay / 60)) -Minute ($minuteOfDay % 60))
    }
    $rawHtml = Build-DailyFridgeChartHtml -Readings $risingReadings -DayLabel 'raw' -BreakfastTime '08:15' -Repeatability @{ 'hall|H1' = @{ bound_c = 0.1033; reason = '' } } -Version 'x'
    $roundedHtml = Build-DailyFridgeChartHtml -Readings $risingReadings -DayLabel 'raw' -BreakfastTime '08:15' -Repeatability @{ 'hall|H1' = @{ bound_c = 0.2; reason = '' } } -Version 'x'
    # change 18.294 - 18.126 = 0.168 -> shown 0.2 at the bound's one decimal, not larger than 0.2: no change.
    Assert-Match -Text $rawHtml -Pattern 'no change larger than &#177; 0\.2 &#176;C since 08:10'
    Assert-NotMatch -Text $rawHtml -Pattern '&#177; 0\.1 '
    $rawBand = [regex]::Match($rawHtml, '<rect class="band"[^>]*>').Value
    $roundedBand = [regex]::Match($roundedHtml, '<rect class="band"[^>]*>').Value
    Assert-True ($rawBand.Length -gt 0) 'band drawn'
    Assert-Equal $roundedBand $rawBand 'band uses the rounded-up bound'
}

Test-Case 'a bound belongs to one sensor: a second sensor in the same room does not borrow it' {
    $twoReadings = @()
    for ($minuteOfDay = 7 * 60; $minuteOfDay -le 12 * 60; $minuteOfDay += 10) {
        $hourValue = [int][Math]::Floor($minuteOfDay / 60)
        $minuteValue = $minuteOfDay % 60
        $twoReadings += (New-FixtureReading -Room 'hall' -Quantity 'air' -Sensor 'H1' -Celsius 18.1 -Hour $hourValue -Minute $minuteValue)
        $twoReadings += (New-FixtureReading -Room 'hall' -Quantity 'air' -Sensor 'H2' -Celsius 18.2 -Hour $hourValue -Minute $minuteValue)
    }
    $twoHtml = Build-DailyFridgeChartHtml -Readings $twoReadings -DayLabel 'two' -BreakfastTime '08:15' -Repeatability @{ 'hall|H1' = @{ bound_c = 0.3; reason = '' } } -Version 'x'
    Assert-Equal 1 (Get-TextCount -Text $twoHtml -Needle 'no change larger than &#177; 0.3') 'H1 has its bound'
    Assert-Equal 1 (Get-TextCount -Text $twoHtml -Needle '-- (no change bound: no measured bound passed for this sensor)') 'H2 has none'
    $keyedByRoomOnly = Build-DailyFridgeChartHtml -Readings $twoReadings -DayLabel 'two' -BreakfastTime '08:15' -Repeatability @{ 'hall' = @{ bound_c = 0.3; reason = '' } } -Version 'x'
    Assert-Equal 0 (Get-TextCount -Text $keyedByRoomOnly -Needle 'no change larger than') 'a bare room key is not accepted'
}

Test-Case 'footer prints the version from the VERSION file, or the one passed' {
    $versionFileText = ([string](Get-Content -LiteralPath (Join-Path $chapterDir 'VERSION') | Select-Object -First 1)).Trim()
    Assert-Match -Text $versionFileText -Pattern '^\d+\.\d+\.\d+$' -Message 'VERSION looks like a version'
    $blankVersionHtml = Build-DailyFridgeChartHtml -Readings $replayDay -DayLabel 'v' -BreakfastTime '08:15' -Repeatability $replayRepeatability
    Assert-True $blankVersionHtml.Contains('hummer since breakfast ' + $versionFileText + '<') 'blank version reads the file'
    Assert-NotMatch -Text $blankVersionHtml -Pattern '0\.1\.0-dev'
    Assert-True $replayFridge.Contains('hummer since breakfast 0.1.0-test<') 'a passed version is kept'
    $blankAlmanacHtml = Build-WeeklyAlmanacHtml -Readings $replayWeek -WeekLabel 'v'
    Assert-True $blankAlmanacHtml.Contains('hummer since breakfast ' + $versionFileText + '<') 'almanac reads the file too'
}

Test-Case 'pages never talk about people, cooking or doors' {
    foreach ($pageHtml in @($replayFridge, $replayAlmanac)) {
        Assert-NotMatch -Text $pageHtml -Pattern '(?i)\b(cook|cooking|door|doors|window|someone|people|home|away|asleep|shower)\b' -Message 'temperature-only wording'
    }
}

Test-Case 'sources stay strictly 7-bit ASCII' {
    foreach ($fileName in @((Join-Path $chapterDir 'Prints.ps1'), (Join-Path (Join-Path $chapterDir 'tests') 'Prints.Tests.ps1'))) {
        $fileBytes = [System.IO.File]::ReadAllBytes($fileName)
        foreach ($byteValue in $fileBytes) {
            if ($byteValue -gt 127) { throw ('non-ASCII byte in ' + $fileName) }
        }
    }
}

Test-Case 'replay samples: breakfast time must be given, and empty prints -- with the reason' {
    $breakfastParameter = (Get-Command Write-ReplayPrintSamples).Parameters['BreakfastTime']
    $isMandatory = @($breakfastParameter.Attributes | Where-Object { $_ -is [System.Management.Automation.ParameterAttribute] -and $_.Mandatory }).Count -gt 0
    Assert-True $isMandatory 'no invented default breakfast time'
    $outputDir = Join-Path ([System.IO.Path]::GetTempPath()) ('prints-samples-' + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $outputDir)
    try {
        $written = Write-ReplayPrintSamples -OutputDir $outputDir -Day ([DateTime]'2016-01-12') -BreakfastTime '' -Version 'x' -Path $replayCsvPath
        $fridgeText = [System.IO.File]::ReadAllText($written.fridge_path)
        Assert-Match -Text $fridgeText -Pattern 'breakfast time: -- \(not set\)'
        Assert-Equal 0 (Get-TextCount -Text $fridgeText -Needle 'class="breakfast"') 'no breakfast line'
    } finally {
        Remove-Item -LiteralPath $outputDir -Recurse -Force
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
