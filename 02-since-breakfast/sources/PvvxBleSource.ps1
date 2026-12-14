<#
Script: 02-since-breakfast/sources/PvvxBleSource.ps1
What it does:
  Source plugin "PvvxBle": decodes the Bluetooth Low Energy advertisement that a Xiaomi
  LYWSD03MMC thermometer sends when it runs the custom pvvx firmware, and turns it into one
  house reading of room air temperature (optional sensor kit). Only temperature is returned
  (humidity and battery are decoded but not reported, because chapter 2 reports temperatures
  only).
  Contract: see sources/FORMAT.md. Tests call only Build-PvvxBleReadings and the pure helpers.
Primary source (every constant below cites it):
  pvvx, "ATC_MiThermometer" README, section "Custom format advertisement (service data UUID
  0x181A)": https://github.com/pvvx/ATC_MiThermometer (see research/optional-sensor-kit.md).
  The README says "all data little-endian" and gives the struct: size (18), uid (0x16), UUID
  (0x181A), MAC[6], temperature int16 x 0.01 degree, humidity uint16 x 0.01 %, battery_mv
  uint16, battery_level uint8 0..100, counter uint8, flags uint8.
Live read (documented, not wired here):
  On a Raspberry Pi the advertisements can be read with `btmgmt` / `bluetoothctl` (scan on) or
  with `hcidump`. Wiring a listener is left for later; Read-PvvxBleSource says so.
Inputs:
  The service data as hex text, an observation time, and a table of MAC -> room name.
Outputs:
  Arrays of New-HouseReading hashtables.
Units:
  Temperature in degrees Celsius.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    $pvvxHouseReadingPath = Join-Path (Join-Path $PSScriptRoot '..') 'HouseReading.ps1'
    . $pvvxHouseReadingPath
}

# Number of bytes in the payload after the UUID: MAC 6 + temperature 2 + humidity 2 +
# battery mV 2 + battery level 1 + counter 1 + flags 1 = 15. README custom format struct.
$Script:PvvxPayloadLength = 15

# Framing bytes in front of the payload. README: uid = 0x16 (service data, 16-bit UUID type),
# UUID = 0x181A stored little-endian (bytes 0x1A 0x18), and size = 18 (the count of bytes that
# follow the size byte: 1 + 2 + 15).
$Script:PvvxAdTypeServiceData = 0x16
$Script:PvvxUuidLowByte = 0x1A
$Script:PvvxUuidHighByte = 0x18
$Script:PvvxAdSizeValue = 18

# Temperature scale: int16 in units of 0.01 degree C. README struct comment "x 0.01 degree".
$Script:PvvxTemperatureScaleC = 0.01

# Why the bound is unknown. The advertisement does not carry the hardware revision, and the
# README lists different sensors per revision (B1.4 SHTC3, B1.6/B1.7/B1.9/B2.0 SHT4x, plus
# clone sensors on newer boards), so no datasheet figure can be chosen from the data alone.
$Script:PvvxBoundUnknownReason = 'sensor revision unknown; measure side by side'

$Script:PvvxSourceText = 'pvvx ATC_MiThermometer custom firmware advertisement, service data 0x181A'

function Get-PvvxBleSourceInfo {
    <#
    What it does:
      Describes this source for the registry and the screens.
    Inputs:
      none.
    Outputs:
      Ordered hashtable: name, kind, label, quantity, bound ($null: the advertisement does not
      say which sensor chip is inside), bound_source, platforms, needs.
    Units:
      none.
    #>
    return [ordered]@{
        name         = 'pvvx ble thermometer'
        kind         = 'live'
        label        = 'M'
        quantity     = 'air'
        bound        = $null
        bound_source = 'not stated by source'
        platforms    = @('linux')
        needs        = 'the optional kit'
    }
}

function Test-PvvxBleSourceAvailable {
    <#
    What it does:
      Reports whether a live read is possible. It is not wired yet, so the answer is always no.
    Inputs:
      none.
    Outputs:
      Ordered hashtable { available [bool]; reason [string] }. Never throws.
    Units:
      none.
    #>
    return [ordered]@{ available = $false; reason = 'live bluetooth listener not wired yet (optional kit)' }
}

