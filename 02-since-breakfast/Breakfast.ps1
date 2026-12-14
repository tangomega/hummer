<#
Script: 02-since-breakfast/Breakfast.ps1
What it does:
  Answers "is the kitchen colder than it was at breakfast?" for any room, exactly:
  1. finds the breakfast reading: the last reading at or before the breakfast time on the same
     day, within 10 minutes (no interpolation);
  2. finds the now reading: the last reading at or before now, within the sensor's cadence;
  3. measures the sensor's repeatability from its own series: 3 standard deviations of
     successive differences in the quiet hours (01:00 to 05:00 local), floored at the sensor's
     step. A fixed offset cancels in a difference on one sensor, so this bound, not the absolute
     accuracy, is what a change needs. It does not cover drift over the hours between readings;
     the answer says so in its inputs;
  4. says 'colder' or 'warmer' only when the change is larger than that bound.
Inputs:
  House readings (HouseReading.ps1 shape) for one sensor, a breakfast time 'HH:mm', and a now time.
Outputs:
  Ordered hashtables with the answer, its bound, its inputs, and the text the screens print.
Units:
  Degrees Celsius; a change of 1 C equals a change of 1 K. Times are local wall-clock DateTime
  values (Kind Unspecified for replay, Local for live).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

# Breakfast and now readings must sit within this many minutes of the instant they stand for.
# The replay recording is sampled every 10 minutes, so a 10-minute window always holds one row
# when the recording has no gap there.
$Script:BreakfastWindowMinutes = 10

# Successive differences count toward repeatability only when the two readings are at most this
# far apart, so a gap in the record is never read as one slow change.
$Script:BreakfastSuccessiveGapMinutes = 15

# Quiet hours (local), when nobody is expected to cook or open doors, so successive changes are
# mostly the sensor's own noise. Taste, declared: 01:00 to 05:00.
$Script:BreakfastQuietStartHour = 1
$Script:BreakfastQuietEndHour = 5

# Fewest successive differences needed before a spread is reported. Below this the bound is '--'.
$Script:BreakfastMinimumDifferences = 30

# Repeatability is 3 standard deviations, the convention Sensirion's datasheets use for
# "repeatability" (SHT4x datasheet, notes to the specification tables).
$Script:BreakfastSigmaMultiple = 3.0

function Get-HouseReadingLocalTime {
    <#
    What it does:
      Returns the local wall-clock time a reading stands for: the recorded local time for replay
      rows (Kind Unspecified, never converted), or observed_utc converted to this machine's local
      time for live rows.
    Inputs:
      Reading [hashtable].
    Outputs:
      [DateTime] or $null when the reading has no usable time.
    #>
    param([Parameter(Mandatory = $true)]$Reading)
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    if ([string]$Reading.kind -eq 'replay') {
        $parsedLocal = [DateTime]::MinValue
        if ([DateTime]::TryParseExact([string]$Reading.recorded_local, 'yyyy-MM-dd HH:mm:ss', $invariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsedLocal)) {
            return $parsedLocal
        }
        return $null
    }
    if ([string]::IsNullOrWhiteSpace([string]$Reading.observed_utc)) { return $null }
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    $instantUtc = [DateTime]::Parse([string]$Reading.observed_utc, $invariantCulture, $styles)
    return $instantUtc.ToLocalTime()
}

function ConvertTo-BreakfastSeries {
    <#
    What it does:
      Turns one sensor's readings into a time-ordered series of {time, celsius}, leaving out
      readings with no value (they are gaps, not zeros).
    Inputs:
      Readings [object[]] - house readings of one sensor.
    Outputs:
      [object[]] of ordered hashtables {time, celsius, reading}, sorted by time.
    #>
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings)
    $pointList = New-Object System.Collections.Generic.List[object]
    foreach ($reading in $Readings) {
        if ($null -eq $reading.celsius) { continue }
        $localTime = Get-HouseReadingLocalTime -Reading $reading
        if ($null -eq $localTime) { continue }
        $pointList.Add([ordered]@{ time = $localTime; celsius = [double]$reading.celsius; reading = $reading })
    }
    return @($pointList.ToArray() | Sort-Object { $_.time })
}

