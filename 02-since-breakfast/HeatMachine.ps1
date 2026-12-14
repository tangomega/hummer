<#
Script: 02-since-breakfast/HeatMachine.ps1
What it does:
  The "house as a heat machine" maths for chapter 2. It looks for stretches of a room's
  temperature series where the room only cooled (no heat visibly added), fits Newton's law of
  cooling to each stretch, and turns the fits into one cooling time constant (tau) per room and
  a leakiness ranking across rooms.

  Model (Newton's law of cooling, lumped capacitance): with no heat added,
      excess(t) = T_room(t) - T_out(t)  falls as  excess(0) * exp(-t / tau)
  so  ln(excess) = a - t / tau  is a straight line in time, with slope = -1 / tau.
  A short tau means heat leaves the room faster than a long tau. See research/newton-cooling.md.

  Method, in order:
    1. Find-HeatMachineCoolingWindows: cut the series into "cooling windows": contiguous runs of
       at least MinimumPoints readings (default 18 = 3 hours at 10-minute spacing) in which
       - the room reading never rises by more than the room's repeatability bound between
         successive points (so a rise bigger than sensor noise ends the window),
       - outside is available at every point,
       - the excess stays positive and at or above MinimumExcessC (default 2 C), and
       - successive points are not further apart than the gap limit (no hidden missing data).
       A run of full length is then still rejected, with a reason, when
       - the room's net drop over the run (first minus last reading) is not larger than the
         repeatability bound: a room that held flat or warmed did not visibly cool, and a fit
         there would only be fitting the outside air moving. A moving outside is otherwise
         allowed: the fit uses the excess (room minus outside) at each point.
    2. Measure-HeatMachineCoolingFit: ordinary least squares of ln(excess) on time in hours.
       tau = -1 / slope. The 2-sigma bound is 2 * standard error of the slope, propagated with
       d tau = tau^2 * d slope. This is a statistical bound of the fit only.
    3. Build-HeatMachineRoomSummary: fit every window, reject a window whose slope is not
       negative or whose R^2 is below MinimumRSquared (the reason is kept), and combine the
       accepted windows per room: the MEDIAN tau, with the SPREAD (min..max) of the accepted
       windows' taus. The spread is the range of the windows, not a statistical bound.
    4. Build-HeatMachineRanking: rooms ordered by median tau ascending (shortest tau = heat
       leaves fastest = most leaky). A room gets a rank number only when its spread (min..max
       of its windows, or tau +- its 2-sigma bound for one window) overlaps no other room's
       spread. Overlapping rooms and rooms with no accepted window get '--' and a reason.

Inputs:
  Times [double[]]        hours, any origin, strictly increasing (e.g. hours since the first reading).
  RoomCelsius [double[]]  the room's air readings in C, same length as Times.
  OutsideCelsius [double[]] outside air in C at the same instants; a missing value is [double]::NaN.
  RepeatabilityC [double] the room sensor's repeatability bound in C (from the ledger, 'C' label).
Outputs:
  Ordered hashtables as described on each function. Unknown values are $null with a reason field,
  never 0 and never a default.
Units:
  Temperatures in degrees Celsius (a difference of 1 C is a difference of 1 K). Time in hours.
  tau in hours. slope in 1/hour. R^2 is unitless.
What it does not claim:
  The tool reports temperatures only. A tau is how fast a room's temperature fell toward
  outside during a window. It says nothing about why (no claims about people, doors, heating,
  sun or wind), and the fit bound does not include sensor drift, a changing outside air that
  the model does not capture, or the model being wrong.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

# All number formatting and parsing in this file uses the invariant culture so a comma-decimal
# locale can never change a printed value.
$Script:HeatMachineCulture = [System.Globalization.CultureInfo]::InvariantCulture

# Plus-minus sign drawn from its code point so the source stays ASCII.
$Script:HeatMachinePlusMinus = [string][char]0x00B1

# Defaults. 18 points = 3 hours at 10-minute spacing (the ledger's usual spacing): long enough
# that a straight line on ln(excess) is a meaningful fit. 2 C minimum excess keeps ln(excess)
# well away from the sensor-noise floor where the log blows up. 0.9 is a plain "mostly a
# straight line" threshold chosen by this project, not a published constant.
$Script:HeatMachineDefaultMinimumPoints = 18
$Script:HeatMachineDefaultMinimumExcessC = 2.0
$Script:HeatMachineDefaultMinimumRSquared = 0.9

# Two-sigma coverage factor (about 95 percent for a normal error); stated, not hidden.
$Script:HeatMachineCoverageFactor = 2.0

function Format-HeatMachineNumber {
    <#
    What it does:
      Formats a double with a fixed number of decimals in the invariant culture.
    Inputs:
      Value [double]    - the number.
      Decimals [int]    - digits after the point (0 to 9).
    Outputs:
      [string] such as '7.50'.
    Why:
      Interpolating a double into text can pick up the machine's culture; this never does.
    #>
    param(
        [Parameter(Mandatory = $true)][double]$Value,
        [Parameter(Mandatory = $true)][int]$Decimals
    )
    return $Value.ToString(('F' + $Decimals.ToString($Script:HeatMachineCulture)), $Script:HeatMachineCulture)
}

function Get-HeatMachineMedian {
    <#
    What it does:
      Median of a list of numbers (mean of the two middle values when the count is even).
    Inputs:
      Values [double[]] - at least one number.
    Outputs:
      [double], or $null when the list is empty.
    Why:
      The median is not pulled by one odd window the way a mean is.
    #>
    param([double[]]$Values)
    $valueList = @($Values)
    if ($valueList.Count -eq 0) { return $null }
    $sortedValues = @($valueList | Sort-Object)
    $middleIndex = [int][Math]::Floor($sortedValues.Count / 2)
    if (($sortedValues.Count % 2) -eq 1) {
        return [double]$sortedValues[$middleIndex]
    }
    return ([double]$sortedValues[$middleIndex - 1] + [double]$sortedValues[$middleIndex]) / 2.0
}

function Format-HeatMachineTau {
    <#
    What it does:
      Writes a tau with its bound as '<tau> +- <bound> h', showing as many decimals as the bound
      supports (bound to two significant digits), or '--' when either is unknown.
    Inputs:
      TauHours [double or null] - tau in hours.
      BoundHours [double or null] - 2-sigma bound in hours.
    Outputs:
      [string].
    Why:
      Displayed precision must equal measured precision: a bound of 0.4 h must not print tau as
      7.512345 h.
    #>
    param($TauHours, $BoundHours)
    if (($null -eq $TauHours) -or ($null -eq $BoundHours)) { return '--' }
    $bound = [double]$BoundHours
    if (($bound -lt 0.0) -or [double]::IsNaN($bound) -or [double]::IsInfinity($bound)) { return '--' }
    # Two significant digits of the bound: decimals = 1 - floor(log10(bound)), clamped to 0..6.
    # A bound of exactly 0 (a perfect line) shows the 6-decimal cap rather than a guessed precision.
    $decimals = 6
    if ($bound -gt 0.0) { $decimals = [int](1 - [Math]::Floor([Math]::Log10($bound))) }
    if ($decimals -lt 0) { $decimals = 0 }
    if ($decimals -gt 6) { $decimals = 6 }
    return ((Format-HeatMachineNumber -Value ([double]$TauHours) -Decimals $decimals) + ' ' +
        $Script:HeatMachinePlusMinus + ' ' + (Format-HeatMachineNumber -Value $bound -Decimals $decimals) + ' h')
}

function Get-HeatMachineBoundDecimals {
    <#
    What it does:
      Decimals needed to show a temperature bound with one significant digit (0.1 -> 1,
      0.05 -> 2, 0.3 -> 1), clamped to 1..3; a bound of 0 gets 3.
    Inputs:
      BoundC [double] - the bound in C.
    Outputs:
      [int].
    Why:
      A rejection reason that compares a drop with its bound must print both at a precision
      where the comparison is visible: '0.05 C' must not print as '0.1 C'.
    #>
    param([Parameter(Mandatory = $true)][double]$BoundC)
    $decimals = 3
    if ($BoundC -gt 0.0) { $decimals = [int](-[Math]::Floor([Math]::Log10($BoundC))) }
    if ($decimals -lt 1) { $decimals = 1 }
    if ($decimals -gt 3) { $decimals = 3 }
    return $decimals
}

function Find-HeatMachineCoolingWindows {
    <#
    What it does:
      Cuts a room series into candidate cooling windows (see the file header, step 1). Runs that
      meet every condition but are shorter than MinimumPoints are returned too, marked rejected
      with a reason, so the caller can say why a stretch was not used. Runs of one point are
      not reported. A full-length run is also marked rejected when the room's net drop (first
      minus last reading) is not larger than RepeatabilityC ('room fell 0.0 C, not more than its
      bound 0.1 C', or 'room rose ...' when it ended warmer).
    Inputs:
      Times [double[]]          - hours, strictly increasing within a window.
      RoomCelsius [double[]]    - room air in C.
      OutsideCelsius [double[]] - outside air in C; NaN where missing.
      RepeatabilityC [double]   - largest room rise between successive points still treated as
                                  "not heated" (the sensor's own repeatability, C).
      MinimumPoints [int]       - shortest accepted window (default 18).
      MinimumExcessC [double]   - smallest room-minus-outside excess allowed in a window (default 2).
      MaximumGapHours [double]  - largest time between successive points inside a window; default
                                  1.5 times the median spacing of the series.
    Outputs:
      A list of ordered hashtables: start_index, end_index (inclusive, zero-based), n_points,
      reason_if_rejected ($null when the run is a usable candidate).
      Emits the windows one by one; always collect with @( ... ) so zero or one window is still an array.
    Why:
      Newton's law only describes a room that is losing heat on its own. A rise larger than the
      sensor's repeatability is the one thing the tool can see that breaks that assumption; it
      ends the window without saying why the room warmed. Not rising is not enough, though: a
      room held flat while outside warms gives a falling excess and a clean-looking tau that
      describes the outside air, not the room. So the room itself must fall by more than its
      own repeatability before a window is used. How far the outside air moved is not checked
      here: the fit itself uses room minus outside.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$Times,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$RoomCelsius,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$OutsideCelsius,
        [Parameter(Mandatory = $true)][double]$RepeatabilityC,
        [int]$MinimumPoints = $Script:HeatMachineDefaultMinimumPoints,
        [double]$MinimumExcessC = $Script:HeatMachineDefaultMinimumExcessC,
        [double]$MaximumGapHours = [double]::NaN
    )
    $timeList = @($Times)
    $roomList = @($RoomCelsius)
    $outsideList = @($OutsideCelsius)
    $pointCount = $timeList.Count
    if (($roomList.Count -ne $pointCount) -or ($outsideList.Count -ne $pointCount)) {
        throw 'Times, RoomCelsius and OutsideCelsius must have the same length'
    }
    if ($RepeatabilityC -lt 0.0) { throw 'RepeatabilityC must not be negative' }

    $windowList = New-Object System.Collections.Generic.List[object]
    if ($pointCount -lt 2) {
        return $windowList.ToArray()
        return
    }

    # Gap limit: a hole in the data longer than 1.5 median spacings ends a window, because a
    # straight-line fit across missing hours would be drawing on readings that do not exist.
    $gapLimitHours = $MaximumGapHours
    if ([double]::IsNaN($gapLimitHours)) {
        $spacingList = New-Object System.Collections.Generic.List[double]
        for ($index = 1; $index -lt $pointCount; $index++) {
            $spacing = $timeList[$index] - $timeList[$index - 1]
            if ($spacing -gt 0.0) { $spacingList.Add($spacing) }
        }
        $medianSpacing = Get-HeatMachineMedian -Values $spacingList.ToArray()
        if ($null -eq $medianSpacing) {
            return $windowList.ToArray()
            return
        }
        $gapLimitHours = 1.5 * $medianSpacing
    }

    # A point is usable when room and outside are real numbers and the excess is above the floor.
    $usable = New-Object 'bool[]' $pointCount
    for ($index = 0; $index -lt $pointCount; $index++) {
        $roomValue = $roomList[$index]
        $outsideValue = $outsideList[$index]
        $bothKnown = (-not [double]::IsNaN($roomValue)) -and (-not [double]::IsNaN($outsideValue)) -and
            (-not [double]::IsInfinity($roomValue)) -and (-not [double]::IsInfinity($outsideValue))
        $usable[$index] = $bothKnown -and (($roomValue - $outsideValue) -ge $MinimumExcessC) -and (($roomValue - $outsideValue) -gt 0.0)
    }

    # Decimals for room drops in rejection reasons: the precision of the bound itself.
    $deltaDecimals = Get-HeatMachineBoundDecimals -BoundC $RepeatabilityC

    $runStart = -1
    $runEnd = -1
    # Close the run that ends at $runEnd (inclusive) and record it.
    $closeRun = {
        param($startIndex, $endIndex)
        $runLength = $endIndex - $startIndex + 1
        if ($runLength -ge $MinimumPoints) {
            # Net room drop over the run.
            $roomDrop = $roomList[$startIndex] - $roomList[$endIndex]
            $boundText = (Format-HeatMachineNumber -Value $RepeatabilityC -Decimals $deltaDecimals) + ' C'
            $runReason = $null
            if ($roomDrop -le $RepeatabilityC) {
                # Print the size and the direction separately so a tiny negative never shows '-0.0'.
                $runReason = 'room fell ' + (Format-HeatMachineNumber -Value ([Math]::Abs($roomDrop)) -Decimals $deltaDecimals) +
                    ' C, not more than its bound ' + $boundText
                if ($roomDrop -lt 0.0) {
                    $runReason = 'room rose ' + (Format-HeatMachineNumber -Value ([Math]::Abs($roomDrop)) -Decimals $deltaDecimals) +
                        ' C, it must fall more than its bound ' + $boundText
                }
            }
            $windowList.Add([ordered]@{
                start_index = $startIndex; end_index = $endIndex; n_points = $runLength
                reason_if_rejected = $runReason })
        } elseif ($runLength -ge 2) {
            $reasonText = 'run of ' + $runLength.ToString($Script:HeatMachineCulture) + ' points is shorter than ' +
                $MinimumPoints.ToString($Script:HeatMachineCulture) + ' points'
            $windowList.Add([ordered]@{
                start_index = $startIndex; end_index = $endIndex; n_points = $runLength
                reason_if_rejected = $reasonText })
        }
    }

    for ($index = 0; $index -lt $pointCount; $index++) {
        if (-not $usable[$index]) {
            if ($runStart -ge 0) { & $closeRun $runStart $runEnd; $runStart = -1 }
            continue
        }
        if ($runStart -lt 0) {
            $runStart = $index
            $runEnd = $index
            continue
        }
        $stepHours = $timeList[$index] - $timeList[$index - 1]
        $riseCelsius = $roomList[$index] - $roomList[$index - 1]
        $continuesRun = ($stepHours -gt 0.0) -and ($stepHours -le $gapLimitHours) -and ($riseCelsius -le $RepeatabilityC)
        if ($continuesRun) {
            $runEnd = $index
        } else {
            & $closeRun $runStart $runEnd
            $runStart = $index
            $runEnd = $index
        }
    }
    if ($runStart -ge 0) { & $closeRun $runStart $runEnd }

    return $windowList.ToArray()
}

function Measure-HeatMachineCoolingFit {
    <#
    What it does:
      Fits ln(excess) = a - t / tau by ordinary least squares and returns tau with its 2-sigma
      statistical bound, R^2 and the point count.
    Inputs:
      Times [double[]]  - hours (any origin; shifted internally to the first point).
      Excess [double[]] - room minus outside in C, every value above zero.
    Outputs:
      Ordered hashtable: valid [bool], reason [string or $null], n, slope [1/h], slope_se [1/h],
      intercept [ln C], r_squared, tau_h, tau_bound_h. Fields that cannot be computed are $null and
      reason says why. When the slope is zero or positive the fit is returned (slope, r_squared)
      but tau_h and tau_bound_h are $null, with the reason.
    Formulas (textbook simple linear regression; see research/newton-cooling.md):
      Sxx = sum (x - xbar)^2,  Sxy = sum (x - xbar)(y - ybar),  Syy = sum (y - ybar)^2
      slope = Sxy / Sxx
      SSres = Syy - slope * Sxy                (residual sum of squares)
      residual variance s^2 = SSres / (n - 2)  (two fitted parameters)
      slope standard error = sqrt(s^2 / Sxx)
      R^2 = 1 - SSres / Syy
      tau = -1 / slope,   d tau = tau^2 * d slope  (first-order error propagation)
      tau_bound = 2 * tau^2 * slope_se         (2-sigma, about 95 percent, of the fit only)
    Why:
      The bound covers scatter of the points about the straight line and nothing else: not sensor
      bias, not drift in outside air, not whether Newton's law fits the room.
    #>
    param(
        [Parameter(Mandatory = $true)][double[]]$Times,
        [Parameter(Mandatory = $true)][double[]]$Excess
    )
    $result = [ordered]@{
        valid = $false; reason = $null; n = 0; slope = $null; slope_se = $null; intercept = $null
        r_squared = $null; tau_h = $null; tau_bound_h = $null
    }
    $timeList = @($Times)
    $excessList = @($Excess)
    $pointCount = $timeList.Count
    $result.n = $pointCount
    if ($excessList.Count -ne $pointCount) {
        $result.reason = 'times and excess differ in length'
        return $result
    }
    # Two parameters are fitted, so n - 2 degrees of freedom must be at least 1.
    if ($pointCount -lt 3) {
        $result.reason = 'fewer than 3 points, no fit'
        return $result
    }
    for ($index = 0; $index -lt $pointCount; $index++) {
        $excessValue = $excessList[$index]
        if ([double]::IsNaN($excessValue) -or [double]::IsInfinity($excessValue) -or ($excessValue -le 0.0)) {
            $result.reason = 'excess is not above zero at every point, ln is undefined'
            return $result
        }
        if ([double]::IsNaN($timeList[$index]) -or [double]::IsInfinity($timeList[$index])) {
            $result.reason = 'a time is not a number'
            return $result
        }
    }

    # Centre time on its first point and use means for the sums: avoids losing digits when
    # hours-since-epoch values are large.
    $firstTime = $timeList[0]
    $sumTime = 0.0
    $sumLogExcess = 0.0
    for ($index = 0; $index -lt $pointCount; $index++) {
        $sumTime += ($timeList[$index] - $firstTime)
        $sumLogExcess += [Math]::Log($excessList[$index])
    }
    $meanTime = $sumTime / $pointCount
    $meanLogExcess = $sumLogExcess / $pointCount
    $sumXX = 0.0
    $sumXY = 0.0
    $sumYY = 0.0
    for ($index = 0; $index -lt $pointCount; $index++) {
        $timeDeviation = ($timeList[$index] - $firstTime) - $meanTime
        $logDeviation = [Math]::Log($excessList[$index]) - $meanLogExcess
        $sumXX += $timeDeviation * $timeDeviation
        $sumXY += $timeDeviation * $logDeviation
        $sumYY += $logDeviation * $logDeviation
    }
    if ($sumXX -le 0.0) {
        $result.reason = 'all times are equal, no slope'
        return $result
    }
    $slope = $sumXY / $sumXX
    $residualSumSquares = $sumYY - ($slope * $sumXY)
    # Rounding can leave a tiny negative residual sum for an exact line; it is zero in truth.
    if ($residualSumSquares -lt 0.0) { $residualSumSquares = 0.0 }
    $residualVariance = $residualSumSquares / ($pointCount - 2)
    $slopeStandardError = [Math]::Sqrt($residualVariance / $sumXX)
    $rSquared = $null
    if ($sumYY -gt 0.0) {
        $rSquared = 1.0 - ($residualSumSquares / $sumYY)
    }

    $result.slope = $slope
    $result.slope_se = $slopeStandardError
    # Intercept at the window's first time (t = 0 there), in ln(C).
    $result.intercept = $meanLogExcess - ($slope * $meanTime)
    $result.r_squared = $rSquared
    if ($slope -ge 0.0) {
        $result.reason = 'slope is not negative, the excess did not fall'
        return $result
    }
    $tauHours = -1.0 / $slope
    $result.tau_h = $tauHours
    $result.tau_bound_h = $Script:HeatMachineCoverageFactor * $tauHours * $tauHours * $slopeStandardError
    $result.valid = $true
    return $result
}

function Build-HeatMachineRoomSummary {
    <#
    What it does:
      For one room: finds the cooling windows, fits each, rejects the poor ones with a reason,
      and combines the accepted ones into a median tau with the min..max spread.
    Inputs:
      Room [string]             - the room's name ('kitchen').
      Times [double[]]          - hours, increasing.
      RoomCelsius [double[]]    - room air in C.
      OutsideCelsius [double[]] - outside air in C; NaN where missing.
      RepeatabilityC [double]   - the room sensor's repeatability bound in C.
      TimeLabels [string[]]     - optional text for each point (e.g. recorded local time), used
                                  for window start/end text; otherwise 't=<hours> h'.
      MinimumPoints, MinimumExcessC, MinimumRSquared, MaximumGapHours - options (see header).
    Outputs:
      Ordered hashtable: room, label ('C'), inputs (what it was computed from), windows (each:
      start_index, end_index, start_text, end_text, n_points, accepted, reason_if_rejected, fit
      fields tau_h / tau_bound_h / r_squared / slope / slope_se), accepted_count, rejected_count,
      tau_median_h, tau_min_h, tau_max_h (all $null when nothing was accepted), tau_text,
      spread_text, combination (how windows were combined), bound_meaning, reason (why tau is
      unknown, or $null).
    Why:
      A room with one clean 3-hour cooling run still gets a tau, with its own bound; a room with
      none gets '--' and the reasons, never a default.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$Times,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$RoomCelsius,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][double[]]$OutsideCelsius,
        [Parameter(Mandatory = $true)][double]$RepeatabilityC,
        [string[]]$TimeLabels = $null,
        [int]$MinimumPoints = $Script:HeatMachineDefaultMinimumPoints,
        [double]$MinimumExcessC = $Script:HeatMachineDefaultMinimumExcessC,
        [double]$MinimumRSquared = $Script:HeatMachineDefaultMinimumRSquared,
        [double]$MaximumGapHours = [double]::NaN
    )
    $timeList = @($Times)
    $roomList = @($RoomCelsius)
    $outsideList = @($OutsideCelsius)
    $labelList = $null
    if ($null -ne $TimeLabels) { $labelList = @($TimeLabels) }

    $summary = [ordered]@{
        room = $Room
        label = 'C'
        inputs = @(
            ($Room + ' air readings (' + $roomList.Count.ToString($Script:HeatMachineCulture) + ' points)'),
            'outside air readings at the same instants',
            ('room repeatability ' + (Format-HeatMachineNumber -Value $RepeatabilityC -Decimals 3) + ' C'))
        windows = @()
        accepted_count = 0
        rejected_count = 0
        tau_median_h = $null
        tau_min_h = $null
        tau_max_h = $null
        tau_text = '--'
        spread_text = '--'
        combination = 'median tau of the accepted windows; spread is the min..max of their taus'
        bound_meaning = 'each window bound is 2 standard errors of its fit (2-sigma, fit scatter only); the spread is the range between windows, not a bound'
        reason = $null
    }

    if (($roomList.Count -ne $timeList.Count) -or ($outsideList.Count -ne $timeList.Count)) {
        $summary.reason = 'times, room and outside series differ in length'
        return $summary
    }
    if (($null -ne $labelList) -and ($labelList.Count -ne $timeList.Count)) {
        $summary.reason = 'time labels and times differ in length'
        return $summary
    }
    $outsideKnownCount = 0
    foreach ($outsideValue in $outsideList) {
        if (-not ([double]::IsNaN($outsideValue) -or [double]::IsInfinity($outsideValue))) { $outsideKnownCount++ }
    }
    if ($outsideKnownCount -eq 0) {
        $summary.reason = 'no outside data, excess cannot be computed'
        return $summary
    }

    $candidateWindows = @(Find-HeatMachineCoolingWindows -Times $timeList -RoomCelsius $roomList `
        -OutsideCelsius $outsideList -RepeatabilityC $RepeatabilityC -MinimumPoints $MinimumPoints `
        -MinimumExcessC $MinimumExcessC -MaximumGapHours $MaximumGapHours)

    $windowResults = New-Object System.Collections.Generic.List[object]
    $acceptedTaus = New-Object System.Collections.Generic.List[double]
    foreach ($candidate in $candidateWindows) {
        $startIndex = [int]$candidate.start_index
        $endIndex = [int]$candidate.end_index
        if ($null -ne $labelList) {
            $startText = $labelList[$startIndex]
            $endText = $labelList[$endIndex]
        } else {
            $startText = 't=' + (Format-HeatMachineNumber -Value $timeList[$startIndex] -Decimals 2) + ' h'
            $endText = 't=' + (Format-HeatMachineNumber -Value $timeList[$endIndex] -Decimals 2) + ' h'
        }
        $windowRecord = [ordered]@{
            start_index = $startIndex; end_index = $endIndex; start_text = $startText; end_text = $endText
            n_points = [int]$candidate.n_points; accepted = $false; reason_if_rejected = $candidate.reason_if_rejected
            tau_h = $null; tau_bound_h = $null; r_squared = $null; slope = $null; slope_se = $null
        }
        if ($null -eq $candidate.reason_if_rejected) {
            $windowTimes = New-Object System.Collections.Generic.List[double]
            $windowExcess = New-Object System.Collections.Generic.List[double]
            for ($index = $startIndex; $index -le $endIndex; $index++) {
                $windowTimes.Add($timeList[$index])
                $windowExcess.Add($roomList[$index] - $outsideList[$index])
            }
            $fit = Measure-HeatMachineCoolingFit -Times $windowTimes.ToArray() -Excess $windowExcess.ToArray()
            $windowRecord.r_squared = $fit.r_squared
            $windowRecord.slope = $fit.slope
            $windowRecord.slope_se = $fit.slope_se
            if (-not $fit.valid) {
                $windowRecord.reason_if_rejected = $fit.reason
            } elseif ($null -eq $fit.r_squared) {
                $windowRecord.reason_if_rejected = 'excess did not vary, R^2 undefined'
            } elseif ($fit.r_squared -lt $MinimumRSquared) {
                $windowRecord.reason_if_rejected = 'R^2 ' + (Format-HeatMachineNumber -Value $fit.r_squared -Decimals 3) +
                    ' is below ' + (Format-HeatMachineNumber -Value $MinimumRSquared -Decimals 3)
            } else {
                $windowRecord.accepted = $true
                $windowRecord.tau_h = $fit.tau_h
                $windowRecord.tau_bound_h = $fit.tau_bound_h
                $acceptedTaus.Add([double]$fit.tau_h)
            }
        }
        $windowResults.Add($windowRecord)
    }
    $summary.windows = $windowResults.ToArray()
    $summary.accepted_count = $acceptedTaus.Count
    $summary.rejected_count = $windowResults.Count - $acceptedTaus.Count

    if ($acceptedTaus.Count -eq 0) {
        if ($windowResults.Count -eq 0) {
            $summary.reason = 'no cooling window: no run of ' + $MinimumPoints.ToString($Script:HeatMachineCulture) +
                ' points with no room rise above its bound, outside data, and excess of at least ' +
                (Format-HeatMachineNumber -Value $MinimumExcessC -Decimals 1) + ' C'
        } else {
            $reasonParts = New-Object System.Collections.Generic.List[string]
            foreach ($windowRecord in $windowResults) { $reasonParts.Add([string]$windowRecord.reason_if_rejected) }
            $summary.reason = 'no cooling window accepted: ' + (($reasonParts.ToArray() | Select-Object -Unique) -join '; ')
        }
        return $summary
    }

    $tauArray = $acceptedTaus.ToArray()
    $summary.tau_median_h = Get-HeatMachineMedian -Values $tauArray
    $summary.tau_min_h = ($tauArray | Measure-Object -Minimum).Minimum
    $summary.tau_max_h = ($tauArray | Measure-Object -Maximum).Maximum
    # One accepted window: show its own 2-sigma fit bound. Several: show the median and the range.
    if ($acceptedTaus.Count -eq 1) {
        $onlyWindow = $windowResults | Where-Object { $_.accepted } | Select-Object -First 1
        $summary.tau_text = Format-HeatMachineTau -TauHours $onlyWindow.tau_h -BoundHours $onlyWindow.tau_bound_h
        $summary.spread_text = 'one window'
    } else {
        # Windows disagree by far more than 0.1 h, so the median is shown in whole hours; the
        # spread text keeps one decimal so its two ends stay readable.
        $summary.tau_text = (Format-HeatMachineNumber -Value $summary.tau_median_h -Decimals 0) + ' h (median of ' +
            $acceptedTaus.Count.ToString($Script:HeatMachineCulture) + ' windows)'
        $summary.spread_text = (Format-HeatMachineNumber -Value $summary.tau_min_h -Decimals 1) + ' .. ' +
            (Format-HeatMachineNumber -Value $summary.tau_max_h -Decimals 1) + ' h'
    }
    return $summary
}

