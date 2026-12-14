<#
Script: 02-since-breakfast/tests/TextRules.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/TextRules.ps1: each of the four rules fires and does not
  fire at its threshold edges, once-per-day and once-per-episode state, repeat runs over the same
  rows (as the 10-minute service does) giving no duplicate, the per-sensor silence threshold for
  an hourly station, two sensors in one room each with its own bound and state, older state files
  with room keys, the replay prefix, no network cmdlets in the rules source, the voice of the texts, and an outbox round trip in a
  temporary folder.
Inputs:
  Hand-built readings (New-HouseReading, kind 'fixture' or 'replay'); no live sensor, live clock
  or network. Fixture times are built from local wall-clock values so the tests do not depend on
  the machine's time zone (mid-January dates, no daylight-saving change).
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; minutes.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path $chapterDir 'Breakfast.ps1')
. (Join-Path $chapterDir 'TextRules.ps1')

Reset-TestSuite

$Script:CollectedTexts = New-Object System.Collections.Generic.List[string]
$testDegree = ([string][char]0x00B0) + 'C'
$testPlusMinus = [string][char]0x00B1

function New-TestLocal {
    <# Builds a local wall-clock DateTime on 2016-01-12 plus a day offset. #>
    param([string]$Clock, [int]$DayOffset = 0)
    $parts = $Clock.Split(':')
    return ([DateTime]'2016-01-12').AddDays($DayOffset).AddHours([int]$parts[0]).AddMinutes([int]$parts[1])
}

function New-TestReading {
    <# Builds one hand-made reading at a local wall-clock time. Kind 'replay' uses recorded text. #>
    param(
        [string]$Room = 'kitchen', [string]$Quantity = 'air', $Celsius = $null, [DateTime]$Local,
        [string]$Kind = 'fixture', $Bound = $null, [string]$Sensor = 'T1'
    )
    $recordedText = $Local.ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
    $reason = ''
    if ($null -eq $Celsius) { $reason = 'test: no value' }
    if ($Kind -eq 'replay') {
        return (New-HouseReading -Room $Room -Sensor $Sensor -Quantity $Quantity -Celsius $Celsius -UncertaintyC $Bound `
                -UncertaintyReason 'test: no bound' -Reason $reason -Label 'S' -Source 'test replay' -Kind 'replay' -RecordedLocal $recordedText)
    }
    $utcInstant = ([DateTime]::SpecifyKind($Local, [System.DateTimeKind]::Local)).ToUniversalTime()
    return (New-HouseReading -Room $Room -Sensor $Sensor -Quantity $Quantity -Celsius $Celsius -UncertaintyC $Bound `
            -UncertaintyReason 'test: no bound' -Reason $reason -Label 'M' -Source 'test fixture' -Kind $Kind -ObservedUtc $utcInstant)
}

function New-TestSeries {
    <# Builds readings for one room from 'HH:mm' / value pairs (an array of two-item arrays). #>
    param([string]$Room = 'kitchen', [object[]]$Pairs, [string]$Kind = 'fixture', [int]$DayOffset = 0, [string]$Quantity = 'air', $Bound = $null, [string]$Sensor = 'T1')
    $list = New-Object System.Collections.Generic.List[object]
    if (@($Pairs).Count -eq 2 -and $Pairs[0] -is [string]) { $Pairs = ,$Pairs }
    foreach ($pair in $Pairs) {
        $list.Add((New-TestReading -Room $Room -Quantity $Quantity -Celsius $pair[1] -Local (New-TestLocal -Clock $pair[0] -DayOffset $DayOffset) -Kind $Kind -Bound $Bound -Sensor $Sensor))
    }
    return $list.ToArray()
}

function Invoke-TestRules {
    <# Runs the rules and keeps every text for the voice test. #>
    param([object[]]$Readings, $Repeatability = @{ 'kitchen' = 0.1 }, [string]$BreakfastTime = '', $State = $null, $NowLocal = $null)
    $outcome = Invoke-TextRules -Readings $Readings -Repeatability $Repeatability -BreakfastTime $BreakfastTime -State $State -NowLocal $NowLocal
    foreach ($record in $outcome.records) { $Script:CollectedTexts.Add([string]$record.text) }
    return $outcome
}

function Get-TestRuleRecords {
    <# Filters an outcome's records by rule name. #>
    param($Outcome, [string]$Rule)
    return ,@($Outcome.records | Where-Object { $_.rule -eq $Rule })
}

# --- rule 1: breakfast-change ---------------------------------------------------------------

Test-Case 'breakfast-change fires beyond the bound and reuses the answer text' {
    $readings = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.1))
    $outcome = Invoke-TestRules -Readings $readings -BreakfastTime '08:10'
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'breakfast-change'
    Assert-Equal 1 $records.Count 'one text'
    Assert-Equal ("kitchen: 1.9 $testDegree colder than at 08:10 $testPlusMinus 0.1 $testDegree") $records[0].text
    Assert-Equal 'kitchen' $records[0].room
    Assert-Equal 'fixture' $records[0].kind
    Assert-True ($records[0].inputs.Count -gt 0) 'inputs listed'
    Assert-Match $records[0].at 'Z$' 'live time text is a UTC instant'
}