function ConvertFrom-PvvxHexText {
    <#
    What it does:
      Turns hex text into bytes. Spaces, colons, dashes and commas between bytes are ignored.
    Inputs:
      Text [string] - such as '12161a18...' or '12 16 1a 18 ...'.
    Outputs:
      [byte[]], or $null when the text is not an even count of hex digits.
    Units:
      none.
    #>
    param([AllowEmptyString()][string]$Text = '')
    $cleanText = ($Text -replace '[\s:,\-]', '')
    if ($cleanText.Length -eq 0 -or ($cleanText.Length % 2) -ne 0 -or $cleanText -notmatch '^[0-9a-fA-F]+$') {
        return $null
    }
    $byteList = New-Object System.Collections.Generic.List[byte]
    for ($offset = 0; $offset -lt $cleanText.Length; $offset += 2) {
        $byteList.Add([Convert]::ToByte($cleanText.Substring($offset, 2), 16))
    }
    return ,([byte[]]$byteList.ToArray())
}

function Get-PvvxPayload {
    <#
    What it does:
      Strips the optional framing and returns the 15 payload bytes.
    Inputs:
      AllBytes [byte[]] - 15 bytes (payload only), 18 bytes (type 0x16, uuid 0x1A 0x18, payload)
                          or 19 bytes (size 0x12, type, uuid, payload).
    Outputs:
      Ordered hashtable { payload [byte[] or null]; reason [string] }.
    Units:
      none.
    Why three shapes:
      Scanners differ in whether they hand over the whole AD structure or only the service data
      value; the README struct (size, uid, UUID, then data) defines all three.
    #>
    param([Parameter(Mandatory = $true)][byte[]]$AllBytes)
    $total = $AllBytes.Count
    $offset = -1
    if ($total -eq $Script:PvvxPayloadLength) {
        $offset = 0
    } elseif ($total -eq ($Script:PvvxPayloadLength + 3)) {
        $offset = 3
        if ($AllBytes[0] -ne $Script:PvvxAdTypeServiceData -or $AllBytes[1] -ne $Script:PvvxUuidLowByte -or $AllBytes[2] -ne $Script:PvvxUuidHighByte) {
            return [ordered]@{ payload = $null; reason = 'not a 0x181a service data advertisement' }
        }
    } elseif ($total -eq ($Script:PvvxPayloadLength + 4)) {
        $offset = 4
        if ($AllBytes[0] -ne $Script:PvvxAdSizeValue -or $AllBytes[1] -ne $Script:PvvxAdTypeServiceData -or $AllBytes[2] -ne $Script:PvvxUuidLowByte -or $AllBytes[3] -ne $Script:PvvxUuidHighByte) {
            return [ordered]@{ payload = $null; reason = 'not a 0x181a service data advertisement' }
        }
    } else {
        return [ordered]@{ payload = $null; reason = "expected 15, 18 or 19 bytes, got $total" }
    }
    $payloadBytes = New-Object byte[] $Script:PvvxPayloadLength
    [Array]::Copy($AllBytes, $offset, $payloadBytes, 0, $Script:PvvxPayloadLength)
    return [ordered]@{ payload = $payloadBytes; reason = '' }
}

function ConvertTo-PvvxMacText {
    <#
    What it does:
      Writes the 6 MAC bytes as text.
    Inputs:
      MacBytes [byte[]] - 6 bytes as they appear in the advertisement (least significant first).
    Outputs:
      [string] such as 'A4:C1:38:00:00:01' (reversed to the usual reading order).
    Units:
      none.
    Why reversed:
      The README says the MAC is stored "[0] - lo, .. [6] - hi", so the first byte on the wire
      is the last pair of the printed address.
    #>
    param([Parameter(Mandatory = $true)][byte[]]$MacBytes)
    $pairs = @()
    for ($index = $MacBytes.Count - 1; $index -ge 0; $index--) {
        $pairs += ('{0:X2}' -f $MacBytes[$index])
    }
    return ($pairs -join ':')
}

