<#
Script: 02-since-breakfast/TextRules.ps1
What it does:
  The text rules of chapter 2: four small pure rules that decide when a short plain text is worth
  writing, and an outbox that keeps those texts in a LOCAL FILE ONLY.
  Nothing here is ever sent anywhere: there is no SMS, no email, no web request and no socket in
  this file. The outbox is a text file on this machine that a person may read; sending it
  somewhere else, if ever wanted, would be a separate, explicit step in a later chapter.

  The rules (each returns zero or more text records):
    1. breakfast-change    a room's change since breakfast is more than 1.0 C beyond its own bound
                           (|change| - bound > 1.0). At most once per room per day.
    2. fast-change         within any 30-minute span a room changed by more than 3 times its
                           repeatability bound. After one text, the same room stays quiet for the
                           next 2 hours so one ramp is one text.
    3. silent-sensor       a live sensor has had no reading for more than 15 whole minutes. One text
                           per silence (the same last reading is never reported twice). Never for
                           replay readings, which are a recording and cannot fall silent.
    4. outside-below-zero  an 'outside air' reading is below 0 C by more than its own absolute
                           bound. With no absolute bound the rule does not fire and records why.
                           One text per spell below zero.

  The texts report temperatures only. They never say who, what or why. Every number in a text
  comes from a reading, a measured bound, or a count of minutes between two readings.
  Replay readings put the prefix 'REPLAY . not this house . ' in front of the text.

Inputs:
  House readings (HouseReading.ps1 shape), a map of room to repeatability bound in C (measured
  by Breakfast.ps1 from the ledger), a breakfast time 'HH:mm', the rule state from the last run,
  and optionally the instant to count silence up to.
Outputs:
  Ordered hashtables {rule, room, text, at, inputs, kind} (the text records), the new rule state,
  and a list of skipped checks with their reasons. The outbox is JSON Lines, UTF-8 without BOM.
Units:
  Temperatures and bounds in degrees Celsius (a change of 1 C equals 1 K). Times are the readings'
  own: recorded local text for replay, UTC instants ('Z') for live rows; clock times inside the
  texts are local wall-clock HH:mm.
Compatibility:
  Strictly 7-bit ASCII (glyphs from code points); Windows PowerShell 5.1 and PowerShell 7
  (Windows/Linux). Uses only file functions of the .NET base library for the outbox.
#>

if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'HouseReading.ps1')
}
if (-not (Get-Command Build-BreakfastAnswer -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'Breakfast.ps1')
}

# Rule 1: the change beyond the bound must be larger than this many degrees (declared taste).
$Script:TextRulesBreakfastBeyondC = 1.0

# Rule 2: the span in minutes, and how many bounds the change must exceed (declared taste).
$Script:TextRulesFastSpanMinutes = 30
# After a fast-change text the same room stays quiet for 2 hours: on the replay week a 30-minute
# quiet gave about 30 texts a day from ordinary heating swings, which is noise, not news.
$Script:TextRulesFastQuietMinutes = 120
$Script:TextRulesFastBoundMultiple = 3.0

# Rule 3: more than this many whole minutes without a reading is silence (declared taste).
$Script:TextRulesSilentMinutes = 15

# Float comparison slack, so a change of exactly the edge value never fires because of binary
# rounding (for example 0.1 * 3 is 0.30000000000000004).
$Script:TextRulesTolerance = 1.0e-9

$Script:TextRulesReplayPrefix = 'REPLAY . not this house . '
$Script:TextRulesDegreeUnit = ([string][char]0x00B0) + 'C'
$Script:TextRulesPlusMinus = [string][char]0x00B1
$Script:TextRulesStateNames = @('breakfast_fired', 'fast_last', 'silent_last', 'outside_below')
$Script:TextRulesLocalFormat = 'yyyy-MM-dd HH:mm:ss'