Test-Case 'breakfast-change says warmer for a rise' {
    $readings = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 21.9))
    $records = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $readings -BreakfastTime '08:10') -Rule 'breakfast-change'
    Assert-Equal 1 $records.Count
    Assert-Match $records[0].text 'warmer than at 08:10'
}

Test-Case 'breakfast-change does not fire at the edge (|change| - bound = 1.0) and fires just beyond' {
    $edge = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.5))
    $none = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $edge -Repeatability @{ 'kitchen' = 0.5 } -BreakfastTime '08:10') -Rule 'breakfast-change'
    Assert-Equal 0 $none.Count 'change 1.5 with bound 0.5 is exactly 1.0 beyond'
    $beyond = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.4))
    $some = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $beyond -Repeatability @{ 'kitchen' = 0.5 } -BreakfastTime '08:10') -Rule 'breakfast-change'
    Assert-Equal 1 $some.Count 'change 1.6 with bound 0.5 is 1.1 beyond'
}

Test-Case 'breakfast-change fires once per room per day, and again the next day' {
    $dayOne = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.0), @('10:00', 17.0), @('11:00', 16.0))
    $dayTwo = New-TestSeries -Room 'kitchen' -DayOffset 1 -Pairs @(@('08:10', 20.0), @('09:00', 18.0), @('10:00', 17.0))
    $outcome = Invoke-TestRules -Readings (@($dayOne) + @($dayTwo)) -BreakfastTime '08:10'
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'breakfast-change'
    Assert-Equal 2 $records.Count 'one per day'
    Assert-Equal 2 $outcome.state.breakfast_fired.Count 'two room-days closed'
}

Test-Case 'breakfast-change state passes out and in: the same day does not fire twice' {
    $morning = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.0))
    $first = Invoke-TestRules -Readings $morning -BreakfastTime '08:10'
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $first -Rule 'breakfast-change').Count
    $later = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.0), @('12:00', 15.0))
    $second = Invoke-TestRules -Readings $later -BreakfastTime '08:10' -State $first.state
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $second -Rule 'breakfast-change').Count 'state kept it quiet'
    $fresh = Invoke-TestRules -Readings $later -BreakfastTime '08:10'
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $fresh -Rule 'breakfast-change').Count 'without state it fires again'
    Assert-Equal 1 $first.state.breakfast_fired.Count 'the input state object was not changed by the second run'
}

Test-Case 'breakfast-change skips with a reason: no breakfast time, no bound, no breakfast reading' {
    $readings = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.0))
    $noTime = Invoke-TestRules -Readings $readings -BreakfastTime ''
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $noTime -Rule 'breakfast-change').Count
    Assert-True (@($noTime.skipped | Where-Object { $_.rule -eq 'breakfast-change' -and $_.reason -eq 'breakfast time not set' }).Count -eq 1) 'reason recorded'
    $noBound = Invoke-TestRules -Readings $readings -Repeatability @{} -BreakfastTime '08:10'
    Assert-True (@($noBound.skipped | Where-Object { $_.rule -eq 'breakfast-change' -and $_.reason -match 'no repeatability bound' }).Count -eq 1)
    $lateOnly = New-TestSeries -Room 'kitchen' -Pairs @(@('08:40', 20.0), @('09:00', 18.0))
    $noBreakfast = Invoke-TestRules -Readings $lateOnly -BreakfastTime '08:10'
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $noBreakfast -Rule 'breakfast-change').Count
    Assert-True (@($noBreakfast.skipped | Where-Object { $_.rule -eq 'breakfast-change' -and $_.reason -match 'no reading' }).Count -ge 1) 'missing breakfast reading recorded'
}

# --- rule 2: fast-change ---------------------------------------------------------------------

