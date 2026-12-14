<#
Script: 02-since-breakfast/sources/LinuxSysfsSource.ps1
What it does:
  Source plugin 'LinuxSysfs' for chapter 2. Reads (read-only) the Linux kernel's temperature
  files under /sys and turns each into one house reading:
    /sys/class/thermal/thermal_zone*/temp      millidegree C  (type in the sibling 'type' file)
    /sys/class/power_supply/*/temp             tenths of a degree C (battery)
    /sys/class/hwmon/hwmon*/temp*_input        millidegree C  (chip name in hwmon*/name)
  None of these measures room air. Quantity rules (kept simple on purpose):
    power_supply  -> 'battery'
    hwmon         -> 'chip'
    thermal_zone  -> 'board' when its type text contains 'acpitz' or 'board' (ACPI zones are
                     usually a board sensor chosen by the maker), otherwise 'chip'.
  The kernel states no accuracy for these files, so every reading has bound $null with the reason
  'accuracy not documented'. The display rule then prints '--' for a value whose step is below 1,
  which is correct: a decimal with no bound would be an invented digit.
Functions (the contract in sources/FORMAT.md):
  Get-LinuxSysfsSourceInfo, Test-LinuxSysfsSourceAvailable, Build-LinuxSysfsReadings (pure),
  Read-LinuxSysfsSource (live).
Inputs:
  Build-: -Entries, an array of @{ path = '...'; text = '...'; type_text = '...' } and -ObservedUtc.
  path is the sysfs path the text came from; text is the file content; type_text is the content of
  the sibling 'type' file (thermal zones) or 'name' file (hwmon), or empty.
Outputs:
  Arrays of New-HouseReading hashtables.
Units:
  thermal_zone and hwmon files: integer millidegree C (step 0.001). power_supply: integer tenths
  of a degree C (step 0.1). Output in degrees Celsius.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Linux). Linux only.
#>

$linuxSysfsSourceRoot = Split-Path -Parent $PSScriptRoot
if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    . (Join-Path $linuxSysfsSourceRoot 'HouseReading.ps1')
}
if (-not (Get-Command Test-TangoIsWindows -ErrorAction SilentlyContinue)) {
    $linuxSysfsSharedDir = Join-Path (Join-Path $linuxSysfsSourceRoot '..') 'shared'
    . (Join-Path $linuxSysfsSharedDir 'TangoShell.ps1')
}

# Divisors from the raw integer to degrees Celsius.
# WHY thermal_zone/hwmon: these files hold millidegree Celsius (1000 per degree) - see
# research/since-breakfast-device-sensors.md for how well each unit is stated by the kernel docs.
$Script:LinuxSysfsMillidegreeDivisor = 1000.0
# WHY power_supply: the kernel power_supply ABI doc says 'Represented in 1/10 Degrees Celsius'.
$Script:LinuxSysfsTenthsDivisor = 10.0

# Step (smallest reportable change) per unit, in degrees C. It is the unit of the integer.
$Script:LinuxSysfsMillidegreeStepC = 0.001
$Script:LinuxSysfsTenthsStepC = 0.1

# Lowest physically possible temperature; a file claiming less is rejected as unreadable.
# WHY: absolute zero is -273.15 C by the SI definition of the kelvin.
$Script:LinuxSysfsAbsoluteZeroC = -273.15

# Directories scanned by the live reader.
$Script:LinuxSysfsClassRoot = '/sys/class'

function Get-LinuxSysfsSourceInfo {
    <#
    What it does: describes this source for the registry and the screens.
    Inputs: none.
    Outputs: ordered hashtable per sources/FORMAT.md. quantity is 'chip' as the default; battery
             and board readings carry their own quantity.
    Units: bound in degrees Celsius ($null: the kernel documents none).
    #>
    return [ordered]@{
        name         = 'linux sysfs temperatures'
        kind         = 'live'
        label        = 'M'
        quantity     = 'chip'
        bound        = $null
        bound_source = 'not stated by source'
        platforms    = @('linux')
        needs        = 'nothing'
    }
}

function Test-LinuxSysfsSourceAvailable {
    <#
    What it does: quick, read-only check for any of the three sysfs class folders. Never throws.
    Inputs: none.
    Outputs: [ordered]@{ available = $bool; reason = '...' }.
    #>
    try {
        if (Test-TangoIsWindows) {
            return [ordered]@{ available = $false; reason = 'linux only' }
        }
        $foundNames = @()
        foreach ($className in @('thermal', 'power_supply', 'hwmon')) {
            if (Test-Path -LiteralPath (Join-Path $Script:LinuxSysfsClassRoot $className)) { $foundNames += $className }
        }
        if ($foundNames.Count -eq 0) {
            return [ordered]@{ available = $false; reason = 'no thermal, power_supply or hwmon folder under /sys/class' }
        }
        return [ordered]@{ available = $true; reason = ('found: ' + ($foundNames -join ', ')) }
    } catch {
        return [ordered]@{ available = $false; reason = ('sysfs not readable: ' + $_.Exception.Message) }
    }
}

