<#
Script: 02-since-breakfast/sources/WindowsThermalZoneSource.ps1
What it does:
  Source plugin 'WindowsThermalZone' for chapter 2. Reads the Windows performance counter
  '\Thermal Zone Information(*)\Temperature' with Get-Counter and turns each thermal zone
  instance into one house reading. These zones measure the inside of the laptop (chip, board,
  chassis sensors chosen by the maker), never the air of a room, so every reading says 'chip'.
  The counter is readable without administrator rights on the machine this was built on.
  The WMI class root/wmi MSAcpi_ThermalZoneTemperature is deliberately NOT used: on the same
  machine, in a normal (non-elevated) shell, it answered 'Access denied'.
Functions (the contract in sources/FORMAT.md):
  Get-WindowsThermalZoneSourceInfo, Test-WindowsThermalZoneSourceAvailable,
  Build-WindowsThermalZoneReadings (pure), Read-WindowsThermalZoneSource (live).
Inputs:
  Build-: an array of samples with InstanceName and CookedValue (whole kelvin) and -ObservedUtc.
Outputs:
  Arrays of New-HouseReading hashtables (celsius stored with full arithmetic precision).
Units:
  Counter value in whole kelvin (K). Output in degrees Celsius (C). Step 1 (whole degree).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7. Windows only.
#>

$windowsThermalZoneSourceRoot = Split-Path -Parent $PSScriptRoot
if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    . (Join-Path $windowsThermalZoneSourceRoot 'HouseReading.ps1')
}
if (-not (Get-Command Test-TangoIsWindows -ErrorAction SilentlyContinue)) {
    $windowsThermalZoneSharedDir = Join-Path (Join-Path $windowsThermalZoneSourceRoot '..') 'shared'
    . (Join-Path $windowsThermalZoneSharedDir 'TangoShell.ps1')
}

# The performance counter path to read.
# WHY: the 'Thermal Zone Information' counter set exposes one 'Temperature' counter per ACPI
# thermal zone; the (*) selects every instance. Value observed on this laptop: 315 and 314.
$Script:WindowsThermalZoneCounterPath = '\Thermal Zone Information(*)\Temperature'

# Offset between kelvin and degrees Celsius.
# WHY: exact by the SI definition of the kelvin and the Celsius scale (0 C = 273.15 K).
$Script:WindowsThermalZoneKelvinOffset = 273.15

# Smallest change the counter can report, in degrees Celsius.
# WHY: the counter returns whole kelvin, and 1 K = 1 C in size. Observed values are integers.
$Script:WindowsThermalZoneStepC = 1.0

# Plausible range for a zone value, in kelvin (200 K is -73.15 C, 400 K is 126.85 C); both ends
# are accepted, anything outside is shown as '--' with the value it reported.
# WHY: a laptop that is running cannot be that cold, and its parts would be past any working
# temperature that hot, so a value outside is a firmware placeholder or a misread, not a
# temperature. These are sanity limits chosen here, not limits stated by Microsoft or a maker.
$Script:WindowsThermalZoneLowestPlausibleK = 200.0
$Script:WindowsThermalZoneHighestPlausibleK = 400.0

# Text used as the reading's provenance.
$Script:WindowsThermalZoneSourceText = 'Windows counter \Thermal Zone Information(*)\Temperature (kelvin)'

function Get-WindowsThermalZoneSourceInfo {
    <#
    What it does: describes this source for the registry and the screens.
    Inputs: none.
    Outputs: ordered hashtable per sources/FORMAT.md.
    Units: bound in degrees Celsius ($null: not documented by Microsoft).
    #>
    return [ordered]@{
        name         = 'windows thermal zones'
        kind         = 'live'
        label        = 'M'
        quantity     = 'chip'
        bound        = $null
        bound_source = 'not stated by source'
        platforms    = @('windows')
        needs        = 'nothing'
    }
}

function Test-WindowsThermalZoneSourceAvailable {
    <#
    What it does: quick, read-only check that this machine can read the counter. Never throws.
    Inputs: none.
    Outputs: [ordered]@{ available = $bool; reason = '...' }.
    #>
    try {
        if (-not (Test-TangoIsWindows)) {
            return [ordered]@{ available = $false; reason = 'windows only' }
        }
        if (-not (Get-Command Get-Counter -ErrorAction SilentlyContinue)) {
            return [ordered]@{ available = $false; reason = 'Get-Counter is not available' }
        }
        $counterSet = Get-Counter -ListSet 'Thermal Zone Information' -ErrorAction Stop
        if ($null -eq $counterSet) {
            return [ordered]@{ available = $false; reason = 'no thermal zone counters on this machine' }
        }
        return [ordered]@{ available = $true; reason = 'thermal zone counters found' }
    } catch {
        return [ordered]@{ available = $false; reason = ('thermal zone counters not readable: ' + $_.Exception.Message) }
    }
}