Test-Case 'fast-change fires beyond 3 bounds in a span and names both times' {
    $readings = New-TestSeries -Room 'living room' -Pairs @(@('14:00', 20.0), @('14:10', 20.4))
    $outcome = Invoke-TestRules -Readings $readings -Repeatability @{ 'living room' = 0.1 }
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'fast-change'
    Assert-Equal 1 $records.Count
    Assert-Equal ("living room: 0.4 $testDegree warmer in 10 min (14:00 to 14:10) $testPlusMinus 0.1 $testDegree") $records[0].text
}

Test-Case 'fast-change does not fire at exactly 3 bounds, fires just beyond, and says colder' {
    $edge = New-TestSeries -Room 'living room' -Pairs @(@('14:00', 20.0), @('14:30', 21.5))
    $none = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $edge -Repeatability @{ 'living room' = 0.5 }) -Rule 'fast-change'
    Assert-Equal 0 $none.Count 'change 1.5 with bound 0.5 is exactly 3 bounds'
    $beyond = New-TestSeries -Room 'living room' -Pairs @(@('14:00', 21.6), @('14:30', 20.0))
    $some = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $beyond -Repeatability @{ 'living room' = 0.5 }) -Rule 'fast-change'
    Assert-Equal 1 $some.Count
    Assert-Match $some[0].text 'colder in 30 min \(14:00 to 14:30\)'
}

Test-Case 'fast-change ignores a change that took more than 30 minutes' {
    $slow = New-TestSeries -Room 'living room' -Pairs @(@('14:00', 20.0), @('14:31', 22.0))
    $none = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $slow -Repeatability @{ 'living room' = 0.1 }) -Rule 'fast-change'
    Assert-Equal 0 $none.Count
}

Test-Case 'fast-change: one ramp is one text, a later ramp is another' {
    $ramp = New-TestSeries -Room 'living room' -Pairs @(@('14:00', 20.0), @('14:10', 20.5), @('14:20', 21.0), @('14:30', 21.5), @('16:30', 21.5), @('16:40', 22.2))
    $outcome = Invoke-TestRules -Readings $ramp -Repeatability @{ 'living room' = 0.1 }
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'fast-change'
    Assert-Equal 2 $records.Count 'first ramp once, second ramp once'
    $again = Invoke-TestRules -Readings $ramp -Repeatability @{ 'living room' = 0.1 } -State $outcome.state
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $again -Rule 'fast-change').Count 'state keeps the same readings from repeating'
}

Test-Case 'fast-change skips with a reason when the room has no bound' {
    $readings = New-TestSeries -Room 'living room' -Pairs @(@('14:00', 20.0), @('14:10', 25.0))
    $outcome = Invoke-TestRules -Readings $readings -Repeatability @{}
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $outcome -Rule 'fast-change').Count
    Assert-True (@($outcome.skipped | Where-Object { $_.rule -eq 'fast-change' -and $_.reason -match 'no repeatability bound' }).Count -eq 1)
}

# --- rule 3: silent-sensor -------------------------------------------------------------------

Test-Case 'silent-sensor fires after more than 15 minutes, at 16 and not at 15' {
    $office = New-TestSeries -Room 'office' -Sensor 'T4' -Pairs @(@('14:02', 21.0))
    $kitchenAt18 = New-TestSeries -Room 'kitchen' -Pairs @(@('14:18', 20.0))
    $outcome = Invoke-TestRules -Readings (@($office) + @($kitchenAt18))
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'silent-sensor'
    Assert-Equal 1 $records.Count
    Assert-Equal 'office: no reading since 14:02 (16 min)' $records[0].text
    $kitchenAt17 = New-TestSeries -Room 'kitchen' -Pairs @(@('14:17', 20.0))
    $edge = Invoke-TestRules -Readings (@($office) + @($kitchenAt17))
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $edge -Rule 'silent-sensor').Count 'exactly 15 minutes is not more than 15'
}

Test-Case 'silent-sensor uses the passed instant, reports a silence once, and a new silence again' {
    $office = New-TestSeries -Room 'office' -Sensor 'T4' -Pairs @(@('14:02', 21.0))
    $first = Invoke-TestRules -Readings $office -NowLocal (New-TestLocal -Clock '14:30')
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $first -Rule 'silent-sensor').Count
    Assert-Match (Get-TestRuleRecords -Outcome $first -Rule 'silent-sensor')[0].text '\(28 min\)'
    $second = Invoke-TestRules -Readings $office -NowLocal (New-TestLocal -Clock '14:45') -State $first.state
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $second -Rule 'silent-sensor').Count 'same silence is not repeated'
    # The sensor comes back on its usual 5-minute cadence, so its median interval stays short.
    $back = New-TestSeries -Room 'office' -Sensor 'T4' -Pairs @(@('14:02', 21.0), @('14:50', 21.0), @('14:55', 21.0), @('15:00', 21.0))
    $third = Invoke-TestRules -Readings $back -NowLocal (New-TestLocal -Clock '15:30') -State $second.state
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $third -Rule 'silent-sensor').Count 'a new last reading, then silence again'
}

