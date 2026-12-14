<#
Script: 02-since-breakfast/SideBySide.ps1
What it does:
  Turns a device into a room thermometer by measuring it, never by trusting it. A device (a spare
  laptop's sensor, a phone, a cheap probe) sits next to a reference sensor whose bound is stated
  by its maker (for example the SHT45, +- 0.3 C) for a run of hours. Each device reading is
  paired with the nearest reference reading within 5 minutes. From the pairs:
    offset_c  = median of (device - reference)            the device's own fixed error
    bound_c   = max |device - offset - reference| + reference bound
  So after subtracting its offset, the device was never further from the truth than bound_c
  during the run (worst case, no statistical assumption), and the device's readings can then be
  shown with that bound, label C, inputs listed. Outside the run's temperature span the bound is
  not claimed: readings there print '--' with the reason.
Inputs:
  Device and reference readings (New-HouseReading shape, with observed_utc), the reference bound.
Outputs:
  Ordered hashtable {pairs, offset_c, bound_c, span_low_c, span_high_c, reason, label, inputs}.
Units:
  Degrees Celsius; minutes for the pairing window.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

# Pairs closer than 5 minutes: room air changes little in 5 minutes, and both sensors are read at
# least every 10 minutes by the service, so most readings find a partner.
$Script:SideBySidePairMinutes = 5
# At least 36 pairs (6 hours at 10 minutes) and a 1 C span before a bound is claimed: fewer pairs
# say little about the worst case, and a run at one temperature says nothing about any other.
$Script:SideBySideMinimumPairs = 36
$Script:SideBySideMinimumSpanC = 1.0

function ConvertTo-SideBySideSeries {
    <#
    What it does:
      Readings with a value and an observed_utc, as {utc, celsius} sorted by time.
    Inputs:
      Readings [object[]].
    Outputs:
      [object[]]
    #>
    param([AllowEmptyCollection()][object[]]$Readings = @())
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    $pointList = New-Object System.Collections.Generic.List[object]
    foreach ($reading in $Readings) {
        if ($null -eq $reading.celsius -or [string]::IsNullOrWhiteSpace([string]$reading.observed_utc)) { continue }
        $utcValue = $reading.observed_utc
        if (-not ($utcValue -is [DateTime])) { $utcValue = [DateTime]::Parse([string]$utcValue, [System.Globalization.CultureInfo]::InvariantCulture, $styles) }
        $pointList.Add([ordered]@{ utc = $utcValue.ToUniversalTime(); celsius = [double]$reading.celsius })
    }
    return @($pointList.ToArray() | Sort-Object { $_.utc })
}

function Measure-SideBySide {
    <#
    What it does:
      The comparison (see the script header).
    Inputs:
      Device [object[]], Reference [object[]], ReferenceBoundC [double or $null], ReferenceName,
      DeviceName [string].
    Outputs:
      Ordered hashtable {pairs, offset_c, bound_c, span_low_c, span_high_c, reason, label, inputs}.
    #>
    param(
        [AllowEmptyCollection()][object[]]$Device = @(),
        [AllowEmptyCollection()][object[]]$Reference = @(),
        $ReferenceBoundC = $null,
        [string]$ReferenceName = 'reference',
        [string]$DeviceName = 'device'
    )
    $result = [ordered]@{ pairs = 0; offset_c = $null; bound_c = $null; span_low_c = $null; span_high_c = $null; reason = ''; label = 'C'; inputs = @() }
    $result.inputs = @(($DeviceName + ' readings'), ($ReferenceName + ' readings'), ('reference bound from its maker'), ('pairs within ' + $Script:SideBySidePairMinutes + ' min'))
    if ($null -eq $ReferenceBoundC) { $result.reason = 'the reference has no stated bound'; return $result }
    $devicePoints = @(ConvertTo-SideBySideSeries -Readings $Device)
    $referencePoints = @(ConvertTo-SideBySideSeries -Readings $Reference)
    $differenceList = New-Object System.Collections.Generic.List[double]
    $referenceList = New-Object System.Collections.Generic.List[double]
    $referenceIndex = 0
    foreach ($devicePoint in $devicePoints) {
        while ($referenceIndex + 1 -lt $referencePoints.Count -and [Math]::Abs(($referencePoints[$referenceIndex + 1].utc - $devicePoint.utc).TotalMinutes) -le [Math]::Abs(($referencePoints[$referenceIndex].utc - $devicePoint.utc).TotalMinutes)) { $referenceIndex++ }
        if ($referencePoints.Count -eq 0) { break }
        if ([Math]::Abs(($referencePoints[$referenceIndex].utc - $devicePoint.utc).TotalMinutes) -gt $Script:SideBySidePairMinutes) { continue }
        $differenceList.Add($devicePoint.celsius - $referencePoints[$referenceIndex].celsius)
        $referenceList.Add($referencePoints[$referenceIndex].celsius)
    }
    $result.pairs = $differenceList.Count
    if ($differenceList.Count -lt $Script:SideBySideMinimumPairs) {
        $result.reason = 'too few side-by-side pairs (' + $differenceList.Count + ' of ' + $Script:SideBySideMinimumPairs + ')'
        return $result
    }
    $spanLow = ($referenceList | Measure-Object -Minimum).Minimum
    $spanHigh = ($referenceList | Measure-Object -Maximum).Maximum
    $result.span_low_c = $spanLow
    $result.span_high_c = $spanHigh
    if (($spanHigh - $spanLow) -lt $Script:SideBySideMinimumSpanC) {
        $result.reason = 'the run covered less than ' + $Script:SideBySideMinimumSpanC + ' C, so it says nothing about other temperatures'
        return $result
    }
    $sortedDifferences = @($differenceList.ToArray() | Sort-Object)
    $middleIndex = [int][Math]::Floor($sortedDifferences.Count / 2)
    $offsetValue = $sortedDifferences[$middleIndex]
    if ($sortedDifferences.Count % 2 -eq 0) { $offsetValue = ($sortedDifferences[$middleIndex - 1] + $sortedDifferences[$middleIndex]) / 2.0 }
    $worstValue = 0.0
    foreach ($differenceValue in $differenceList) { $worstValue = [Math]::Max($worstValue, [Math]::Abs($differenceValue - $offsetValue)) }
    $result.offset_c = $offsetValue
    $result.bound_c = $worstValue + [double]$ReferenceBoundC
    return $result
}

function ConvertTo-SideBySideReading {
    <#
    What it does:
      Applies a side-by-side result to one device reading: subtracts the offset and gives the
      measured bound, label C. Outside the run's span, or without a result, the reading keeps its
      value but its bound is '--' with the reason.
    Inputs:
      Reading [hashtable], Comparison [hashtable] (Measure-SideBySide), Room [string] the room it
      now stands for.
    Outputs:
      A new reading (New-HouseReading shape).
    #>
    param([Parameter(Mandatory = $true)]$Reading, [Parameter(Mandatory = $true)]$Comparison, [string]$Room = '')
    $roomName = [string]$Reading.room
    if ($Room -ne '') { $roomName = $Room }
    if ($null -eq $Reading.celsius) { return $Reading }
    if ($null -eq $Comparison.bound_c) {
        return (New-HouseReading -Room $roomName -Sensor $Reading.sensor -Quantity ([string]$Reading.quantity) -Celsius $Reading.celsius -UncertaintyReason ('not compared yet: ' + $Comparison.reason) -StepC $Reading.step_c -Label 'M' -Source $Reading.source -Kind $Reading.kind -ObservedUtc $Reading.observed_utc)
    }
    $valueC = [double]$Reading.celsius - [double]$Comparison.offset_c
    if ($valueC -lt [double]$Comparison.span_low_c -or $valueC -gt [double]$Comparison.span_high_c) {
        return (New-HouseReading -Room $roomName -Sensor $Reading.sensor -Quantity 'air' -Celsius $valueC -UncertaintyReason 'outside the side-by-side span' -StepC $Reading.step_c -Label 'C' -Source $Reading.source -Kind $Reading.kind -ObservedUtc $Reading.observed_utc -Inputs @('device reading', 'side-by-side offset'))
    }
    return (New-HouseReading -Room $roomName -Sensor $Reading.sensor -Quantity 'air' -Celsius $valueC -UncertaintyC ([double]$Comparison.bound_c) -StepC $Reading.step_c -Label 'C' -Source $Reading.source -Kind $Reading.kind -ObservedUtc $Reading.observed_utc -Inputs @('device reading', 'side-by-side offset and bound'))
}