function ConvertTo-PvvxSignedInt16 {
    <#
    What it does:
      Reads two bytes as a little-endian signed 16-bit integer.
    Inputs:
      LowByte [int], HighByte [int].
    Outputs:
      [int] -32768..32767.
    Units:
      raw counts.
    Why:
      README: temperature is int16, little-endian. Values with the top bit set are negative
      (two's complement), so -5.25 C is -525 = 0xFDF3 = bytes F3 FD.
    #>
    param([int]$LowByte, [int]$HighByte)
    $unsigned = ($HighByte * 256) + $LowByte
    if ($unsigned -ge 32768) { return ($unsigned - 65536) }
    return $unsigned
}

function New-PvvxUnknownReading {
    <#
    What it does:
      Builds the reading used on every failure: celsius $null and a reason.
    Inputs:
      Room [string], Sensor [string], Reason [string], ObservedUtc, Kind [string].
    Outputs:
      One New-HouseReading hashtable.
    Units:
      none.
    #>
    param(
        [string]$Room = '',
        [string]$Sensor = 'ble',
        [Parameter(Mandatory = $true)][string]$Reason,
        $ObservedUtc = $null,
        [string]$Kind = 'live'
    )
    $roomText = $Room
    if ([string]::IsNullOrWhiteSpace($roomText)) { $roomText = '--' }
    return New-HouseReading -Room $roomText -Sensor $Sensor -Quantity 'air' -Celsius $null `
        -Reason $Reason -Label 'M' -Source $Script:PvvxSourceText -Kind $Kind -ObservedUtc $ObservedUtc
}

function Build-PvvxBleReadings {
    <#
    What it does:
      Pure. Decodes one custom-format advertisement into one air temperature reading.
    Inputs:
      ServiceDataHex [string] - hex of the 15-byte payload, or of the 18- or 19-byte form with
                                framing (see Get-PvvxPayload).
      ObservedUtc [DateTime]  - when this machine received the advertisement.
      RoomMap [hashtable]     - MAC text ('A4:C1:38:00:00:01', any case) -> room name. A MAC that
                                is not in the map has no room, so no value is given
                                (reason 'room not set for <mac>').
      Kind [string]           - 'live' (default) or 'fixture'.
    Outputs:
      Array with one New-HouseReading: label M, quantity air, sensor = the MAC text, bound
      $null with reason 'sensor revision unknown; measure side by side', step 0.01 C.
      Failures: celsius $null with the reason ('hex text not valid', 'expected 15, 18 or 19
      bytes, got N', 'not a 0x181a service data advertisement', 'room not set for <mac>').
    Units:
      degrees Celsius.
    #>
    param(
        [string]$ServiceDataHex = '',
        $ObservedUtc = $null,
        [hashtable]$RoomMap = $null,
        [ValidateSet('live', 'fixture')][string]$Kind = 'live'
    )

    $allBytes = ConvertFrom-PvvxHexText -Text $ServiceDataHex
    if ($null -eq $allBytes) {
        return @(New-PvvxUnknownReading -Reason 'hex text not valid' -ObservedUtc $ObservedUtc -Kind $Kind)
    }
    $framing = Get-PvvxPayload -AllBytes $allBytes
    if ($null -eq $framing.payload) {
        return @(New-PvvxUnknownReading -Reason $framing.reason -ObservedUtc $ObservedUtc -Kind $Kind)
    }
    $payload = $framing.payload

    # Payload layout (README): [0..5] MAC, [6..7] temperature, [8..9] humidity, [10..11]
    # battery mV, [12] battery level, [13] counter, [14] flags. Only the MAC and temperature are
    # used here.
    $macBytes = New-Object byte[] 6
    [Array]::Copy($payload, 0, $macBytes, 0, 6)
    $macText = ConvertTo-PvvxMacText -MacBytes $macBytes

    $roomName = ''
    if ($null -ne $RoomMap) {
        foreach ($mapKey in $RoomMap.Keys) {
            if (([string]$mapKey).ToUpperInvariant() -eq $macText) { $roomName = [string]$RoomMap[$mapKey] }
        }
    }
    if ([string]::IsNullOrWhiteSpace($roomName)) {
        return @(New-PvvxUnknownReading -Sensor $macText -Reason "room not set for $macText" -ObservedUtc $ObservedUtc -Kind $Kind)
    }

    $rawTemperature = ConvertTo-PvvxSignedInt16 -LowByte $payload[6] -HighByte $payload[7]
    $celsius = $rawTemperature * $Script:PvvxTemperatureScaleC

    return @(New-HouseReading -Room $roomName -Sensor $macText -Quantity 'air' -Celsius $celsius `
        -UncertaintyC $null -UncertaintyReason $Script:PvvxBoundUnknownReason -Label 'M' `
        -Source $Script:PvvxSourceText -Kind $Kind -ObservedUtc $ObservedUtc `
        -StepC $Script:PvvxTemperatureScaleC)
}

function Read-PvvxBleSource {
    <#
    What it does:
      Live read. Not wired: returns one reading with celsius $null and the reason. It never
      throws and never returns an earlier value.
    Inputs:
      none.
    Outputs:
      Array with one reading (celsius $null, reason 'live bluetooth listener not wired yet
      (optional kit)').
    Units:
      none.
    #>
    try {
        return @(New-PvvxUnknownReading -Reason 'live bluetooth listener not wired yet (optional kit)')
    } catch {
        return @()
    }
}