Test-Case 'silent-sensor never fires for replay readings' {
    $replay = New-TestSeries -Room 'office' -Sensor 'T4' -Kind 'replay' -Pairs @(@('14:02', 21.0))
    $other = New-TestSeries -Room 'kitchen' -Kind 'replay' -Pairs @(@('16:00', 20.0))
    $outcome = Invoke-TestRules -Readings (@($replay) + @($other))
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $outcome -Rule 'silent-sensor').Count
    Assert-True (@($outcome.skipped | Where-Object { $_.rule -eq 'silent-sensor' -and $_.reason -match 'replay' }).Count -ge 1) 'reason recorded'
}

Test-Case 'silent-sensor does not count a reading with no value as a reading' {
    $list = New-Object System.Collections.Generic.List[object]
    $list.Add((New-TestReading -Room 'office' -Sensor 'T4' -Celsius 21.0 -Local (New-TestLocal -Clock '14:02')))
    $list.Add((New-TestReading -Room 'office' -Sensor 'T4' -Celsius $null -Local (New-TestLocal -Clock '14:15')))
    $list.Add((New-TestReading -Room 'kitchen' -Celsius 20.0 -Local (New-TestLocal -Clock '14:18')))
    $outcome = Invoke-TestRules -Readings $list.ToArray()
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'silent-sensor'
    Assert-Equal 1 $records.Count
    Assert-Match $records[0].text 'since 14:02'
}

# --- rule 4: outside-below-zero --------------------------------------------------------------

Test-Case 'outside-below-zero fires below 0 C by more than the bound and not at the edge' {
    $below = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Bound 0.5 -Pairs @(@('06:00', -1.0))
    $outcome = Invoke-TestRules -Readings $below -Repeatability @{}
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'outside-below-zero'
    Assert-Equal 1 $records.Count
    Assert-Equal ("airport station: outside air -1.0 $testDegree $testPlusMinus 0.5 $testDegree, below 0 $testDegree") $records[0].text
    $edge = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Bound 0.5 -Pairs @(@('06:00', -0.5))
    Assert-Equal 0 (Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $edge -Repeatability @{}) -Rule 'outside-below-zero').Count 'minus 0.5 with bound 0.5 is not beyond'
    $justBeyond = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Bound 0.5 -Pairs @(@('06:00', -0.6))
    Assert-Equal 1 (Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $justBeyond -Repeatability @{}) -Rule 'outside-below-zero').Count
}

Test-Case 'outside-below-zero with no absolute bound does not fire and records why' {
    $noBound = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Pairs @(@('06:00', -5.0), @('06:10', -6.0))
    $outcome = Invoke-TestRules -Readings $noBound -Repeatability @{}
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $outcome -Rule 'outside-below-zero').Count
    $skips = @($outcome.skipped | Where-Object { $_.rule -eq 'outside-below-zero' })
    Assert-Equal 1 $skips.Count 'recorded once'
    Assert-Match $skips[0].reason 'no absolute bound: test: no bound'
    $again = Invoke-TestRules -Readings $noBound -Repeatability @{} -State $outcome.state
    Assert-Equal 1 @($again.skipped | Where-Object { $_.rule -eq 'outside-below-zero' }).Count 'the reason is still recorded on a repeat run'
}