function Get-LinuxSysfsEntryKind {
    <#
    What it does: decides which kind of sysfs file a path is, from the path alone.
    Inputs: Path [string] (either slash style).
    Outputs: 'thermal_zone', 'power_supply', 'hwmon' or $null when it is none of them.
    #>
    param([string]$Path)
    $slashPath = ([string]$Path).Replace('\', '/')
    if ($slashPath -match '/thermal/thermal_zone[^/]*/temp$') { return 'thermal_zone' }
    if ($slashPath -match '/power_supply/[^/]+/temp$') { return 'power_supply' }
    if ($slashPath -match '/hwmon/hwmon[^/]*/temp[^/]*_input$') { return 'hwmon' }
    return $null
}

function Get-LinuxSysfsSensorName {
    <#
    What it does: builds a short sensor name from a sysfs path and its type/name text.
    Inputs: Path [string], KindName [string], TypeText [string].
    Outputs: for example 'thermal_zone0 (x86_pkg_temp)', 'BAT0', 'hwmon1/temp1_input (coretemp)'.
    #>
    param([string]$Path, [string]$KindName, [string]$TypeText)
    $parts = @(([string]$Path).Replace('\', '/').Split('/') | Where-Object { $_ -ne '' })
    $count = $parts.Count
    $typeClean = ([string]$TypeText).Trim()
    $baseName = $Path
    if ($KindName -eq 'thermal_zone' -and $count -ge 2) { $baseName = $parts[$count - 2] }
    elseif ($KindName -eq 'power_supply' -and $count -ge 2) { $baseName = $parts[$count - 2] }
    elseif ($KindName -eq 'hwmon' -and $count -ge 2) { $baseName = $parts[$count - 2] + '/' + $parts[$count - 1] }
    if ($KindName -ne 'power_supply' -and $typeClean -ne '') { return "$baseName ($typeClean)" }
    return $baseName
}

function Build-LinuxSysfsReadings {
    <#
    What it does:
      Pure. Converts sysfs file contents to house readings. Text that is not a whole integer,
      is empty, or is below absolute zero becomes a reading with celsius = $null and a reason.
      A path that is none of the three known kinds is also reported unknown. No entries gives one
      such reading. Never throws on bad input.
    Inputs:
      Entries     - array of @{ path; text; type_text } (hashtables or objects).
      ObservedUtc - the instant the files were read (UTC DateTime).
    Outputs:
      Array of New-HouseReading hashtables.
    Units:
      raw integer / 1000 (thermal_zone, hwmon) or / 10 (power_supply) = degrees Celsius.
    #>
    param(
        $Entries = @(),
        $ObservedUtc = $null
    )
    $readingList = New-Object System.Collections.Generic.List[object]
    $entryArray = @($Entries | Where-Object { $null -ne $_ })
    if ($entryArray.Count -eq 0) {
        $readingList.Add((New-HouseReading -Room 'this machine' -Sensor 'none' -Quantity 'chip' -Celsius $null `
            -Reason 'no sysfs temperature files given' -Label 'M' -Source 'Linux sysfs' -Kind 'live' -ObservedUtc $ObservedUtc))
        return $readingList.ToArray()
    }
    foreach ($entry in $entryArray) {
        $pathText = ''
        $rawText = ''
        $typeText = ''
        try { $pathText = [string]$entry.path } catch { $pathText = '' }
        try { $rawText = [string]$entry.text } catch { $rawText = '' }
        try { $typeText = [string]$entry.type_text } catch { $typeText = '' }

        $kindName = Get-LinuxSysfsEntryKind -Path $pathText
        $sourceText = 'Linux sysfs ' + $pathText
        if ($null -eq $kindName) {
            $readingList.Add((New-HouseReading -Room 'this machine' -Sensor $(if ($pathText -eq '') { 'unknown' } else { $pathText }) -Quantity 'chip' `
                -Celsius $null -Reason 'path is not a known sysfs temperature file' -Label 'M' -Source $sourceText -Kind 'live' -ObservedUtc $ObservedUtc))
            continue
        }

        $quantityName = 'chip'
        $divisor = $Script:LinuxSysfsMillidegreeDivisor
        $stepValue = $Script:LinuxSysfsMillidegreeStepC
        if ($kindName -eq 'power_supply') {
            $quantityName = 'battery'
            $divisor = $Script:LinuxSysfsTenthsDivisor
            $stepValue = $Script:LinuxSysfsTenthsStepC
        } elseif ($kindName -eq 'thermal_zone' -and ($typeText.ToLowerInvariant() -match 'acpitz|board')) {
            $quantityName = 'board'
        }
        $sensorName = Get-LinuxSysfsSensorName -Path $pathText -KindName $kindName -TypeText $typeText

        $trimmed = $rawText.Trim()
        $isInteger = ($trimmed -match '^-?[0-9]{1,15}$')
        $celsiusValue = $null
        if ($isInteger) {
            $celsiusValue = ([double]$trimmed) / $divisor
            if ($celsiusValue -lt $Script:LinuxSysfsAbsoluteZeroC) { $celsiusValue = $null; $isInteger = $false }
        }
        if (-not $isInteger) {
            $readingList.Add((New-HouseReading -Room 'this machine' -Sensor $sensorName -Quantity $quantityName -Celsius $null `
                -Reason 'file text is not a whole number or is below absolute zero' -Label 'M' -Source $sourceText -Kind 'live' `
                -ObservedUtc $ObservedUtc -StepC $stepValue))
            continue
        }
        $readingList.Add((New-HouseReading -Room 'this machine' -Sensor $sensorName -Quantity $quantityName `
            -Celsius $celsiusValue -UncertaintyC $null -UncertaintyReason 'accuracy not documented' `
            -Label 'M' -Source $sourceText -Kind 'live' -ObservedUtc $ObservedUtc -StepC $stepValue))
    }
    return $readingList.ToArray()
}

function Read-LinuxSysfsFileText {
    <#
    What it does: reads one small sysfs file as text, or returns '' when it cannot be read.
    Inputs: Path [string]. Outputs: [string]. Read-only.
    #>
    param([string]$Path)
    try {
        if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return '' }
        return [System.IO.File]::ReadAllText($Path)
    } catch {
        return ''
    }
}

function Read-LinuxSysfsSource {
    <#
    What it does:
      Live. Finds the three kinds of temperature files, reads them (read-only), builds readings.
      On any failure returns one reading with celsius = $null and the reason. Never throws.
    Inputs: none.
    Outputs: array of New-HouseReading hashtables.
    #>
    $observedNow = [DateTime]::UtcNow
    try {
        $availability = Test-LinuxSysfsSourceAvailable
        if (-not $availability.available) {
            return @(New-HouseReading -Room 'this machine' -Sensor 'none' -Quantity 'chip' -Celsius $null -Reason $availability.reason `
                -Label 'M' -Source 'Linux sysfs' -Kind 'live' -ObservedUtc $observedNow)
        }
        $entryList = New-Object System.Collections.Generic.List[object]
        $thermalDir = Join-Path $Script:LinuxSysfsClassRoot 'thermal'
        $powerDir = Join-Path $Script:LinuxSysfsClassRoot 'power_supply'
        $hwmonDir = Join-Path $Script:LinuxSysfsClassRoot 'hwmon'
        if (Test-Path -LiteralPath $thermalDir) {
            foreach ($zoneFolder in @(Get-ChildItem -LiteralPath $thermalDir -Filter 'thermal_zone*' -ErrorAction SilentlyContinue)) {
                $tempPath = Join-Path $zoneFolder.FullName 'temp'
                $entryList.Add(@{ path = $tempPath; text = (Read-LinuxSysfsFileText -Path $tempPath); type_text = (Read-LinuxSysfsFileText -Path (Join-Path $zoneFolder.FullName 'type')) })
            }
        }
        if (Test-Path -LiteralPath $powerDir) {
            foreach ($supplyFolder in @(Get-ChildItem -LiteralPath $powerDir -ErrorAction SilentlyContinue)) {
                $tempPath = Join-Path $supplyFolder.FullName 'temp'
                if (Test-Path -LiteralPath $tempPath) {
                    $entryList.Add(@{ path = $tempPath; text = (Read-LinuxSysfsFileText -Path $tempPath); type_text = '' })
                }
            }
        }
        if (Test-Path -LiteralPath $hwmonDir) {
            foreach ($hwmonFolder in @(Get-ChildItem -LiteralPath $hwmonDir -Filter 'hwmon*' -ErrorAction SilentlyContinue)) {
                $chipName = Read-LinuxSysfsFileText -Path (Join-Path $hwmonFolder.FullName 'name')
                foreach ($inputFile in @(Get-ChildItem -LiteralPath $hwmonFolder.FullName -Filter 'temp*_input' -ErrorAction SilentlyContinue)) {
                    $entryList.Add(@{ path = $inputFile.FullName; text = (Read-LinuxSysfsFileText -Path $inputFile.FullName); type_text = $chipName })
                }
            }
        }
        $observedNow = [DateTime]::UtcNow
        return @(Build-LinuxSysfsReadings -Entries $entryList.ToArray() -ObservedUtc $observedNow)
    } catch {
        return @(New-HouseReading -Room 'this machine' -Sensor 'none' -Quantity 'chip' -Celsius $null `
            -Reason ('sysfs read failed: ' + $_.Exception.Message) -Label 'M' -Source 'Linux sysfs' -Kind 'live' -ObservedUtc $observedNow)
    }
}