function Get-TextRuleMapPairs {
    <#
    What it does:
      Lists the key/value pairs of a map that is either a hashtable or the parsed-JSON object a
      saved state turns into, so a state can round-trip through a file.
    Inputs:
      Map [object or null].
    Outputs:
      [object[]] of ordered hashtables {key, value}.
    #>
    param($Map)
    $pairList = New-Object System.Collections.Generic.List[object]
    if ($null -eq $Map) { return @() }
    if ($Map -is [System.Collections.IDictionary]) {
        foreach ($mapKey in @($Map.Keys)) { $pairList.Add([ordered]@{ key = [string]$mapKey; value = $Map[$mapKey] }) }
    } else {
        foreach ($mapProperty in $Map.PSObject.Properties) { $pairList.Add([ordered]@{ key = [string]$mapProperty.Name; value = $mapProperty.Value }) }
    }
    return $pairList.ToArray()
}

function New-TextRuleState {
    <#
    What it does:
      Builds an empty rule state. The state remembers only what stops a text repeating: which
      room-days already had a breakfast text, when each room last had a fast-change text, which
      silent sensors were already reported, which outside sensors are in a spell below zero.
    Inputs:
      none.
    Outputs:
      Ordered hashtable of four string-to-string maps; it serialises to JSON as it is.
    #>
    $newState = [ordered]@{}
    foreach ($stateName in $Script:TextRulesStateNames) { $newState[$stateName] = @{} }
    return $newState
}

function Copy-TextRuleState {
    <#
    What it does:
      Returns a deep copy of a state (or an empty state for $null), so a rule never changes the
      state its caller holds.
    Inputs:
      State [hashtable, parsed JSON object or null].
    Outputs:
      Ordered hashtable as New-TextRuleState.
    #>
    param($State = $null)
    $copy = New-TextRuleState
    if ($null -eq $State) { return $copy }
    foreach ($stateName in $Script:TextRulesStateNames) {
        $sourceMap = $null
        if ($State -is [System.Collections.IDictionary]) {
            if ($State.Contains($stateName)) { $sourceMap = $State[$stateName] }
        } elseif ($null -ne $State.PSObject.Properties[$stateName]) {
            $sourceMap = $State.PSObject.Properties[$stateName].Value
        }
        foreach ($pair in (Get-TextRuleMapPairs -Map $sourceMap)) { $copy[$stateName][$pair.key] = [string]$pair.value }
    }
    return $copy
}

function Test-TextRuleBound {
    <#
    What it does:
      Says whether a bound is a usable positive finite number.
    Inputs:
      Bound [object or null].
    Outputs:
      [bool]
    #>
    param($Bound)
    if ($null -eq $Bound) { return $false }
    try { $boundValue = [double]$Bound } catch { return $false }
    return ($boundValue -gt 0.0 -and -not [double]::IsNaN($boundValue) -and -not [double]::IsInfinity($boundValue))
}

function New-TextRuleRecord {
    <#
    What it does:
      Builds one text record. Replay readings get the 'REPLAY . not this house . ' prefix so a text
      from the recording can never be mistaken for this house.
    Inputs:
      Rule [string], Room [string], Label [string] (the name printed before the colon), Body [string],
      Kind [string] (reading kind), At [string] (time text of the reading that decided it),
      Inputs [string[]].
    Outputs:
      Ordered hashtable {rule, room, text, at, inputs, kind}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Rule,
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][string]$Body,
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][string]$At,
        [string[]]$Inputs = @()
    )
    $textValue = $Label + ': ' + $Body
    if ($Kind -eq 'replay') { $textValue = $Script:TextRulesReplayPrefix + $textValue }
    return [ordered]@{
        rule   = $Rule
        room   = $Room
        text   = $textValue
        at     = $At
        inputs = @($Inputs)
        kind   = $Kind
    }
}

function New-TextRuleSkip {
    <#
    What it does:
      Builds one skipped-check record: a rule that could not be judged, and why.
    Inputs:
      Rule [string], Room [string], Reason [string].
    Outputs:
      Ordered hashtable {rule, room, reason}.
    #>
    param([string]$Rule, [string]$Room, [string]$Reason)
    return [ordered]@{ rule = $Rule; room = $Room; reason = $Reason }
}