Test-Case 'outside-below-zero: one text per spell, a new spell after a reading at or above 0 C' {
    $spells = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Bound 0.5 `
        -Pairs @(@('06:00', -1.0), @('06:10', -2.0), @('06:20', -0.2), @('06:30', -1.5), @('06:40', 1.0), @('06:50', -1.0))
    $outcome = Invoke-TestRules -Readings $spells -Repeatability @{}
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'outside-below-zero'
    Assert-Equal 2 $records.Count 'the dip to -0.2 is inside the bound, so the first spell goes on; 1.0 ends it'
    $again = Invoke-TestRules -Readings $spells -Repeatability @{} -State $outcome.state
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $again -Rule 'outside-below-zero').Count 'every reading was walked last run, so no spell texts again'
}

Test-Case 'outside-below-zero: a repeat run over the same rows gives no second text' {
    # The 06:10 row is in the ledger twice (two ticks filed the same observation).
    $rows = New-TestSeries -Room 'outside' -Sensor 'T_out' -Quantity 'outside air' -Bound 1.0 -Pairs @(@('06:00', 2.0), @('06:10', -3.0), @('06:10', -3.0))
    $first = Invoke-TestRules -Readings $rows -Repeatability @{}
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $first -Rule 'outside-below-zero').Count 'first run texts once'
    $second = Invoke-TestRules -Readings $rows -Repeatability @{} -State $first.state
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $second -Rule 'outside-below-zero').Count 'second run gives none'
    $savedState = ($first.state | ConvertTo-Json -Depth 4) | ConvertFrom-Json
    $fromFile = Invoke-TestRules -Readings $rows -Repeatability @{} -State $savedState
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $fromFile -Rule 'outside-below-zero').Count 'also after a JSON round trip of the state'
}

Test-Case 'outside-below-zero: a spell that ended stays told, a new spell texts once' {
    $ended = New-TestSeries -Room 'outside' -Sensor 'T_out' -Quantity 'outside air' -Bound 1.0 -Pairs @(@('06:00', 2.0), @('06:10', -3.0), @('06:20', 1.0))
    $first = Invoke-TestRules -Readings $ended -Repeatability @{}
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $first -Rule 'outside-below-zero').Count
    $second = Invoke-TestRules -Readings $ended -Repeatability @{} -State $first.state
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $second -Rule 'outside-below-zero').Count 'the ended spell is not texted again'
    $newSpell = @($ended) + @(New-TestSeries -Room 'outside' -Sensor 'T_out' -Quantity 'outside air' -Bound 1.0 -Pairs @(@('06:30', -4.0), @('06:40', -4.5)))
    $third = Invoke-TestRules -Readings $newSpell -Repeatability @{} -State $second.state
    $records = Get-TestRuleRecords -Outcome $third -Rule 'outside-below-zero'
    Assert-Equal 1 $records.Count 'the new spell texts once'
    Assert-Match $records[0].text 'outside air -4 '
}

Test-Case 'outside-below-zero reads an older state that has only the open spell' {
    $rows = New-TestSeries -Room 'outside' -Sensor 'T_out' -Quantity 'outside air' -Bound 1.0 -Pairs @(@('06:00', 2.0), @('06:10', -3.0))
    $spellText = (New-TestLocal -Clock '06:10').ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
    $olderState = @{ breakfast_fired = @{}; fast_last = @{}; silent_last = @{}; outside_below = @{ 'outside|T_out' = $spellText } }
    $outcome = Invoke-TestRules -Readings $rows -Repeatability @{} -State $olderState
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $outcome -Rule 'outside-below-zero').Count 'the saved spell is not texted again'
}

# --- silent-sensor: per-sensor threshold and label -------------------------------------------

Test-Case 'silent-sensor: an hourly station is not silent between reports, a 3-hour gap still is' {
    # Each hourly observation is filed by several 10-minute ticks, so most rows repeat a time.
    $hourly = New-TestSeries -Room 'outside' -Sensor 'station' -Quantity 'outside air' -Bound 0.5 `
        -Pairs @(@('16:53', 1.0), @('16:53', 1.0), @('17:53', 1.0), @('17:53', 1.0), @('17:53', 1.0), @('18:53', 1.0), @('19:53', 1.0), @('19:53', 1.0))
    $between = Invoke-TestRules -Readings $hourly -Repeatability @{} -NowLocal (New-TestLocal -Clock '20:10')
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $between -Rule 'silent-sensor').Count '17 min after an hourly report is not silence'
    $atEdge = Invoke-TestRules -Readings $hourly -Repeatability @{} -NowLocal (New-TestLocal -Clock '21:52')
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $atEdge -Rule 'silent-sensor').Count '119 min is under 2 times the 60-min median'
    $gap = Invoke-TestRules -Readings $hourly -Repeatability @{} -NowLocal (New-TestLocal -Clock '22:53')
    $records = Get-TestRuleRecords -Outcome $gap -Rule 'silent-sensor'
    Assert-Equal 1 $records.Count 'a 3-hour gap is silence'
    Assert-Equal 'outside air: no reading since 19:53 (180 min)' $records[0].text 'room and quantity are named once'
    Assert-True (@($records[0].inputs | Where-Object { $_ -match 'median interval' -and $_ -match '60 min' }).Count -eq 1) 'the median is listed as an input'
}