function New-WindowsThermalZoneUnknownReading {
    <#
    What it does: builds the one reading that says a value is unknown, with the reason.
    Inputs: SensorName [string], Reason [string], ObservedUtc [DateTime or null].
    Outputs: a New-HouseReading hashtable with celsius = $null.
    #>
    param(
        [string]$SensorName,
        [string]$Reason,
        $ObservedUtc = $null
    )
    return New-HouseReading -Room 'laptop' -Sensor $SensorName -Quantity 'chip' -Celsius $null `
        -Reason $Reason -Label 'M' -Source $Script:WindowsThermalZoneSourceText -Kind 'live' `
        -ObservedUtc $ObservedUtc -StepC $Script:WindowsThermalZoneStepC
}

function Build-WindowsThermalZoneReadings {
    <#
    What it does:
      Pure. Converts counter samples to house readings. A sample whose value is missing, not a
      number, below absolute zero, or outside 200 K to 400 K ('zone reported N K, not plausible')
      becomes a reading with celsius = $null and a reason.
      No samples at all gives one such reading. Never throws on bad input.
    Inputs:
      Samples     - array of objects with InstanceName [string] and CookedValue (kelvin).
      ObservedUtc - the instant the samples were taken (UTC DateTime).
    Outputs:
      Array of New-HouseReading hashtables.
    Units:
      CookedValue in kelvin; celsius = kelvin - 273.15; bound unknown (reason given); step 1.
    #>
    param(
        $Samples = @(),
        $ObservedUtc = $null
    )
    $readingList = New-Object System.Collections.Generic.List[object]
    $sampleArray = @($Samples | Where-Object { $null -ne $_ })
    if ($sampleArray.Count -eq 0) {
        $readingList.Add((New-WindowsThermalZoneUnknownReading -SensorName 'none' -Reason 'no thermal zone samples' -ObservedUtc $ObservedUtc))
        return $readingList.ToArray()
    }
    foreach ($sample in $sampleArray) {
        $sensorName = 'unknown'
        try {
            if (-not [string]::IsNullOrWhiteSpace([string]$sample.InstanceName)) { $sensorName = [string]$sample.InstanceName }
        } catch { $sensorName = 'unknown' }

        $kelvinValue = 0.0
        $rawValue = $null
        try { $rawValue = $sample.CookedValue } catch { $rawValue = $null }
        $isNumber = $false
        if ($null -ne $rawValue -and ($rawValue -isnot [string])) {
            try {
                $kelvinValue = [double]$rawValue
                $isNumber = $true
            } catch { $isNumber = $false }
        }
        if (-not $isNumber -or [double]::IsNaN($kelvinValue) -or [double]::IsInfinity($kelvinValue)) {
            $readingList.Add((New-WindowsThermalZoneUnknownReading -SensorName $sensorName -Reason 'counter value missing or not a number' -ObservedUtc $ObservedUtc))
            continue
        }
        if ($kelvinValue -lt 0.0) {
            $readingList.Add((New-WindowsThermalZoneUnknownReading -SensorName $sensorName -Reason 'counter value below absolute zero' -ObservedUtc $ObservedUtc))
            continue
        }
        if ($kelvinValue -lt $Script:WindowsThermalZoneLowestPlausibleK -or $kelvinValue -gt $Script:WindowsThermalZoneHighestPlausibleK) {
            $kelvinText = $kelvinValue.ToString('0.##', [System.Globalization.CultureInfo]::InvariantCulture)
            $readingList.Add((New-WindowsThermalZoneUnknownReading -SensorName $sensorName -Reason ('zone reported ' + $kelvinText + ' K, not plausible') -ObservedUtc $ObservedUtc))
            continue
        }
        # Rounded to 2 decimals: kelvin is whole and 273.15 has 2, so this only removes binary float noise.
        $celsiusValue = [Math]::Round($kelvinValue - $Script:WindowsThermalZoneKelvinOffset, 2)
        $readingList.Add((New-HouseReading -Room 'laptop' -Sensor $sensorName -Quantity 'chip' `
            -Celsius $celsiusValue -UncertaintyC $null -UncertaintyReason 'accuracy not documented' `
            -Label 'M' -Source $Script:WindowsThermalZoneSourceText -Kind 'live' `
            -ObservedUtc $ObservedUtc -StepC $Script:WindowsThermalZoneStepC `
            -Note 'inside the laptop, not room air'))
    }
    return $readingList.ToArray()
}

function Read-WindowsThermalZoneSource {
    <#
    What it does:
      Live. Reads the counter once, builds readings, returns them. On any failure returns one
      reading with celsius = $null and the reason. Never throws, never returns a stale value.
    Inputs: none.
    Outputs: array of New-HouseReading hashtables.
    #>
    $observedNow = [DateTime]::UtcNow
    try {
        $availability = Test-WindowsThermalZoneSourceAvailable
        if (-not $availability.available) {
            return @(New-WindowsThermalZoneUnknownReading -SensorName 'none' -Reason $availability.reason -ObservedUtc $observedNow)
        }
        $counterResult = Get-Counter -Counter $Script:WindowsThermalZoneCounterPath -ErrorAction Stop
        $observedNow = [DateTime]::UtcNow
        return @(Build-WindowsThermalZoneReadings -Samples @($counterResult.CounterSamples) -ObservedUtc $observedNow)
    } catch {
        return @(New-WindowsThermalZoneUnknownReading -SensorName 'none' -Reason ('counter read failed: ' + $_.Exception.Message) -ObservedUtc $observedNow)
    }
}