function Format-TextRuleClock {
    <#
    What it does:
      Formats a local DateTime as HH:mm.
    Inputs:
      Time [DateTime].
    Outputs:
      [string]
    #>
    param([Parameter(Mandatory = $true)][DateTime]$Time)
    return $Time.ToString('HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Get-TextRuleBreakfastChange {
    <#
    What it does:
      Rule 1. Walks one sensor's readings in time order. On each day, from the breakfast time on,
      the first reading whose change since the breakfast reading is more than 1.0 C beyond the
      bound (|change| - bound > 1.0) makes one text; that room-day is then closed in the state.
      The breakfast reading and the wording come from Build-BreakfastAnswer, unchanged.
    Inputs:
      Room [string], Readings [object[]] (one sensor), BoundC [double or null] (the room's
      repeatability), BreakfastTime [string 'HH:mm'], State [state or null].
    Outputs:
      Ordered hashtable {records, skipped, state}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        $BoundC = $null,
        [string]$BreakfastTime = '',
        $State = $null
    )
    $ruleName = 'breakfast-change'
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $workState = Copy-TextRuleState -State $State
    $recordList = New-Object System.Collections.Generic.List[object]
    $skipList = New-Object System.Collections.Generic.List[object]
    $result = [ordered]@{ records = @(); skipped = @(); state = $workState }

    if ([string]::IsNullOrWhiteSpace($BreakfastTime)) {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason 'breakfast time not set')
        return $result
    }
    $parsedBreakfast = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($BreakfastTime, 'HH:mm', $invariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsedBreakfast)) {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason ('breakfast time "' + $BreakfastTime + '" is not HH:mm'))
        return $result
    }
    if (-not (Test-TextRuleBound -Bound $BoundC)) {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason 'no repeatability bound for this room')
        return $result
    }
    $boundValue = [double]$BoundC
    $series = @(ConvertTo-BreakfastSeries -Readings $Readings)
    $breakfastCache = @{}
    $reportedMissingDays = @{}

    foreach ($point in $series) {
        $dayStart = $point.time.Date
        $dayText = $dayStart.ToString('yyyy-MM-dd', $invariantCulture)
        $stateKey = $Room + '|' + $dayText
        if ($workState.breakfast_fired.ContainsKey($stateKey)) { continue }
        $breakfastTarget = $dayStart.AddHours($parsedBreakfast.Hour).AddMinutes($parsedBreakfast.Minute)
        if ($point.time -lt $breakfastTarget) { continue }
        if (-not $breakfastCache.ContainsKey($dayText)) {
            $breakfastCache[$dayText] = Find-BreakfastPoint -Series $series -TargetLocal $breakfastTarget
        }
        $breakfastFind = $breakfastCache[$dayText]
        if ($null -eq $breakfastFind.point) {
            if (-not $reportedMissingDays.ContainsKey($dayText)) {
                $reportedMissingDays[$dayText] = $true
                $skipList.Add((New-TextRuleSkip -Rule $ruleName -Room $Room -Reason ($dayText + ': ' + $breakfastFind.reason)))
            }
            continue
        }
        $changeValue = [double]$point.celsius - [double]$breakfastFind.point.celsius
        $beyondValue = [Math]::Abs($changeValue) - $boundValue
        if (($beyondValue - $Script:TextRulesBreakfastBeyondC) -le $Script:TextRulesTolerance) { continue }

        $dayReadings = @($series | Where-Object { $_.time.Date -eq $dayStart -and $_.time -le $point.time } | ForEach-Object { $_.reading })
        $repeatabilityGiven = [ordered]@{
            bound_c = $boundValue
            reason  = ''
            inputs  = @('repeatability bound for this room, measured from its own ledger (passed in)')
        }
        $answer = Build-BreakfastAnswer -Room $Room -Readings $dayReadings -NowLocal $point.time -BreakfastTime $BreakfastTime -Repeatability $repeatabilityGiven
        if ($answer.verdict -ne 'colder' -and $answer.verdict -ne 'warmer') { continue }
        $ruleInputs = @($answer.inputs) + @('rule: change beyond the bound is more than 1.0 C (|change| - bound > 1.0)')
        $recordList.Add((New-TextRuleRecord -Rule $ruleName -Room $Room -Label $Room -Body $answer.text -Kind ([string]$point.reading.kind) `
                    -At (Get-HouseReadingTimeText -Reading $point.reading) -Inputs $ruleInputs))
        $workState.breakfast_fired[$stateKey] = $point.time.ToString($Script:TextRulesLocalFormat, $invariantCulture)
    }
    $result.records = $recordList.ToArray()
    $result.skipped = $skipList.ToArray()
    return $result
}

function Get-TextRuleFastChange {
    <#
    What it does:
      Rule 2. Walks one sensor's readings in time order. At each reading, looks back over the last
      30 minutes; if any earlier reading differs by more than 3 times the bound, writes one text
      naming the largest such change and the two times. After a text the room stays quiet for 30
      minutes (state), so one ramp is one text.
    Inputs:
      Room [string], Readings [object[]] (one sensor), BoundC [double or null], State [state or null].
    Outputs:
      Ordered hashtable {records, skipped, state}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        $BoundC = $null,
        $State = $null
    )
    $ruleName = 'fast-change'
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $workState = Copy-TextRuleState -State $State
    $recordList = New-Object System.Collections.Generic.List[object]
    $result = [ordered]@{ records = @(); skipped = @(); state = $workState }
    if (-not (Test-TextRuleBound -Bound $BoundC)) {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason 'no repeatability bound for this room')
        return $result
    }
    $boundValue = [double]$BoundC
    $limitValue = $Script:TextRulesFastBoundMultiple * $boundValue
    $series = @(ConvertTo-BreakfastSeries -Readings $Readings)
    $quietUntil = $null
    if ($workState.fast_last.ContainsKey($Room)) {
        $savedTime = [DateTime]::MinValue
        if ([DateTime]::TryParseExact([string]$workState.fast_last[$Room], $Script:TextRulesLocalFormat, $invariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$savedTime)) {
            $quietUntil = $savedTime.AddMinutes($Script:TextRulesFastQuietMinutes)
        }
    }
    $lowIndex = 0
    for ($pointIndex = 0; $pointIndex -lt $series.Count; $pointIndex++) {
        $laterPoint = $series[$pointIndex]
        while ($lowIndex -lt $pointIndex -and ($laterPoint.time - $series[$lowIndex].time).TotalMinutes -gt $Script:TextRulesFastSpanMinutes) { $lowIndex++ }
        if ($null -ne $quietUntil -and $laterPoint.time -lt $quietUntil) { continue }
        $bestIndex = -1
        $bestSize = 0.0
        for ($earlierIndex = $lowIndex; $earlierIndex -lt $pointIndex; $earlierIndex++) {
            $sizeValue = [Math]::Abs([double]$laterPoint.celsius - [double]$series[$earlierIndex].celsius)
            if ($sizeValue -gt $bestSize) { $bestSize = $sizeValue; $bestIndex = $earlierIndex }
        }
        if ($bestIndex -lt 0) { continue }
        if (($bestSize - $limitValue) -le $Script:TextRulesTolerance) { continue }

        $earlierPoint = $series[$bestIndex]
        $changeValue = [double]$laterPoint.celsius - [double]$earlierPoint.celsius
        $directionWord = 'warmer'
        if ($changeValue -lt 0) { $directionWord = 'colder' }
        $spanMinutes = [int][Math]::Round(($laterPoint.time - $earlierPoint.time).TotalMinutes)
        $sizeText = Format-TangoPrecisionValue -Value $bestSize -Uncertainty $boundValue
        $boundText = Format-TangoPrecisionValue -Value $boundValue -Uncertainty $boundValue
        $bodyText = '{0} {1} {2} in {3} min ({4} to {5}) {6} {7} {1}' -f $sizeText, $Script:TextRulesDegreeUnit, $directionWord, $spanMinutes, `
            (Format-TextRuleClock -Time $earlierPoint.time), (Format-TextRuleClock -Time $laterPoint.time), $Script:TextRulesPlusMinus, $boundText
        $ruleInputs = @(
            ('reading at ' + (Get-HouseReadingTimeText -Reading $earlierPoint.reading)),
            ('reading at ' + (Get-HouseReadingTimeText -Reading $laterPoint.reading)),
            'change = later - earlier, same sensor, so a fixed offset cancels',
            ('rule: change is more than 3 times the repeatability bound within ' + $Script:TextRulesFastSpanMinutes + ' min'),
            'bound: repeatability for this room, measured from its own ledger (passed in)'
        )
        $recordList.Add((New-TextRuleRecord -Rule $ruleName -Room $Room -Label $Room -Body $bodyText -Kind ([string]$laterPoint.reading.kind) `
                    -At (Get-HouseReadingTimeText -Reading $laterPoint.reading) -Inputs $ruleInputs))
        $workState.fast_last[$Room] = $laterPoint.time.ToString($Script:TextRulesLocalFormat, $invariantCulture)
        $quietUntil = $laterPoint.time.AddMinutes($Script:TextRulesFastQuietMinutes)
    }
    $result.records = $recordList.ToArray()
    return $result
}

function Get-TextRuleSilentSensor {
    <#
    What it does:
      Rule 3. Looks at one sensor's newest reading that has a value; if it is more than 15 whole
      minutes older than now, writes one text 'room: no reading since HH:mm (N min)'. The same last
      reading is never reported twice (state). Never for replay readings.
    Inputs:
      Room [string], Readings [object[]] (one sensor), NowLocal [DateTime or null], State [state or null].
    Outputs:
      Ordered hashtable {records, skipped, state}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        $NowLocal = $null,
        $State = $null
    )
    $ruleName = 'silent-sensor'
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $workState = Copy-TextRuleState -State $State
    $result = [ordered]@{ records = @(); skipped = @(); state = $workState }
    if ($Readings.Count -eq 0) { return $result }
    $kindText = [string]$Readings[0].kind
    if ($kindText -eq 'replay') {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason 'replay readings are a recording, not a live sensor')
        return $result
    }
    if ($null -eq $NowLocal) {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason 'no current time to count silence from')
        return $result
    }
    $series = @(ConvertTo-BreakfastSeries -Readings $Readings)
    if ($series.Count -eq 0) {
        $result.skipped = @(New-TextRuleSkip -Rule $ruleName -Room $Room -Reason 'no reading with a value, so no time to count from')
        return $result
    }
    $lastPoint = $series[$series.Count - 1]
    $silentMinutes = [int][Math]::Floor(([DateTime]$NowLocal - $lastPoint.time).TotalMinutes)
    if ($silentMinutes -le $Script:TextRulesSilentMinutes) { return $result }
    $lastText = $lastPoint.time.ToString($Script:TextRulesLocalFormat, $invariantCulture)
    $stateKey = $Room + '|' + [string]$lastPoint.reading.sensor
    if ($workState.silent_last.ContainsKey($stateKey) -and [string]$workState.silent_last[$stateKey] -eq $lastText) { return $result }

    $labelText = $Room
    if ([string]$lastPoint.reading.quantity -ne 'air') { $labelText = $Room + ' ' + [string]$lastPoint.reading.quantity }
    $bodyText = 'no reading since {0} ({1} min)' -f (Format-TextRuleClock -Time $lastPoint.time), $silentMinutes
    $nowUtcText = ([DateTime]$NowLocal).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $invariantCulture)
    $ruleInputs = @(
        ('last reading with a value at ' + (Get-HouseReadingTimeText -Reading $lastPoint.reading)),
        ('counted up to ' + $nowUtcText),
        'rule: more than 15 whole minutes without a reading'
    )
    $result.records = @(New-TextRuleRecord -Rule $ruleName -Room $Room -Label $labelText -Body $bodyText -Kind $kindText -At $nowUtcText -Inputs $ruleInputs)
    $workState.silent_last[$stateKey] = $lastText
    return $result
}

function Get-TextRuleOutsideBelowZero {
    <#
    What it does:
      Rule 4. Walks one 'outside air' sensor's readings in time order. A reading below 0 C by more
      than its own absolute bound ((0 - value) > bound) makes one text and opens a spell; the spell
      ends at the first reading at or above 0 C. A reading with no absolute bound never fires; the
      reason is recorded once.
    Inputs:
      Room [string], Readings [object[]] (one sensor), State [state or null].
    Outputs:
      Ordered hashtable {records, skipped, state}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        $State = $null
    )
    $ruleName = 'outside-below-zero'
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $workState = Copy-TextRuleState -State $State
    $recordList = New-Object System.Collections.Generic.List[object]
    $skipList = New-Object System.Collections.Generic.List[object]
    $reportedNoBound = $false
    $series = @(ConvertTo-BreakfastSeries -Readings $Readings)
    foreach ($point in $series) {
        $reading = $point.reading
        $stateKey = $Room + '|' + [string]$reading.sensor
        if ([double]$point.celsius -ge 0.0) {
            if ($workState.outside_below.ContainsKey($stateKey)) { $workState.outside_below.Remove($stateKey) }
            continue
        }
        if (-not (Test-TextRuleBound -Bound $reading.uncertainty_c)) {
            if (-not $reportedNoBound) {
                $reportedNoBound = $true
                $reasonText = [string]$reading.uncertainty_reason
                if ([string]::IsNullOrWhiteSpace($reasonText)) { $reasonText = 'no bound' }
                $skipList.Add((New-TextRuleSkip -Rule $ruleName -Room $Room -Reason ('no absolute bound: ' + $reasonText)))
            }
            continue
        }
        $boundValue = [double]$reading.uncertainty_c
        $beyondValue = (0.0 - [double]$point.celsius) - $boundValue
        if ($beyondValue -le $Script:TextRulesTolerance) { continue }
        if ($workState.outside_below.ContainsKey($stateKey)) { continue }
        $valueText = Format-TangoPrecisionValue -Value ([double]$point.celsius) -Uncertainty $boundValue
        $boundText = Format-TangoPrecisionValue -Value $boundValue -Uncertainty $boundValue
        $bodyText = 'outside air {0} {1} {2} {3} {1}, below 0 {1}' -f $valueText, $Script:TextRulesDegreeUnit, $Script:TextRulesPlusMinus, $boundText
        $ruleInputs = @(
            ('reading at ' + (Get-HouseReadingTimeText -Reading $reading)),
            ('absolute bound stated by the source: ' + $boundText + ' C'),
            'rule: value is below 0 C by more than its bound',
            'one text per spell: ends at the first reading at or above 0 C'
        )
        $recordList.Add((New-TextRuleRecord -Rule $ruleName -Room $Room -Label $Room -Body $bodyText -Kind ([string]$reading.kind) `
                    -At (Get-HouseReadingTimeText -Reading $reading) -Inputs $ruleInputs))
        $workState.outside_below[$stateKey] = $point.time.ToString($Script:TextRulesLocalFormat, $invariantCulture)
    }
    return [ordered]@{ records = $recordList.ToArray(); skipped = $skipList.ToArray(); state = $workState }
}

function Get-TextRuleBoundFor {
    <#
    What it does:
      Looks up a room's repeatability bound in the caller's map (hashtable or object); $null if absent.
    Inputs:
      Repeatability [map], Room [string].
    Outputs:
      [double or null]
    #>
    param($Repeatability, [string]$Room)
    if ($null -eq $Repeatability) { return $null }
    foreach ($pair in (Get-TextRuleMapPairs -Map $Repeatability)) {
        if ($pair.key -eq $Room) {
            if (Test-TextRuleBound -Bound $pair.value) { return [double]$pair.value }
            return $null
        }
    }
    return $null
}

function Invoke-TextRules {
    <#
    What it does:
      Runs all four rules over a set of readings and returns the texts to write. Pure: it reads no
      sensor, no clock, no network, and writes no file; it returns the new state for the caller to
      keep. Readings are grouped by room and sensor, in time order.
      Rules 1 and 2 look at 'air' readings only, rule 3 at every live or fixture sensor, rule 4 at
      'outside air' only.
    Inputs:
      Readings [object[]] house readings; Repeatability [map room -> bound in C];
      BreakfastTime [string 'HH:mm' or '']; State [state from the last run, or $null];
      NowLocal [DateTime or $null] the local instant silence is counted up to; when omitted, the
      latest reading time in Readings (so a batch is judged as of its own newest reading).
    Outputs:
      Ordered hashtable {records, state, skipped}.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        $Repeatability = $null,
        [string]$BreakfastTime = '',
        $State = $null,
        $NowLocal = $null
    )
    $workState = Copy-TextRuleState -State $State
    $recordList = New-Object System.Collections.Generic.List[object]
    $skipList = New-Object System.Collections.Generic.List[object]

    $groupMap = @{}
    $latestLocal = $null
    foreach ($reading in $Readings) {
        $groupKey = ([string]$reading.room) + [string][char]31 + ([string]$reading.sensor)
        if (-not $groupMap.ContainsKey($groupKey)) { $groupMap[$groupKey] = New-Object System.Collections.Generic.List[object] }
        $groupMap[$groupKey].Add($reading)
        if ($null -ne $reading.celsius) {
            $readingLocal = Get-HouseReadingLocalTime -Reading $reading
            if ($null -ne $readingLocal -and ($null -eq $latestLocal -or $readingLocal -gt $latestLocal)) { $latestLocal = $readingLocal }
        }
    }
    $nowValue = $NowLocal
    if ($null -eq $nowValue) { $nowValue = $latestLocal }

    foreach ($groupKey in @($groupMap.Keys | Sort-Object)) {
        $groupReadings = $groupMap[$groupKey].ToArray()
        $roomName = [string]$groupReadings[0].room
        $quantityName = [string]$groupReadings[0].quantity
        $boundValue = Get-TextRuleBoundFor -Repeatability $Repeatability -Room $roomName
        $stepResults = New-Object System.Collections.Generic.List[object]

        if ($quantityName -eq 'air') {
            $stepResult = Get-TextRuleBreakfastChange -Room $roomName -Readings $groupReadings -BoundC $boundValue -BreakfastTime $BreakfastTime -State $workState
            $workState = $stepResult.state
            $stepResults.Add($stepResult)
            $stepResult = Get-TextRuleFastChange -Room $roomName -Readings $groupReadings -BoundC $boundValue -State $workState
            $workState = $stepResult.state
            $stepResults.Add($stepResult)
        }
        $stepResult = Get-TextRuleSilentSensor -Room $roomName -Readings $groupReadings -NowLocal $nowValue -State $workState
        $workState = $stepResult.state
        $stepResults.Add($stepResult)
        if ($quantityName -eq 'outside air') {
            $stepResult = Get-TextRuleOutsideBelowZero -Room $roomName -Readings $groupReadings -State $workState
            $workState = $stepResult.state
            $stepResults.Add($stepResult)
        }
        foreach ($oneResult in $stepResults) {
            foreach ($oneRecord in @($oneResult.records)) { $recordList.Add($oneRecord) }
            foreach ($oneSkip in @($oneResult.skipped)) { $skipList.Add($oneSkip) }
        }
    }
    $sortedRecords = @($recordList.ToArray() | Sort-Object -Property @{ Expression = { $_.at } }, @{ Expression = { $_.rule } }, @{ Expression = { $_.room } })
    return [ordered]@{
        records = $sortedRecords
        state   = $workState
        skipped = $skipList.ToArray()
    }
}