Test-Case 'silent-sensor names room and quantity when the quantity does not start with the room' {
    $station = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Bound 0.5 -Pairs @(@('14:02', 3.0))
    $records = Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $station -Repeatability @{} -NowLocal (New-TestLocal -Clock '14:30')) -Rule 'silent-sensor'
    Assert-Equal 1 $records.Count
    Assert-Equal 'airport station outside air: no reading since 14:02 (28 min)' $records[0].text
}

# --- two sensors in one room -----------------------------------------------------------------

Test-Case 'two sensors in one room: each texts and each uses its own bound' {
    $sensorOne = New-TestSeries -Room 'kitchen' -Sensor 'T1' -Pairs @(@('14:00', 20.0), @('14:10', 20.4))
    $sensorTwo = New-TestSeries -Room 'kitchen' -Sensor 'T2' -Pairs @(@('14:00', 20.0), @('14:10', 20.7))
    $bounds = @{ 'kitchen|T1' = 0.1; 'kitchen|T2' = 0.2; 'kitchen' = 5.0 }
    $outcome = Invoke-TestRules -Readings (@($sensorOne) + @($sensorTwo)) -Repeatability $bounds
    $records = Get-TestRuleRecords -Outcome $outcome -Rule 'fast-change'
    Assert-Equal 2 $records.Count 'one text per sensor'
    $texts = @($records | ForEach-Object { [string]$_.text })
    Assert-True ($texts -contains ("kitchen: 0.4 $testDegree warmer in 10 min (14:00 to 14:10) $testPlusMinus 0.1 $testDegree")) 'T1 with its own bound'
    Assert-True ($texts -contains ("kitchen: 0.7 $testDegree warmer in 10 min (14:00 to 14:10) $testPlusMinus 0.2 $testDegree")) 'T2 with its own bound'
    Assert-True ($outcome.state.fast_last.ContainsKey('kitchen|T1') -and $outcome.state.fast_last.ContainsKey('kitchen|T2')) 'state keyed by room|sensor'
    $tooSmall = New-TestSeries -Room 'kitchen' -Sensor 'T2' -Pairs @(@('14:00', 20.0), @('14:10', 20.5))
    Assert-Equal 0 (Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $tooSmall -Repeatability $bounds) -Rule 'fast-change').Count '0.5 is not beyond 3 times T2 bound 0.2'
    $roomOnly = Invoke-TestRules -Readings $sensorOne -Repeatability @{ 'kitchen' = 0.1 }
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $roomOnly -Rule 'fast-change').Count 'a bare room key still works'
    $unusable = Invoke-TestRules -Readings $sensorOne -Repeatability @{ 'kitchen|T1' = $null; 'kitchen' = 0.1 }
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $unusable -Rule 'fast-change').Count 'an unusable sensor bound does not borrow the room bound'
}

Test-Case 'two sensors in one room: a text on one does not silence the other' {
    $sensorOne = New-TestSeries -Room 'kitchen' -Sensor 'T1' -Pairs @(@('08:10', 20.0), @('09:00', 18.0), @('09:10', 17.5))
    $first = Invoke-TestRules -Readings $sensorOne -BreakfastTime '08:10'
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $first -Rule 'breakfast-change').Count
    Assert-Equal 1 (Get-TestRuleRecords -Outcome $first -Rule 'fast-change').Count
    $sensorTwo = New-TestSeries -Room 'kitchen' -Sensor 'T2' -Pairs @(@('08:10', 20.0), @('09:00', 18.0), @('09:10', 17.5))
    $second = Invoke-TestRules -Readings (@($sensorOne) + @($sensorTwo)) -BreakfastTime '08:10' -State $first.state
    $breakfastTexts = Get-TestRuleRecords -Outcome $second -Rule 'breakfast-change'
    $fastTexts = Get-TestRuleRecords -Outcome $second -Rule 'fast-change'
    Assert-Equal 1 $breakfastTexts.Count 'T2 has its own breakfast text, T1 is not repeated'
    Assert-Equal 1 $fastTexts.Count 'T2 has its own fast-change text, T1 is not repeated'
    $dayText = (New-TestLocal -Clock '00:00').ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    Assert-True ($second.state.breakfast_fired.ContainsKey('kitchen|T1|' + $dayText) -and $second.state.breakfast_fired.ContainsKey('kitchen|T2|' + $dayText)) 'breakfast state keyed by room|sensor|day'
    Assert-True ($second.state.fast_last.ContainsKey('kitchen|T1') -and $second.state.fast_last.ContainsKey('kitchen|T2')) 'fast state keyed by room|sensor'
}

