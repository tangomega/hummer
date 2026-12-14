<#
Script: 02-since-breakfast/sources/Sht45Source.ps1
What it does:
  Source plugin "Sht45": reads one Sensirion SHT45 temperature and humidity sensor wired to the
  I2C bus of a Raspberry Pi (optional sensor kit), and turns its 6 raw bytes into one house
  reading of room air temperature. Only the temperature is returned (humidity is checked by its
  CRC but not reported, because chapter 2 reports temperatures only).
  Contract: see sources/FORMAT.md. Tests call only Build-Sht45Readings and the pure helpers.
Primary source (every constant below cites it):
  Sensirion, "SHT4x Datasheet", document D1, Version 7.3 - June 2026
  https://sensirion.com/media/documents/33FD6951/6555C40E/Sensirion_Datasheet_SHT4x.pdf
  Section and table numbers below refer to that version. See research/optional-sensor-kit.md.
Live read on Linux (documented, run by Read-Sht45Source):
  1. i2ctransfer -y 1 w1@0x44 0xfd       (write the measure command, bus 1 = the Pi header pins)
  2. wait at least 10 ms                  (datasheet Figure 1 pseudo code waits 0.01 s)
  3. i2ctransfer -y 1 r6@0x44            (read 6 bytes)
     The tool prints the bytes as text such as: 0x61 0x47 0x5d 0x68 0x72 0x0b
Inputs:
  Raw bytes or the i2ctransfer text, an observation time, and the room name.
Outputs:
  Arrays of New-HouseReading hashtables (one reading, with celsius $null and a reason on failure).
Units:
  Temperature in degrees Celsius. Bound in degrees Celsius (equal to kelvin-sized degrees).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    $sht45HouseReadingPath = Join-Path (Join-Path $PSScriptRoot '..') 'HouseReading.ps1'
    . $sht45HouseReadingPath
}

# I2C address of the SHT45. Datasheet D1 v7.3, Figure 1 pseudo code: i2c_addr=0x44, and the
# product table lists SHT45-AD1B with address 0x44.
$Script:Sht45I2cAddress = 0x44

# Command "measure T and RH with high precision (high repeatability)". Datasheet D1 v7.3,
# section 4.5 Table 8: 0xFD, 6 response bytes.
$Script:Sht45MeasureHighCommand = 0xFD

# Response length in bytes: T msb, T lsb, CRC, RH msb, RH lsb, CRC. Datasheet D1 v7.3,
# section 4.5 Table 8 (response length including CRC = 6).
$Script:Sht45ResponseLength = 6

# CRC-8 properties. Datasheet D1 v7.3, section 4.4 Table 7: polynomial 0x31
# (x8 + x5 + x4 + 1), initialization 0xFF, no reflection, final XOR 0x00, example
# CRC(0xBEEF) = 0x92.
$Script:Sht45CrcPolynomial = 0x31
$Script:Sht45CrcInitial = 0xFF

# Temperature conversion T = -45 + 175 * S_T / (2^16 - 1) in degrees C. Datasheet D1 v7.3,
# section 4.6 equation (2), and the Figure 1 pseudo code (t_degC = -45 + 175 * t_ticks/65535).
$Script:Sht45TemperatureOffsetC = -45.0
$Script:Sht45TemperatureSpanC = 175.0
$Script:Sht45TickFullScale = 65535.0

# Wait between the command and the read when measuring live. The datasheet pseudo code waits
# 0.01 s (Figure 1); Table 5 gives the high repeatability measurement time as 6.9 ms typ and
# 8.3 ms max. 20 ms adds margin for the coarse sleep timer of the operating system.
$Script:Sht45LiveWaitMilliseconds = 20

# Temperature accuracy bound. Datasheet D1 v7.3, section 2.2 Table 2 says SHT45 T accuracy is
# typ. 0.1 C and max. "see Figure 13". Figure 13 ("SHT45 typical and maximal temperature
# accuracy") draws the max line on the +/-0.3 C gridline from -40 C until about +90 C, then
# rising to about +/-0.6 C at +125 C. This is read off a graph, so only the flat part that is
# unambiguous is used: -40 C to +80 C (10 C clear of the knee). The MAX line is used, not the
# typical line, because the house reports a bound, not a hope.
$Script:Sht45BoundMaxC = 0.3
$Script:Sht45BoundFlatLowC = -40.0
$Script:Sht45BoundFlatHighC = 80.0