function Build-HeatMachineRanking {
    <#
    What it does:
      Orders rooms by median tau, shortest first (shortest tau = the room's temperature falls
      toward outside fastest = most leaky).
    Inputs:
      Summaries [object[]] - results of Build-HeatMachineRoomSummary.
    Outputs:
      A list of ordered hashtables: rank (1-based position, or $null), rank_text ('1', '--'),
      room, tau_median_h, tau_min_h, tau_max_h, reason ($null when ranked). Rooms with a tau come
      first in ascending median order. Each such room has a spread: tau_min_h..tau_max_h when
      several windows were accepted, or tau +- its 2-sigma bound when one was (read from the
      summary's accepted window; min..max when that is not available). A room whose spread
      overlaps (ends included, within 1e-9 h) the spread of ANY other ranked-candidate room, not
      only its neighbours in order, gets rank $null, rank_text '--' and the reason
      'spread overlaps <room>, order not known', naming the overlapping room nearest in order.
      A room that overlaps nobody keeps its position as its rank number. Rooms with no accepted
      window come last in input order with the summary's reason. Emits records one by one;
      always collect with @( ... ).
    Why:
      A ranking that invents an order between rooms whose windows disagree more than their
      medians differ, or gives a number to a room that never cooled, would be a made-up reading.
      Checking every room, not only neighbours, catches a wide spread that reaches past the
      next room in order.
    #>
    param([Parameter(Mandatory = $true)][object[]]$Summaries)
    $withTau = New-Object System.Collections.Generic.List[object]
    $withoutTau = New-Object System.Collections.Generic.List[object]
    foreach ($summary in @($Summaries)) {
        if ($null -ne $summary.tau_median_h) { $withTau.Add($summary) } else { $withoutTau.Add($summary) }
    }
    $sortedWithTau = @($withTau.ToArray() | Sort-Object -Property { [double]$_.tau_median_h })
    $tieTolerance = 1e-9
    $roomCount = $sortedWithTau.Count

    # Each room's spread, low and high, in the sorted order.
    $spreadLow = New-Object 'double[]' $roomCount
    $spreadHigh = New-Object 'double[]' $roomCount
    for ($position = 0; $position -lt $roomCount; $position++) {
        $current = $sortedWithTau[$position]
        $lowValue = [double]$current.tau_min_h
        $highValue = [double]$current.tau_max_h
        if ([int]$current.accepted_count -eq 1) {
            $onlyWindow = @(@($current.windows) | Where-Object { ($null -ne $_) -and $_.accepted }) | Select-Object -First 1
            if (($null -ne $onlyWindow) -and ($null -ne $onlyWindow.tau_h) -and ($null -ne $onlyWindow.tau_bound_h)) {
                $lowValue = [double]$onlyWindow.tau_h - [double]$onlyWindow.tau_bound_h
                $highValue = [double]$onlyWindow.tau_h + [double]$onlyWindow.tau_bound_h
            }
        }
        $spreadLow[$position] = $lowValue
        $spreadHigh[$position] = $highValue
    }

    $rankingList = New-Object System.Collections.Generic.List[object]
    for ($position = 0; $position -lt $roomCount; $position++) {
        $current = $sortedWithTau[$position]
        # The overlapping room nearest in order: look at distance 1, then 2, and so on.
        $tiedRoom = $null
        for ($distance = 1; ($distance -lt $roomCount) -and ($null -eq $tiedRoom); $distance++) {
            foreach ($other in @(($position - $distance), ($position + $distance))) {
                if (($other -lt 0) -or ($other -ge $roomCount)) { continue }
                $overlaps = ($spreadLow[$position] -le ($spreadHigh[$other] + $tieTolerance)) -and
                    ($spreadLow[$other] -le ($spreadHigh[$position] + $tieTolerance))
                if ($overlaps) {
                    $tiedRoom = $sortedWithTau[$other].room
                    break
                }
            }
        }
        $rankNumber = $position + 1
        $rankingRecord = [ordered]@{
            rank = $rankNumber; rank_text = $rankNumber.ToString($Script:HeatMachineCulture); room = $current.room
            tau_median_h = $current.tau_median_h; tau_min_h = $current.tau_min_h; tau_max_h = $current.tau_max_h
            reason = $null
        }
        if ($null -ne $tiedRoom) {
            $rankingRecord.rank = $null
            $rankingRecord.rank_text = '--'
            $rankingRecord.reason = 'spread overlaps ' + $tiedRoom + ', order not known'
        }
        $rankingList.Add($rankingRecord)
    }
    foreach ($summary in $withoutTau) {
        $reasonText = $summary.reason
        if ([string]::IsNullOrEmpty($reasonText)) { $reasonText = 'no accepted cooling window' }
        $rankingList.Add([ordered]@{
            rank = $null; rank_text = '--'; room = $summary.room
            tau_median_h = $null; tau_min_h = $null; tau_max_h = $null; reason = $reasonText })
    }
    return $rankingList.ToArray()
}
