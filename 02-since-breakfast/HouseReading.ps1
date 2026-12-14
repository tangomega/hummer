<#
Script: 02-since-breakfast/HouseReading.ps1
What it does:
  Defines the one reading shape every chapter 2 source returns, and the small helpers that
  check it, format it, and name its kind. Every source plugin, the ledger, the breakfast
  comparison, the screens, the prints and the text rules use this shape and nothing else.
Inputs:
  Plain values passed to New-HouseReading (room, sensor, quantity, celsius, bound, label,
  source, timestamps).
Outputs:
  Ordered hashtables with the fields listed in New-HouseReading, and display strings.
Units:
  Temperatures in degrees Celsius (C). Bounds in kelvin-sized degrees (a difference of 1 C is
  a difference of 1 K). Times as ISO-8601 text: UTC instants end in 'Z'; replay times are the
  recording's own local wall-clock text, which the source states without a time zone.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $houseReadingSharedDir = Join-Path (Join-Path $PSScriptRoot '..') 'shared'
    . (Join-Path $houseReadingSharedDir 'TangoShell.ps1')
}

# The closed list of what a reading may say it measures. A laptop chip is never room air.
$Script:HouseQuantities = @('air', 'outside air', 'chip', 'battery', 'board')

# The closed list of where a reading came from. Replay rows are never mixed with live rows.
$Script:HouseKinds = @('live', 'replay', 'fixture')

# Degree sign, drawn from its code point so the source stays ASCII.
$Script:HouseDegreeSign = [string][char]0x00B0
$Script:HousePlusMinus = [string][char]0x00B1

function New-HouseReading {
    <#
    What it does:
      Builds one house reading and refuses shapes that would mislead: a computed reading with no
      inputs, a missing value with no reason, an unknown quantity or kind, a bound that is not a
      positive number.
    Inputs:
      Room [string]      - where the sensor is ('kitchen', 'outside', 'laptop', ...).
      Sensor [string]    - which sensor ('T1', '\_tz.tzs0', 'nws:KMCI', ...).
      Quantity [string]  - what it measures: one of $Script:HouseQuantities.
      Celsius [double or null] - the value as measured or as stated by the source.
      UncertaintyC [double or null] - the absolute bound in C, only when a source or datasheet
                         states it, or a comparison measured it; otherwise $null.
      UncertaintyReason [string] - why the bound is unknown (required when UncertaintyC is $null
                         and Celsius is not $null).
      Reason [string]    - why Celsius is unknown (required when Celsius is $null).
      Label [string]     - 'M' measured here, 'C' computed here (Inputs required), 'S' stated by
                         someone else (Source names them).
      Source [string]    - exact provenance text.
      Kind [string]      - 'live', 'replay' or 'fixture'.
      ObservedUtc [DateTime or null] - the instant this machine took or received the reading (live).
      RecordedLocal [string] - replay only: the recording's own 'yyyy-MM-dd HH:mm:ss' text.
      StepC [double or null] - the smallest change the sensor can report (whole-kelvin sources: 1).
      Inputs [string[]]  - for 'C' readings, the readings it was computed from.
      Note [string]      - optional short note shown after the value.
    Outputs:
      Ordered hashtable {room, sensor, quantity, celsius, uncertainty_c, uncertainty_reason,
      reason, step_c, label, source, inputs, kind, observed_utc, recorded_local, note}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Room,
        [Parameter(Mandatory = $true)][string]$Sensor,
        [Parameter(Mandatory = $true)][string]$Quantity,
        $Celsius = $null,
        $UncertaintyC = $null,
        [string]$UncertaintyReason = '',
        [string]$Reason = '',
        [Parameter(Mandatory = $true)][ValidateSet('M', 'C', 'S')][string]$Label,
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Kind,
        $ObservedUtc = $null,
        [string]$RecordedLocal = '',
        $StepC = $null,
        [string[]]$Inputs = @(),
        [string]$Note = ''
    )

    if ($Script:HouseQuantities -notcontains $Quantity) {
        throw "reading '$Room/$Sensor' has unknown quantity '$Quantity'"
    }
    if ($Script:HouseKinds -notcontains $Kind) {
        throw "reading '$Room/$Sensor' has unknown kind '$Kind'"
    }
    if ($Label -eq 'C' -and ($null -eq $Inputs -or $Inputs.Count -eq 0)) {
        throw "computed reading '$Room/$Sensor' requires inputs"
    }
    if ($null -eq $Celsius -and [string]::IsNullOrWhiteSpace($Reason)) {
        throw "unknown reading '$Room/$Sensor' requires a reason"
    }
    if ($null -ne $Celsius -and $null -eq $UncertaintyC -and [string]::IsNullOrWhiteSpace($UncertaintyReason)) {
        throw "reading '$Room/$Sensor' has no bound and no reason for it"
    }
    if ($null -ne $UncertaintyC) {
        $boundValue = [double]$UncertaintyC
        if ($boundValue -le 0.0 -or [double]::IsNaN($boundValue) -or [double]::IsInfinity($boundValue)) {
            throw "reading '$Room/$Sensor' bound must be a positive number"
        }
    }
    if ($Kind -eq 'replay' -and [string]::IsNullOrWhiteSpace($RecordedLocal)) {
        throw "replay reading '$Room/$Sensor' requires its recorded local time"
    }

    $observedText = $null
    if ($null -ne $ObservedUtc) {
        $observedText = ([DateTime]$ObservedUtc).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
    }

    $celsiusValue = $null
    if ($null -ne $Celsius) { $celsiusValue = [double]$Celsius }
    $boundOut = $null
    if ($null -ne $UncertaintyC) { $boundOut = [double]$UncertaintyC }
    $stepOut = $null
    if ($null -ne $StepC) { $stepOut = [double]$StepC }

    return [ordered]@{
        room               = $Room
        sensor             = $Sensor
        quantity           = $Quantity
        celsius            = $celsiusValue
        uncertainty_c      = $boundOut
        uncertainty_reason = $UncertaintyReason
        reason             = $Reason
        step_c             = $stepOut
        label              = $Label
        source             = $Source
        inputs             = @($Inputs)
        kind               = $Kind
        observed_utc       = $observedText
        recorded_local     = $RecordedLocal
        note               = $Note
    }
}