function Measure-SensorRepeatability {
    <#
    What it does:
      Measures a sensor's short-term repeatability from its own record: 3 standard deviations of
      the differences between successive readings taken in the quiet hours, at most 15 minutes
      apart. A difference of two readings already carries both readings' noise, so the result
      bounds a change between two readings directly and is not widened again.
    Inputs:
      Series [object[]] - from ConvertTo-BreakfastSeries.
      StepC [double or null] - the sensor's reporting step; the bound is never smaller than it.
    Outputs:
      Ordered hashtable {bound_c, reason, differences, sigma_c, label, inputs}.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Series,
        $StepC = $null
    )
    $timeArray = New-Object 'DateTime[]' $Series.Count
    $valueArray = New-Object 'double[]' $Series.Count
    for ($pointIndex = 0; $pointIndex -lt $Series.Count; $pointIndex++) {
        $timeArray[$pointIndex] = $Series[$pointIndex].time
        $valueArray[$pointIndex] = [double]$Series[$pointIndex].celsius
    }
    return (Measure-SensorRepeatabilityFromArrays -Times $timeArray -Values $valueArray -StepC $StepC)
}

function Measure-SensorRepeatabilityFromArrays {
    <#
    What it does:
      The same measurement as Measure-SensorRepeatability, on typed arrays (the replay table's
      columns), so a whole 4.5-month recording is measured in about a second. NaN values are gaps.
    Inputs:
      Times [DateTime[]] (ascending, local), Values [double[]], StepC [double or null].
    Outputs:
      Ordered hashtable {bound_c, reason, differences, sigma_c, label, inputs}.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][DateTime[]]$Times,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$Values,
        $StepC = $null
    )
    $differenceList = New-Object System.Collections.Generic.List[double]
    for ($pointIndex = 1; $pointIndex -lt $Times.Count; $pointIndex++) {
        $earlierTime = $Times[$pointIndex - 1]
        $laterTime = $Times[$pointIndex]
        if ([double]::IsNaN($Values[$pointIndex]) -or [double]::IsNaN($Values[$pointIndex - 1])) { continue }
        $gapMinutes = ($laterTime - $earlierTime).TotalMinutes
        if ($gapMinutes -le 0 -or $gapMinutes -gt $Script:BreakfastSuccessiveGapMinutes) { continue }
        $hourOfDay = $laterTime.Hour
        if ($hourOfDay -lt $Script:BreakfastQuietStartHour -or $hourOfDay -ge $Script:BreakfastQuietEndHour) { continue }
        if ($earlierTime.Hour -lt $Script:BreakfastQuietStartHour) { continue }
        $differenceList.Add($Values[$pointIndex] - $Values[$pointIndex - 1])
    }
    $inputList = @(
        ('successive differences in quiet hours {0:00}:00 to {1:00}:00, at most {2} min apart' -f $Script:BreakfastQuietStartHour, $Script:BreakfastQuietEndHour, $Script:BreakfastSuccessiveGapMinutes),
        ('n = ' + $differenceList.Count)
    )
    if ($differenceList.Count -lt $Script:BreakfastMinimumDifferences) {
        return [ordered]@{
            bound_c     = $null
            reason      = ('too few quiet readings ({0} of {1})' -f $differenceList.Count, $Script:BreakfastMinimumDifferences)
            differences = $differenceList.Count
            sigma_c     = $null
            label       = 'C'
            inputs      = $inputList
        }
    }
    $meanDifference = 0.0
    foreach ($differenceValue in $differenceList) { $meanDifference += $differenceValue }
    $meanDifference = $meanDifference / $differenceList.Count
    $sumSquares = 0.0
    foreach ($differenceValue in $differenceList) { $sumSquares += ($differenceValue - $meanDifference) * ($differenceValue - $meanDifference) }
    # Sample standard deviation (n - 1), the usual estimator for a spread from a sample.
    $sigmaValue = [Math]::Sqrt($sumSquares / ($differenceList.Count - 1))
    $boundValue = $Script:BreakfastSigmaMultiple * $sigmaValue
    $flooredNote = ''
    if ($null -ne $StepC -and $boundValue -lt [double]$StepC) {
        $boundValue = [double]$StepC
        $flooredNote = 'floored at the sensor step'
    }
    if ($boundValue -le 0.0) {
        return [ordered]@{
            bound_c     = $null
            reason      = 'no spread in quiet hours and no known step'
            differences = $differenceList.Count
            sigma_c     = $sigmaValue
            label       = 'C'
            inputs      = $inputList
        }
    }
    $inputList += '3 standard deviations (Sensirion repeatability convention)'
    $inputList += 'does not cover drift between the two readings'
    if ($flooredNote) { $inputList += $flooredNote }
    # The bound is rounded up at its own decimals here, once, so the verdict and every place that
    # shows it use the same number (0.1033 becomes 0.2, never 0.1). bound_raw_c keeps the fit.
    $inputList += 'rounded up at its own decimals'
    return [ordered]@{
        bound_c     = (Get-TangoBoundRoundedUp -Bound $boundValue)
        bound_raw_c = $boundValue
        reason      = ''
        differences = $differenceList.Count
        sigma_c     = $sigmaValue
        label       = 'C'
        inputs      = $inputList
    }
}