Test-Case 'two sensors in one room: an older state with room keys is still read' {
    $sensorOne = New-TestSeries -Room 'kitchen' -Sensor 'T1' -Pairs @(@('08:10', 20.0), @('09:00', 18.0), @('09:10', 17.5))
    $dayText = (New-TestLocal -Clock '00:00').ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    $fastText = (New-TestLocal -Clock '09:00').ToString('yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
    $olderJson = (@{ breakfast_fired = @{ ('kitchen|' + $dayText) = $fastText }; fast_last = @{ 'kitchen' = $fastText }; silent_last = @{}; outside_below = @{} } | ConvertTo-Json -Depth 4)
    $outcome = Invoke-TestRules -Readings $sensorOne -BreakfastTime '08:10' -State ($olderJson | ConvertFrom-Json)
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $outcome -Rule 'breakfast-change').Count 'the room-day closed by the older state stays closed'
    Assert-Equal 0 (Get-TestRuleRecords -Outcome $outcome -Rule 'fast-change').Count 'the room quiet from the older state still holds'
    Assert-True ($outcome.state.fast_last.ContainsKey('kitchen')) 'the older key is kept'
}

Test-Case 'outside-below-zero looks only at outside air' {
    $roomAir = New-TestSeries -Room 'kitchen' -Quantity 'air' -Bound 0.5 -Pairs @(@('06:00', -3.0))
    Assert-Equal 0 (Get-TestRuleRecords -Outcome (Invoke-TestRules -Readings $roomAir) -Rule 'outside-below-zero').Count
}

# --- replay prefix ---------------------------------------------------------------------------

Test-Case 'replay readings put the REPLAY prefix on every text and kind replay on the record' {
    $kitchen = New-TestSeries -Room 'kitchen' -Kind 'replay' -Pairs @(@('08:10', 20.0), @('09:00', 18.1))
    $living = New-TestSeries -Room 'living room' -Sensor 'T2' -Kind 'replay' -Pairs @(@('14:00', 20.0), @('14:10', 20.4))
    $outside = New-TestSeries -Room 'airport station' -Sensor 'T_out' -Quantity 'outside air' -Kind 'replay' -Bound 0.5 -Pairs @(@('06:00', -1.0))
    $outcome = Invoke-TestRules -Readings (@($kitchen) + @($living) + @($outside)) -Repeatability @{ 'kitchen' = 0.1; 'living room' = 0.1 } -BreakfastTime '08:10'
    Assert-Equal 3 $outcome.records.Count 'breakfast, fast and outside texts'
    foreach ($record in $outcome.records) {
        Assert-Match $record.text '^REPLAY \. not this house \. ' ('prefix on ' + $record.rule)
        Assert-Equal 'replay' $record.kind
        Assert-Match $record.at ' recorded$' 'replay time is the recorded local text'
    }
}

Test-Case 'fixture readings carry no replay prefix' {
    $kitchen = New-TestSeries -Room 'kitchen' -Pairs @(@('08:10', 20.0), @('09:00', 18.1))
    $outcome = Invoke-TestRules -Readings $kitchen -BreakfastTime '08:10'
    Assert-NotMatch $outcome.records[0].text 'REPLAY'
}

Test-Case 'invoke returns records, state and skipped even for no readings' {
    $outcome = Invoke-TextRules -Readings @() -Repeatability @{} -BreakfastTime '08:10'
    Assert-Equal 0 @($outcome.records).Count
    Assert-Equal 0 @($outcome.skipped).Count
    Assert-True ($null -ne $outcome.state) 'state present'
}

# --- source hygiene --------------------------------------------------------------------------