# Stable text used in several places.
$Script:Sht45SourceText = 'Sensirion SHT45 on i2c address 0x44, datasheet D1 v7.3'
$Script:Sht45BoundSourceText = 'Sensirion SHT4x datasheet D1 v7.3, Figure 13, SHT45 max'

function Get-Sht45SourceInfo {
    <#
    What it does:
      Describes this source for the registry and the screens.
    Inputs:
      none.
    Outputs:
      Ordered hashtable: name, kind, label, quantity, bound, bound_source, platforms, needs.
      The bound shown here is the datasheet max inside -40 C to +80 C (0.3 C); the per-reading
      bound comes from Get-Sht45BoundC at the measured temperature.
    Units:
      bound in degrees Celsius.
    #>
    return [ordered]@{
        name         = 'sht45 sensor'
        kind         = 'live'
        label        = 'M'
        quantity     = 'air'
        bound        = $Script:Sht45BoundMaxC
        bound_source = $Script:Sht45BoundSourceText
        platforms    = @('linux')
        needs        = 'the optional kit'
    }
}

function Test-Sht45SourceAvailable {
    <#
    What it does:
      Quick, read-only check whether a live read could work: Linux, the i2ctransfer tool is on
      the path, and the Pi's I2C bus 1 device node exists.
    Inputs:
      none.
    Outputs:
      Ordered hashtable { available [bool]; reason [string] }. Never throws.
    Units:
      none.
    #>
    try {
        # PlatformID Unix covers Linux in both PowerShell 7 and the mono-less 5.1 case (which
        # is Windows only); this avoids touching $IsLinux.
        if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Unix) {
            return [ordered]@{ available = $false; reason = 'needs the optional kit on a raspberry pi (linux)' }
        }
        if (-not (Get-Command 'i2ctransfer' -ErrorAction SilentlyContinue)) {
            return [ordered]@{ available = $false; reason = 'i2ctransfer not found (package i2c-tools)' }
        }
        if (-not (Test-Path -LiteralPath '/dev/i2c-1')) {
            return [ordered]@{ available = $false; reason = '/dev/i2c-1 not found (enable i2c)' }
        }
        return [ordered]@{ available = $true; reason = 'i2c bus 1 and i2ctransfer present' }
    } catch {
        return [ordered]@{ available = $false; reason = "check failed: $($_.Exception.Message)" }
    }
}

function Get-Sht45Crc8 {
    <#
    What it does:
      Computes the Sensirion CRC-8 of a byte sequence (bitwise, no table).
    Inputs:
      Bytes [byte[]] - the data bytes (for the SHT45, the two bytes before each CRC byte).
    Outputs:
      [int] 0..255.
    Units:
      none.
    Why this algorithm:
      Datasheet D1 v7.3 section 4.4 Table 7: polynomial 0x31, init 0xFF, no reflection, no final
      XOR. Test vector from the same table: CRC(0xBEEF) = 0x92.
    #>
    param([Parameter(Mandatory = $true)][byte[]]$Bytes)
    $crcValue = [int]$Script:Sht45CrcInitial
    foreach ($dataByte in $Bytes) {
        $crcValue = $crcValue -bxor [int]$dataByte
        for ($bitIndex = 0; $bitIndex -lt 8; $bitIndex++) {
            # Shift left; when the bit shifted out of the top is 1, subtract the polynomial (xor).
            if (($crcValue -band 0x80) -ne 0) {
                $crcValue = (($crcValue -shl 1) -bxor [int]$Script:Sht45CrcPolynomial) -band 0xFF
            } else {
                $crcValue = ($crcValue -shl 1) -band 0xFF
            }
        }
    }
    return $crcValue
}

function ConvertTo-Sht45Celsius {
    <#
    What it does:
      Converts the 16-bit temperature ticks S_T to degrees Celsius.
    Inputs:
      Ticks [int] - 0..65535, the two temperature bytes read as a big-endian number
                    (T msb * 256 + T lsb, datasheet Figure 1 pseudo code).
    Outputs:
      [double] degrees Celsius: -45 at 0 ticks, +130 at 65535 ticks.
    Units:
      degrees Celsius.
    Why this formula:
      Datasheet D1 v7.3 section 4.6 equation (2): T = -45 + 175 * S_T / (2^16 - 1).
    #>
    param([Parameter(Mandatory = $true)][ValidateRange(0, 65535)][int]$Ticks)
    return $Script:Sht45TemperatureOffsetC + $Script:Sht45TemperatureSpanC * ([double]$Ticks / $Script:Sht45TickFullScale)
}