function Add-TextOutbox {
    <#
    What it does:
      Appends text records to the local outbox file as JSON Lines (one record per line), UTF-8
      without a BOM. This is the only place the texts go: a file on this machine. Nothing is sent.
    Inputs:
      Path [string] the outbox file (created, with its folder, if missing); Records [object[]].
    Outputs:
      [int] the number of lines appended.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Records
    )
    $folderPath = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($Path))
    if (-not [string]::IsNullOrEmpty($folderPath) -and -not (Test-Path -LiteralPath $folderPath)) {
        New-Item -ItemType Directory -Path $folderPath -Force | Out-Null
    }
    $lineList = New-Object System.Collections.Generic.List[string]
    foreach ($record in $Records) {
        $plainRecord = [ordered]@{
            rule   = [string]$record.rule
            room   = [string]$record.room
            text   = [string]$record.text
            at     = [string]$record.at
            inputs = @($record.inputs | ForEach-Object { [string]$_ })
            kind   = [string]$record.kind
        }
        $lineList.Add(($plainRecord | ConvertTo-Json -Compress -Depth 4))
    }
    if ($lineList.Count -eq 0) { return 0 }
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::AppendAllText($Path, (($lineList.ToArray() -join "`n") + "`n"), $utf8NoBom)
    return $lineList.Count
}