Test-Case 'TextRules.ps1 references no network cmdlet or class' {
    $sourceText = [System.IO.File]::ReadAllText((Join-Path $chapterDir 'TextRules.ps1'))
    foreach ($forbidden in @('Invoke-WebRequest', 'Invoke-RestMethod', 'Send-MailMessage', 'Net.Sockets', 'WebClient', 'HttpClient', 'System.Net', 'TcpClient', 'curl', 'wget')) {
        if ($sourceText.IndexOf($forbidden, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { throw ('network term present: ' + $forbidden) }
    }
}

Test-Case 'TextRules.ps1 and this test are strictly 7-bit ASCII' {
    foreach ($fileName in @((Join-Path $chapterDir 'TextRules.ps1'), $PSCommandPath)) {
        foreach ($byteValue in [System.IO.File]::ReadAllBytes($fileName)) {
            if ($byteValue -gt 127) { throw ('non-ASCII byte in ' + $fileName) }
        }
    }
}

# --- outbox ----------------------------------------------------------------------------------

Test-Case 'outbox appends JSON Lines without BOM, round-trips, and renders plain lines within width' {
    $tempFolder = Join-Path ([System.IO.Path]::GetTempPath()) ('textrules-test-' + [guid]::NewGuid().ToString('N'))
    try {
        $outboxPath = Join-Path (Join-Path $tempFolder 'nested') 'outbox.jsonl'
        $kitchen = New-TestSeries -Room 'kitchen' -Kind 'replay' -Pairs @(@('08:10', 20.0), @('09:00', 18.1))
        $office = New-TestSeries -Room 'office' -Sensor 'T4' -Pairs @(@('14:02', 21.0), @('14:03', 21.0))
        $hall = New-TestSeries -Room 'hall' -Sensor 'T3' -Pairs @(@('14:30', 20.0))
        $records = (Invoke-TestRules -Readings (@($kitchen) + @($office) + @($hall)) -BreakfastTime '08:10').records
        Assert-True ($records.Count -ge 2) 'have records to write'
        $written = Add-TextOutbox -Path $outboxPath -Records $records
        Assert-Equal $records.Count $written
        $bytes = [System.IO.File]::ReadAllBytes($outboxPath)
        Assert-True ($bytes.Length -gt 3) 'file has content'
        Assert-False ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) 'no BOM'
        $lines = @([System.IO.File]::ReadAllLines($outboxPath))
        Assert-Equal $records.Count $lines.Count 'one line per record'
        $back = @(Read-TextOutbox -Path $outboxPath)
        Assert-Equal $records.Count $back.Count
        for ($recordIndex = 0; $recordIndex -lt $records.Count; $recordIndex++) {
            Assert-Equal $records[$recordIndex].text $back[$recordIndex].text 'text survives the file'
            Assert-Equal $records[$recordIndex].rule $back[$recordIndex].rule
            Assert-Equal $records[$recordIndex].kind $back[$recordIndex].kind
            Assert-Equal @($records[$recordIndex].inputs).Count @($back[$recordIndex].inputs).Count 'inputs survive'
        }
        $null = Add-TextOutbox -Path $outboxPath -Records $records
        Assert-Equal (2 * $records.Count) @([System.IO.File]::ReadAllLines($outboxPath)).Count 'second call appends'
        $plain = Format-TextOutboxPlain -Records $back -Width 60
        Assert-True ($plain.Count -ge (2 * $records.Count)) 'a head line and a text line per record'
        foreach ($plainLine in $plain) { Assert-True ($plainLine.Length -le 60) ('line within width: ' + $plainLine) }
        Assert-True (($plain -join ' ') -match 'REPLAY \. not this house') 'replay text is shown with its prefix'
        Assert-Equal 'no texts' (@(Format-TextOutboxPlain -Records @()))[0]
        Assert-Equal 0 (Add-TextOutbox -Path $outboxPath -Records @()) 'nothing to write, nothing appended'
    } finally {
        if (Test-Path -LiteralPath $tempFolder) { Remove-Item -LiteralPath $tempFolder -Recurse -Force }
    }
}

# --- voice (last, so it sees every text made above) -------------------------------------------

Test-Case 'voice: no exclamation marks, no uppercase words but REPLAY, no why-words, ASCII outside the glyphs' {
    Assert-True ($Script:CollectedTexts.Count -ge 8) 'texts were collected from the earlier tests'
    foreach ($textValue in $Script:CollectedTexts) {
        Assert-False ($textValue.Contains('!')) ('no exclamation mark: ' + $textValue)
        $withoutReplay = $textValue.Replace('REPLAY', '')
        Assert-False ([regex]::IsMatch($withoutReplay, '\b[A-Z]{2,}\b')) ('no uppercase words: ' + $textValue)
        Assert-NotMatch $textValue '(?i)\b(cook|cooking|kettle|door|doors|people|someone|because|sorry|please|oven|window)\b' ('no why-words: ' + $textValue)
        Assert-NotMatch $textValue '[\u0001-\u001f]' 'no control characters'
        $stripped = $textValue.Replace($testDegree, 'C').Replace($testPlusMinus, '+-')
        foreach ($character in $stripped.ToCharArray()) {
            if ([int]$character -gt 126) { throw ('unexpected glyph in: ' + $textValue) }
        }
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