function Find-BreakfastPoint {
    <#
    What it does:
      Finds the last series point at or before a target local time, within the 10-minute window.
    Inputs:
      Series [object[]], TargetLocal [DateTime].
    Outputs:
      The point, or an ordered hashtable {point = $null; reason}.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Series,
        [Parameter(Mandatory = $true)][DateTime]$TargetLocal,
        [switch]$SameDay
    )
    $bestPoint = $null
    foreach ($point in $Series) {
        if ($point.time -le $TargetLocal) { $bestPoint = $point } else { break }
    }
    if ($null -eq $bestPoint -or ($SameDay -and $bestPoint.time.Date -ne $TargetLocal.Date)) {
        return [ordered]@{ point = $null; reason = ('no reading at or before ' + $TargetLocal.ToString('HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)) }
    }
    if (($TargetLocal - $bestPoint.time).TotalMinutes -gt $Script:BreakfastWindowMinutes) {
        return [ordered]@{ point = $null; reason = ('no reading within {0} min of {1}' -f $Script:BreakfastWindowMinutes, $TargetLocal.ToString('HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)) }
    }
    return [ordered]@{ point = $bestPoint; reason = '' }
}

function Get-BreakfastTargetLocal {
    <#
    What it does:
      Returns the breakfast instant that 'now' compares against: today's breakfast if now is at or
      after it, otherwise yesterday's (and says so).
    Inputs:
      NowLocal [DateTime], BreakfastTime [string 'HH:mm'].
    Outputs:
      Ordered hashtable {target, which = 'today' or 'yesterday'}, or {target = $null; reason}.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$NowLocal,
        [string]$BreakfastTime = ''
    )
    if ([string]::IsNullOrWhiteSpace($BreakfastTime)) {
        return [ordered]@{ target = $null; which = ''; reason = 'breakfast time not set' }
    }
    $parsedTime = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($BreakfastTime, 'HH:mm', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsedTime)) {
        return [ordered]@{ target = $null; which = ''; reason = ('breakfast time "' + $BreakfastTime + '" is not HH:mm') }
    }
    $todayTarget = $NowLocal.Date.AddHours($parsedTime.Hour).AddMinutes($parsedTime.Minute)
    if ($NowLocal -ge $todayTarget) {
        return [ordered]@{ target = $todayTarget; which = 'today'; reason = '' }
    }
    return [ordered]@{ target = $todayTarget.AddDays(-1); which = 'yesterday'; reason = '' }
}

function Build-BreakfastAnswer {
    <#
    What it does:
      Builds the full answer for one room: the breakfast reading, the now reading, the change, its
      measured bound, and the verdict. Every unknown part is '--' with its reason.
    Inputs:
      Room [string], Readings [object[]] (one sensor), NowLocal [DateTime], BreakfastTime [string],
      RepeatabilitySeries [object[]] - optional longer series to measure repeatability from
      (defaults to Readings), StepC [double or null].
    Outputs:
      Ordered hashtable {room, verdict ('colder','warmer','no change','--'), change_c, bound_c,
      reason, breakfast_time, now_time, which_breakfast, breakfast_c, now_c, repeatability, text,
      label 'C', inputs}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        [Parameter(Mandatory = $true)][DateTime]$NowLocal,
        [string]$BreakfastTime = '',
        [object[]]$RepeatabilitySeries = $null,
        $Repeatability = $null,
        $StepC = $null
    )
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $degreeUnit = ([string][char]0x00B0) + 'C'
    $plusMinus = [string][char]0x00B1
    $series = ConvertTo-BreakfastSeries -Readings $Readings
    if ($null -ne $Repeatability) {
        # Measured once by the caller (for example from a whole replay column) and passed in.
        $repeatability = $Repeatability
    } else {
        $repeatSeries = $series
        if ($null -ne $RepeatabilitySeries) { $repeatSeries = ConvertTo-BreakfastSeries -Readings $RepeatabilitySeries }
        $repeatability = Measure-SensorRepeatability -Series $repeatSeries -StepC $StepC
    }

    $answer = [ordered]@{
        room            = $Room
        verdict         = '--'
        change_c        = $null
        bound_c         = $null
        reason          = ''
        breakfast_time  = $null
        now_time        = $null
        which_breakfast = ''
        breakfast_c     = $null
        now_c           = $null
        repeatability   = $repeatability
        text            = ''
        label           = 'C'
        inputs          = @()
    }

    $targetInfo = Get-BreakfastTargetLocal -NowLocal $NowLocal -BreakfastTime $BreakfastTime
    if ($null -eq $targetInfo.target) {
        $answer.reason = $targetInfo.reason
        $answer.text = '-- (' + $answer.reason + ')'
        return $answer
    }
    $answer.which_breakfast = $targetInfo.which
    $breakfastFind = Find-BreakfastPoint -Series $series -TargetLocal $targetInfo.target -SameDay
    $nowFind = Find-BreakfastPoint -Series $series -TargetLocal $NowLocal
    if ($null -eq $breakfastFind.point) {
        $reasonText = $breakfastFind.reason
        if ($targetInfo.which -eq 'yesterday') { $reasonText = $reasonText + ' yesterday' }
        $answer.reason = $reasonText
        $answer.text = '-- (' + $answer.reason + ')'
        return $answer
    }
    if ($null -eq $nowFind.point) {
        $answer.reason = 'no current reading: ' + $nowFind.reason
        $answer.text = '-- (' + $answer.reason + ')'
        return $answer
    }
    $answer.breakfast_time = $breakfastFind.point.time.ToString('yyyy-MM-dd HH:mm', $invariantCulture)
    $answer.now_time = $nowFind.point.time.ToString('yyyy-MM-dd HH:mm', $invariantCulture)
    $answer.breakfast_c = $breakfastFind.point.celsius
    $answer.now_c = $nowFind.point.celsius
    $changeValue = [double]$nowFind.point.celsius - [double]$breakfastFind.point.celsius
    $answer.inputs = @(
        ('breakfast reading at ' + $answer.breakfast_time),
        ('now reading at ' + $answer.now_time),
        'change = now - breakfast, same sensor, so a fixed offset cancels'
    ) + @($repeatability.inputs)

    if ($null -eq $repeatability.bound_c) {
        $answer.reason = 'no change bound: ' + $repeatability.reason
        $answer.text = '-- (' + $answer.reason + ')'
        return $answer
    }
    # Rounded up here too: a bound passed in by a caller (the replay cache) may be the raw fit.
    $boundValue = Get-TangoBoundRoundedUp -Bound ([double]$repeatability.bound_c)
    $answer.change_c = $changeValue
    $answer.bound_c = $boundValue
    $breakfastClock = $breakfastFind.point.time.ToString('HH:mm', $invariantCulture)
    $boundText = Format-TangoPrecisionValue -Value $boundValue -Uncertainty $boundValue
    $sizeText = Format-TangoPrecisionValue -Value ([Math]::Abs($changeValue)) -Uncertainty $boundValue
    $whenText = 'at ' + $breakfastClock
    if ($targetInfo.which -eq 'yesterday') { $whenText = 'at ' + $breakfastClock + ' yesterday' }
    # Judge the change as it is shown: rounded at the bound's decimals. A change of 0.23 against a
    # bound of 0.2 prints as 0.2, so it is not called warmer; the screen and the verdict agree.
    $shownChange = [Math]::Round([Math]::Abs($changeValue), [int](Get-TangoDecimalPlaces -Uncertainty $boundValue), [System.MidpointRounding]::AwayFromZero)
    if ($shownChange -le $boundValue) {
        $answer.verdict = 'no change'
        $answer.text = "no change larger than $plusMinus $boundText $degreeUnit since $breakfastClock"
        if ($targetInfo.which -eq 'yesterday') { $answer.text = $answer.text + ' yesterday' }
    } elseif ($changeValue -lt 0) {
        $answer.verdict = 'colder'
        $answer.text = "$sizeText $degreeUnit colder than $whenText $plusMinus $boundText $degreeUnit"
    } else {
        $answer.verdict = 'warmer'
        $answer.text = "$sizeText $degreeUnit warmer than $whenText $plusMinus $boundText $degreeUnit"
    }
    return $answer
}