function Format-HouseCelsiusText {
    <#
    What it does:
      Formats a temperature with its bound so the digits never exceed the bound. A value with no
      bound prints '--' with the reason, because a decimal with no bound would be an invented digit.
      A whole-unit sensor (StepC of 1) with no bound still prints its whole number, since a whole
      number invents no decimals; it then says the bound is unknown.
    Inputs:
      Celsius [double or null], UncertaintyC [double or null], StepC [double or null],
      Reason [string] (why the bound or value is unknown).
    Outputs:
      [string] such as '19.6 C +- 0.2' (with the real degree and plus-minus glyphs) or
      '-- (accuracy not stated by source)'.
    #>
    param(
        $Celsius,
        $UncertaintyC = $null,
        $StepC = $null,
        [string]$Reason = 'no bound'
    )
    $degreeUnit = $Script:HouseDegreeSign + 'C'
    if ($null -eq $Celsius) { return "-- ($Reason)" }
    if ($null -ne $UncertaintyC) {
        $valueText = Format-TangoPrecisionValue -Value ([double]$Celsius) -Uncertainty ([double]$UncertaintyC)
        $boundText = Format-TangoPrecisionValue -Value ([double]$UncertaintyC) -Uncertainty ([double]$UncertaintyC)
        return "$valueText $degreeUnit $($Script:HousePlusMinus) $boundText"
    }
    if ($null -ne $StepC -and [double]$StepC -ge 1.0) {
        # Whole-unit sources: round to the whole unit the sensor reports; no decimals are invented.
        $wholeText = ([Math]::Round([double]$Celsius, 0, [System.MidpointRounding]::AwayFromZero)).ToString('0', [System.Globalization.CultureInfo]::InvariantCulture)
        return "$wholeText $degreeUnit $($Script:HousePlusMinus) -- ($Reason)"
    }
    return "-- ($Reason)"
}

function Get-HouseReadingTimeText {
    <#
    What it does:
      Returns the time a reading belongs to, as text: the recorded local time for replay rows
      (marked as recorded time), or the UTC instant for live rows.
    Inputs:
      Reading [hashtable] - a New-HouseReading result.
    Outputs:
      [string]
    #>
    param([Parameter(Mandatory = $true)]$Reading)
    if ($Reading.kind -eq 'replay') { return ([string]$Reading.recorded_local + ' recorded') }
    if ($null -ne $Reading.observed_utc) { return [string]$Reading.observed_utc }
    return '-- (no time)'
}