function Get-Sht45BoundC {
    <#
    What it does:
      Gives the absolute temperature accuracy bound of an SHT45 at a given temperature.
    Inputs:
      Celsius [double] - the measured temperature.
    Outputs:
      Ordered hashtable { bound [double or null]; reason [string]; basis [string] }.
      Inside -40 C to +80 C: bound 0.3 C, basis 'max' (the datasheet's maximum line, not the
      typical 0.1 C). Outside that range: bound $null with a reason, because the max line rises
      near +90 C and is only available as a graph.
    Units:
      degrees Celsius.
    Why:
      Datasheet D1 v7.3 Table 2 (typ. 0.1 C, max. see Figure 13) and Figure 13. See the notes
      next to the constants at the top of this file.
    #>
    param([Parameter(Mandatory = $true)][double]$Celsius)
    if ($Celsius -ge $Script:Sht45BoundFlatLowC -and $Celsius -le $Script:Sht45BoundFlatHighC) {
        return [ordered]@{ bound = $Script:Sht45BoundMaxC; reason = ''; basis = 'max' }
    }
    return [ordered]@{
        bound  = $null
        reason = 'outside -40 to 80 C, where the datasheet max line is read as flat'
        basis  = ''
    }
}

function ConvertFrom-Sht45I2cTransferText {
    <#
    What it does:
      Parses the text printed by i2ctransfer into bytes.
    Inputs:
      Text [string] - such as '0x61 0x47 0x5d 0x68 0x72 0x0b' (one or more lines). Lines whose
                      first non-blank character is '#' are comments (fixtures start with one).
    Outputs:
      [byte[]] in the order printed. An empty array when nothing parses.
    Units:
      none.
    Why:
      i2ctransfer prints each byte as 0x followed by two hex digits separated by spaces (see
      its manual page, i2ctransfer(8)); the pattern below accepts exactly that.
    #>
    param([AllowEmptyString()][string]$Text = '')
    $byteList = New-Object System.Collections.Generic.List[byte]
    foreach ($line in ($Text -split "`r?`n")) {
        if ($line.TrimStart().StartsWith('#')) { continue }
        foreach ($match in [regex]::Matches($line, '0[xX]([0-9a-fA-F]{2})(?![0-9a-fA-F])')) {
            $byteList.Add([Convert]::ToByte($match.Groups[1].Value, 16))
        }
    }
    return ,([byte[]]$byteList.ToArray())
}