function Read-TextOutbox {
    <#
    What it does:
      Reads the outbox file back into records (the inverse of Add-TextOutbox).
    Inputs:
      Path [string].
    Outputs:
      [object[]] parsed records {rule, room, text, at, inputs, kind}; empty if the file is missing.
    #>
    param([Parameter(Mandatory = $true)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return @() }
    $recordList = New-Object System.Collections.Generic.List[object]
    foreach ($lineText in [System.IO.File]::ReadAllLines($Path, (New-Object System.Text.UTF8Encoding($false)))) {
        if ([string]::IsNullOrWhiteSpace($lineText)) { continue }
        $recordList.Add(($lineText | ConvertFrom-Json))
    }
    return $recordList.ToArray()
}

function Split-TextRuleLine {
    <#
    What it does:
      Wraps text at spaces so no line is longer than Width.
    Inputs:
      Text [string], Width [int], Indent [string] put before every line.
    Outputs:
      [string[]]
    #>
    param([string]$Text, [int]$Width, [string]$Indent = '')
    $lineList = New-Object System.Collections.Generic.List[string]
    $currentLine = $Indent
    $lineHasWord = $false
    foreach ($wordText in ($Text -split ' ')) {
        if ($wordText.Length -eq 0) { continue }
        if ($lineHasWord -and ($currentLine.Length + 1 + $wordText.Length) -gt $Width) {
            $lineList.Add($currentLine)
            $currentLine = $Indent + $wordText
        } elseif ($lineHasWord) {
            $currentLine = $currentLine + ' ' + $wordText
        } else {
            $currentLine = $currentLine + $wordText
        }
        $lineHasWord = $true
    }
    $lineList.Add($currentLine)
    return $lineList.ToArray()
}

function Format-TextOutboxPlain {
    <#
    What it does:
      Renders records as the lines a human reads: a line with when and which rule, then the text
      itself wrapped under it. No line is wider than Width.
    Inputs:
      Records [object[]] (from Invoke-TextRules or Read-TextOutbox), Width [int] default 100.
    Outputs:
      [string[]] lines; 'no texts' when there are none.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Records,
        [int]$Width = 100
    )
    if ($Width -lt 20) { $Width = 20 }
    $lineList = New-Object System.Collections.Generic.List[string]
    foreach ($record in $Records) {
        $headText = ([string]$record.at) + ' . ' + ([string]$record.rule)
        foreach ($wrapped in (Split-TextRuleLine -Text $headText -Width $Width)) { $lineList.Add($wrapped) }
        foreach ($wrapped in (Split-TextRuleLine -Text ([string]$record.text) -Width $Width -Indent '  ')) { $lineList.Add($wrapped) }
    }
    if ($lineList.Count -eq 0) { return @('no texts') }
    return $lineList.ToArray()
}