function New-Sht45UnknownReading {
    <#
    What it does:
      Builds the reading used on every failure: celsius $null and a reason, never a value.
    Inputs:
      Room [string], Reason [string], ObservedUtc [DateTime or null], Kind [string].
    Outputs:
      One New-HouseReading hashtable.
    Units:
      none.
    #>
    param(
        [string]$Room = '',
        [Parameter(Mandatory = $true)][string]$Reason,
        $ObservedUtc = $null,
        [string]$Kind = 'live'
    )
    $roomText = $Room
    if ([string]::IsNullOrWhiteSpace($roomText)) { $roomText = '--' }
    return New-HouseReading -Room $roomText -Sensor 'SHT45' -Quantity 'air' -Celsius $null `
        -Reason $Reason -Label 'M' -Source $Script:Sht45SourceText -Kind $Kind -ObservedUtc $ObservedUtc
}

function Build-Sht45Readings {
    <#
    What it does:
      Pure. Turns one SHT45 response (6 bytes, or the i2ctransfer text of them) into one air
      temperature reading. Checks both CRC bytes; any mismatch gives no value.
    Inputs:
      I2cTransferText [string] - i2ctransfer output text; or
      Bytes [byte[]]           - the 6 response bytes (use one of the two).
      ObservedUtc [DateTime]   - when this machine received the bytes.
      Room [string]            - where the sensor is; required, no default. Empty gives
                                 celsius $null with reason 'room not set'.
      Kind [string]            - 'live' (default) or 'fixture'.
    Outputs:
      Array with one New-HouseReading: label M, quantity air, bound from Get-Sht45BoundC.
      Failures: reason 'room not set', 'no bytes given', 'expected 6 bytes, got N',
      'crc mismatch'.
    Units:
      degrees Celsius.
    #>
    param(
        [string]$I2cTransferText = '',
        [byte[]]$Bytes = $null,
        $ObservedUtc = $null,
        [string]$Room = '',
        [ValidateSet('live', 'fixture')][string]$Kind = 'live'
    )

    if ([string]::IsNullOrWhiteSpace($Room)) {
        return @(New-Sht45UnknownReading -Room '' -Reason 'room not set' -ObservedUtc $ObservedUtc -Kind $Kind)
    }

    $responseBytes = $Bytes
    if ($null -eq $responseBytes -or $responseBytes.Count -eq 0) {
        $responseBytes = ConvertFrom-Sht45I2cTransferText -Text $I2cTransferText
    }
    if ($null -eq $responseBytes -or $responseBytes.Count -eq 0) {
        return @(New-Sht45UnknownReading -Room $Room -Reason 'no bytes given' -ObservedUtc $ObservedUtc -Kind $Kind)
    }
    if ($responseBytes.Count -ne $Script:Sht45ResponseLength) {
        return @(New-Sht45UnknownReading -Room $Room -Reason "expected $($Script:Sht45ResponseLength) bytes, got $($responseBytes.Count)" -ObservedUtc $ObservedUtc -Kind $Kind)
    }

    # Layout: [0] T msb, [1] T lsb, [2] T crc, [3] RH msb, [4] RH lsb, [5] RH crc.
    $temperatureCrc = Get-Sht45Crc8 -Bytes ([byte[]]@($responseBytes[0], $responseBytes[1]))
    $humidityCrc = Get-Sht45Crc8 -Bytes ([byte[]]@($responseBytes[3], $responseBytes[4]))
    if ($temperatureCrc -ne [int]$responseBytes[2] -or $humidityCrc -ne [int]$responseBytes[5]) {
        return @(New-Sht45UnknownReading -Room $Room -Reason 'crc mismatch' -ObservedUtc $ObservedUtc -Kind $Kind)
    }

    $ticks = ([int]$responseBytes[0] * 256) + [int]$responseBytes[1]
    $celsius = ConvertTo-Sht45Celsius -Ticks $ticks
    $bound = Get-Sht45BoundC -Celsius $celsius

    $note = ''
    if ($null -ne $bound.bound) { $note = 'bound is the datasheet max, not typical' }

    return @(New-HouseReading -Room $Room -Sensor 'SHT45' -Quantity 'air' -Celsius $celsius `
        -UncertaintyC $bound.bound -UncertaintyReason $bound.reason -Label 'M' `
        -Source "$($Script:Sht45SourceText); $($Script:Sht45BoundSourceText)" -Kind $Kind `
        -ObservedUtc $ObservedUtc -Note $note)
}

function Read-Sht45Source {
    <#
    What it does:
      Live. Runs the two i2ctransfer calls described at the top of this file and builds the
      reading. Read-only on the bus apart from the measure command the sensor needs.
    Inputs:
      Room [string] - where the sensor is (required for a value).
    Outputs:
      Array with one reading. On any failure the reading has celsius $null and the reason. Never
      throws and never returns an earlier value.
    Units:
      degrees Celsius.
    #>
    param([string]$Room = '')
    $observedUtc = $null
    try {
        $availability = Test-Sht45SourceAvailable
        if (-not $availability.available) {
            return @(New-Sht45UnknownReading -Room $Room -Reason $availability.reason)
        }
        $addressText = ('0x{0:x2}' -f $Script:Sht45I2cAddress)
        $commandText = ('0x{0:x2}' -f $Script:Sht45MeasureHighCommand)
        $writeOutput = & i2ctransfer -y 1 "w1@$addressText" $commandText 2>&1
        if ($LASTEXITCODE -ne 0) {
            return @(New-Sht45UnknownReading -Room $Room -Reason "i2c write failed: $writeOutput")
        }
        Start-Sleep -Milliseconds $Script:Sht45LiveWaitMilliseconds
        $readOutput = & i2ctransfer -y 1 "r$($Script:Sht45ResponseLength)@$addressText" 2>&1
        $observedUtc = [DateTime]::UtcNow
        if ($LASTEXITCODE -ne 0) {
            return @(New-Sht45UnknownReading -Room $Room -Reason "i2c read failed: $readOutput" -ObservedUtc $observedUtc)
        }
        return @(Build-Sht45Readings -I2cTransferText (($readOutput | ForEach-Object { [string]$_ }) -join "`n") `
            -ObservedUtc $observedUtc -Room $Room -Kind 'live')
    } catch {
        return @(New-Sht45UnknownReading -Room $Room -Reason "read failed: $($_.Exception.Message)" -ObservedUtc $observedUtc)
    }
}
