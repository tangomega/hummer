# 01-fraction-clock/SntpClient.ps1
# Read-only RFC 4330 / RFC 5905 SNTP probe and upward refid chain climb.
# Works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux) via .NET UDP.
# Never modifies system time, calls w32tm /resync, or alters OS settings.
# Strictly 7-bit ASCII.

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoShell.ps1')
}

$Script:SntpEpochUtc = New-Object DateTime(1900, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
$Script:SntpMaxQueriesHardLimit = 6
$Script:SntpMinIntervalHardSeconds = 4.0
$Script:SntpDefaultServers = @('time.windows.com', 'pool.ntp.org', 'time.nist.gov')
$Script:SntpLastQueryByEndpoint = @{}
$Script:SntpBlockedEndpoints = @{}

function Get-SntpDefaultServers {
    <# Returns the default SNTP server hostnames in probe order. #>
    return @($Script:SntpDefaultServers)
}

function Reset-SntpRateLimitState {
    <# Clears process-wide SNTP endpoint timestamps and KoD backoff state. #>
    $Script:SntpLastQueryByEndpoint = @{}
    $Script:SntpBlockedEndpoints = @{}
}

function ConvertTo-NtpTimestampParts {
    <# Converts a UTC DateTime into exact 32-bit integer seconds and 32-bit fraction since 1900-01-01. #>
    param([Parameter(Mandatory = $true)][DateTime]$UtcTime)
    $utc = $UtcTime.ToUniversalTime()
    $elapsedTicks = ($utc - $Script:SntpEpochUtc).Ticks
    if ($elapsedTicks -lt 0) {
        throw 'UTC time predates NTP epoch 1900-01-01T00:00:00Z.'
    }
    $secInt64 = [int64][Math]::Floor($elapsedTicks / 10000000L)
    if ($secInt64 -gt 4294967295L) {
        throw 'UTC time exceeds 32-bit NTP era 0 range.'
    }
    $remTicks = $elapsedTicks - ($secInt64 * 10000000L)
    $fracInt64 = [int64][Math]::Round(($remTicks * 4294967296.0) / 10000000.0)
    if ($fracInt64 -ge 4294967296L) {
        $secInt64 += 1L
        $fracInt64 = 0L
    }
    return [ordered]@{
        seconds  = [uint32]$secInt64
        fraction = [uint32]$fracInt64
    }
}

function ConvertTo-NtpTimestampBytes {
    <# Encodes a UTC DateTime as an 8-byte big-endian RFC 5905 NTP timestamp. #>
    param([Parameter(Mandatory = $true)][DateTime]$UtcTime)
    $parts = ConvertTo-NtpTimestampParts -UtcTime $UtcTime
    $sec = [uint32]$parts.seconds
    $frac = [uint32]$parts.fraction
    $bytes = New-Object byte[] 8
    $bytes[0] = [byte](($sec -shr 24) -band 0xFF)
    $bytes[1] = [byte](($sec -shr 16) -band 0xFF)
    $bytes[2] = [byte](($sec -shr 8) -band 0xFF)
    $bytes[3] = [byte]($sec -band 0xFF)
    $bytes[4] = [byte](($frac -shr 24) -band 0xFF)
    $bytes[5] = [byte](($frac -shr 16) -band 0xFF)
    $bytes[6] = [byte](($frac -shr 8) -band 0xFF)
    $bytes[7] = [byte]($frac -band 0xFF)
    return $bytes
}

function ConvertFrom-NtpTimestampBytes {
    <# Decodes an 8-byte big-endian NTP timestamp from Bytes starting at Offset. #>
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][int]$Offset
    )
    if ($null -eq $Bytes -or ($Offset + 8) -gt $Bytes.Length) {
        throw 'Byte buffer too short for 64-bit NTP timestamp.'
    }
    [uint32]$sec = (([uint32]$Bytes[$Offset]) -shl 24) -bor
                   (([uint32]$Bytes[$Offset + 1]) -shl 16) -bor
                   (([uint32]$Bytes[$Offset + 2]) -shl 8) -bor
                   ([uint32]$Bytes[$Offset + 3])
    [uint32]$frac = (([uint32]$Bytes[$Offset + 4]) -shl 24) -bor
                    (([uint32]$Bytes[$Offset + 5]) -shl 16) -bor
                    (([uint32]$Bytes[$Offset + 6]) -shl 8) -bor
                    ([uint32]$Bytes[$Offset + 7])
    $isZero = ($sec -eq 0 -and $frac -eq 0)
    $utc = $null
    if (-not $isZero) {
        $ticks = ([int64]$sec * 10000000L) + [int64][Math]::Round(([double]$frac * 10000000.0) / 4294967296.0)
        $utc = $Script:SntpEpochUtc.AddTicks($ticks)
    }
    return [ordered]@{
        seconds  = $sec
        fraction = $frac
        isZero   = $isZero
        utc      = $utc
    }
}

function Get-NtpTimestampDiffSeconds {
    <# Computes signed (A - B) seconds from two decoded NTP timestamp structures. #>
    param(
        [Parameter(Mandatory = $true)]$A,
        [Parameter(Mandatory = $true)]$B
    )
    $secDiff = [double]([int64]$A.seconds - [int64]$B.seconds)
    $fracDiff = ([double]$A.fraction - [double]$B.fraction) / 4294967296.0
    return ($secDiff + $fracDiff)
}

function ConvertTo-NtpShortBytes {
    <# Encodes seconds into a 4-byte big-endian 16.16 fixed-point NTP short value. #>
    param(
        [Parameter(Mandatory = $true)][double]$Seconds,
        [switch]$Unsigned
    )
    $scaled = [int64][Math]::Round($Seconds * 65536.0)
    if ($Unsigned) {
        if ($scaled -lt 0) { $scaled = 0L }
        if ($scaled -gt 4294967295L) { $scaled = 4294967295L }
        [uint32]$u = [uint32]$scaled
    } else {
        if ($scaled -lt -2147483648L) { $scaled = -2147483648L }
        if ($scaled -gt 2147483647L) { $scaled = 2147483647L }
        [uint32]$u = [System.BitConverter]::ToUInt32([System.BitConverter]::GetBytes([int32]$scaled), 0)
    }
    $bytes = New-Object byte[] 4
    $bytes[0] = [byte](($u -shr 24) -band 0xFF)
    $bytes[1] = [byte](($u -shr 16) -band 0xFF)
    $bytes[2] = [byte](($u -shr 8) -band 0xFF)
    $bytes[3] = [byte]($u -band 0xFF)
    return $bytes
}

function ConvertFrom-NtpShortSigned {
    <# Decodes a 4-byte signed 16.16 NTP short (Root Delay) into seconds. #>
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][int]$Offset
    )
    if ($null -eq $Bytes -or ($Offset + 4) -gt $Bytes.Length) {
        throw 'Byte buffer too short for NTP short field.'
    }
    [uint32]$u = (([uint32]$Bytes[$Offset]) -shl 24) -bor
                 (([uint32]$Bytes[$Offset + 1]) -shl 16) -bor
                 (([uint32]$Bytes[$Offset + 2]) -shl 8) -bor
                 ([uint32]$Bytes[$Offset + 3])
    [int32]$signed = [System.BitConverter]::ToInt32([System.BitConverter]::GetBytes($u), 0)
    return ([double]$signed / 65536.0)
}

function ConvertFrom-NtpShortUnsigned {
    <# Decodes a 4-byte unsigned 16.16 NTP short (Root Dispersion) into seconds. #>
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [Parameter(Mandatory = $true)][int]$Offset
    )
    if ($null -eq $Bytes -or ($Offset + 4) -gt $Bytes.Length) {
        throw 'Byte buffer too short for NTP short field.'
    }
    [uint32]$u = (([uint32]$Bytes[$Offset]) -shl 24) -bor
                 (([uint32]$Bytes[$Offset + 1]) -shl 16) -bor
                 (([uint32]$Bytes[$Offset + 2]) -shl 8) -bor
                 ([uint32]$Bytes[$Offset + 3])
    return ([double]$u / 65536.0)
}

function New-SntpRequestPacket {
    <# Builds a 48-byte RFC 4330 SNTPv4 client request packet (LI=0, VN=4, Mode=3). #>
    param([Parameter(Mandatory = $true)][DateTime]$TransmitUtc)
    $pkt = New-Object byte[] 48
    $pkt[0] = 0x23
    $t1Bytes = ConvertTo-NtpTimestampBytes -UtcTime $TransmitUtc
    [Array]::Copy($t1Bytes, 0, $pkt, 40, 8)
    return $pkt
}

function Format-SntpLeapIndicator {
    <# Formats the 2-bit NTP leap indicator code into a human-readable S label. #>
    param([int]$LeapCode)
    switch ($LeapCode) {
        0 { return '0 (no warning)' }
        1 { return '1 (last minute has 61 s)' }
        2 { return '2 (last minute has 59 s)' }
        3 { return '3 (alarm, clock not synchronized)' }
        default { return "$LeapCode (unknown)" }
    }
}

function Decode-SntpRefIdAscii {
    <# Decodes a 4-byte NTP Reference ID into printable 7-bit ASCII (stripping trailing NULs). #>
    param([Parameter(Mandatory = $true)][byte[]]$RefBytes)
    $chars = New-Object System.Collections.Generic.List[char]
    foreach ($b in $RefBytes) {
        if ($b -eq 0) { break }
        if ($b -ge 32 -and $b -le 126) {
            $chars.Add([char]$b)
        } else {
            $chars.Add([char]'?')
        }
    }
    if ($chars.Count -eq 0) { return 'UNSPEC' }
    return (-join $chars.ToArray()).Trim()
}

function Test-SntpPublicIpv4 {
    <# Classifies an IPv4 address as public or private/reserved/non-routable. #>
    param([string]$Address)
    if ([string]::IsNullOrWhiteSpace($Address)) {
        return [ordered]@{ isPublic = $false; category = 'empty' }
    }
    $ipObj = $null
    if (-not [System.Net.IPAddress]::TryParse($Address.Trim(), [ref]$ipObj)) {
        return [ordered]@{ isPublic = $false; category = 'invalid' }
    }
    if ($ipObj.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) {
        return [ordered]@{ isPublic = $false; category = 'not-ipv4' }
    }
    $b = $ipObj.GetAddressBytes()
    $o0 = [int]$b[0]
    $o1 = [int]$b[1]
    $o2 = [int]$b[2]

    if ($o0 -eq 0) { return [ordered]@{ isPublic = $false; category = 'unspecified' } }
    if ($o0 -eq 10) { return [ordered]@{ isPublic = $false; category = 'rfc1918' } }
    if ($o0 -eq 100 -and $o1 -ge 64 -and $o1 -le 127) { return [ordered]@{ isPublic = $false; category = 'cgnat' } }
    if ($o0 -eq 127) { return [ordered]@{ isPublic = $false; category = 'loopback' } }
    if ($o0 -eq 169 -and $o1 -eq 254) { return [ordered]@{ isPublic = $false; category = 'link-local' } }
    if ($o0 -eq 172 -and $o1 -ge 16 -and $o1 -le 31) { return [ordered]@{ isPublic = $false; category = 'rfc1918' } }
    if ($o0 -eq 192 -and $o1 -eq 0 -and $o2 -eq 0) { return [ordered]@{ isPublic = $false; category = 'ietf-protocol' } }
    if ($o0 -eq 192 -and $o1 -eq 0 -and $o2 -eq 2) { return [ordered]@{ isPublic = $false; category = 'documentation' } }
    if ($o0 -eq 192 -and $o1 -eq 168) { return [ordered]@{ isPublic = $false; category = 'rfc1918' } }
    if ($o0 -eq 198 -and ($o1 -eq 18 -or $o1 -eq 19)) { return [ordered]@{ isPublic = $false; category = 'benchmark' } }
    if ($o0 -eq 198 -and $o1 -eq 51 -and $o2 -eq 100) { return [ordered]@{ isPublic = $false; category = 'documentation' } }
    if ($o0 -eq 203 -and $o1 -eq 0 -and $o2 -eq 113) { return [ordered]@{ isPublic = $false; category = 'documentation' } }
    if ($o0 -ge 224 -and $o0 -le 239) { return [ordered]@{ isPublic = $false; category = 'multicast' } }
    if ($o0 -ge 240) { return [ordered]@{ isPublic = $false; category = 'reserved' } }

    return [ordered]@{ isPublic = $true; category = 'public' }
}

function Parse-SntpResponsePacket {
    <# Validates and decodes an RFC 4330 SNTP response packet into offset, delay, bounds, and server fields. #>
    param(
        [Parameter(Mandatory = $true)][byte[]]$Bytes,
        [byte[]]$ExpectedOriginBytes = $null,
        [Parameter(Mandatory = $true)][DateTime]$T1Utc,
        [Parameter(Mandatory = $true)][DateTime]$T4Utc,
        [int64]$StopwatchFrequencyHz = 0
    )
    $t4Obs = $T4Utc.ToUniversalTime()
    $base = [ordered]@{
        status           = 'invalid'
        reason           = 'invalid response'
        leapCode         = $null
        leapText         = $null
        version          = $null
        mode             = $null
        stratum          = $null
        poll             = $null
        precision        = $null
        rootDelayMs      = $null
        rootDispersionMs = $null
        refId            = $null
        refIdKind        = $null
        isKod            = $false
        kissCode         = $null
        offsetMs         = $null
        delayMs          = $null
        delayQuantumMs   = $null
        uncToServerMs    = $null
        uncToUtcMs       = $null
        observedAtUtc    = $t4Obs
    }

    if ($null -eq $Bytes -or $Bytes.Length -lt 48) {
        $len = if ($null -eq $Bytes) { 0 } else { $Bytes.Length }
        $base.reason = "packet shorter than 48 bytes ($len)"
        return $base
    }

    $b0 = [int]$Bytes[0]
    $li = ($b0 -shr 6) -band 0x3
    $vn = ($b0 -shr 3) -band 0x7
    $mode = $b0 -band 0x7
    $stratum = [int]$Bytes[1]
    $pollRaw = [int]$Bytes[2]
    $poll = if ($pollRaw -ge 128) { $pollRaw - 256 } else { $pollRaw }
    $precRaw = [int]$Bytes[3]
    $precision = if ($precRaw -ge 128) { $precRaw - 256 } else { $precRaw }

    $base.leapCode = $li
    $base.leapText = Format-SntpLeapIndicator -LeapCode $li
    $base.version = $vn
    $base.mode = $mode
    $base.poll = $poll
    $base.precision = $precision

    if ($vn -lt 3 -or $vn -gt 4) {
        $base.reason = "unsupported ntp version $vn"
        return $base
    }
    if ($mode -ne 4) {
        $base.reason = "unexpected ntp mode $mode"
        return $base
    }

    $rootDelaySec = ConvertFrom-NtpShortSigned -Bytes $Bytes -Offset 4
    $rootDispSec = ConvertFrom-NtpShortUnsigned -Bytes $Bytes -Offset 8
    $refBytes = New-Object byte[] 4
    [Array]::Copy($Bytes, 12, $refBytes, 0, 4)

    if ($stratum -eq 0) {
        $kiss = Decode-SntpRefIdAscii -RefBytes $refBytes
        $base.status = 'kod'
        $base.isKod = $true
        $base.kissCode = $kiss
        $base.refId = $kiss
        $base.refIdKind = 'kod'
        $base.stratum = $null
        $base.reason = "kiss-o-death ($kiss)"
        return $base
    }

    if ($stratum -eq 1) {
        $base.stratum = 1
        $base.refId = Decode-SntpRefIdAscii -RefBytes $refBytes
        $base.refIdKind = 'primary-ascii'
    } elseif ($stratum -ge 2 -and $stratum -le 15) {
        $base.stratum = $stratum
        $base.refId = "$($refBytes[0]).$($refBytes[1]).$($refBytes[2]).$($refBytes[3])"
        $base.refIdKind = 'ipv4'
    } else {
        $base.stratum = $null
        $base.refId = "$($refBytes[0]).$($refBytes[1]).$($refBytes[2]).$($refBytes[3])"
        $base.refIdKind = 'unsynchronized'
    }

    if ($null -ne $ExpectedOriginBytes -and $ExpectedOriginBytes.Length -eq 8) {
        for ($i = 0; $i -lt 8; $i++) {
            if ($Bytes[24 + $i] -ne $ExpectedOriginBytes[$i]) {
                $base.status = 'invalid'
                $base.reason = 'origin timestamp mismatch'
                return $base
            }
        }
    }

    if ($li -eq 3) {
        $base.status = 'unsynchronized'
        $base.reason = 'server unsynchronized (leap indicator 3)'
        return $base
    }
    if ($stratum -ge 16) {
        $base.status = 'unsynchronized'
        $base.reason = "server unsynchronized (stratum $stratum)"
        return $base
    }

    $t2 = ConvertFrom-NtpTimestampBytes -Bytes $Bytes -Offset 32
    $t3 = ConvertFrom-NtpTimestampBytes -Bytes $Bytes -Offset 40
    if ($t2.isZero -or $t3.isZero) {
        $base.status = 'invalid'
        $base.reason = 'server timestamp is zero'
        return $base
    }

    $t1 = ConvertTo-NtpTimestampParts -UtcTime $T1Utc
    $t4 = ConvertTo-NtpTimestampParts -UtcTime $T4Utc

    $t4MinusT1 = Get-NtpTimestampDiffSeconds -A $t4 -B $t1
    $t3MinusT2 = Get-NtpTimestampDiffSeconds -A $t3 -B $t2
    $delaySec = [Math]::Max(0.0, $t4MinusT1 - $t3MinusT2)

    $t2MinusT1 = Get-NtpTimestampDiffSeconds -A $t2 -B $t1
    $t3MinusT4 = Get-NtpTimestampDiffSeconds -A $t3 -B $t4
    $offsetSec = ($t2MinusT1 + $t3MinusT4) / 2.0

    $delayMs = $delaySec * 1000.0
    $offsetMs = $offsetSec * 1000.0
    $rootDelayMs = $rootDelaySec * 1000.0
    $rootDispMs = $rootDispSec * 1000.0

    $swFreq = if ($StopwatchFrequencyHz -gt 0) { [double]$StopwatchFrequencyHz } else { [double][System.Diagnostics.Stopwatch]::Frequency }
    if ($swFreq -le 0.0) { $swFreq = 10000000.0 }
    $serverPrecMs = [Math]::Pow(2.0, [double]$precision) * 1000.0
    $delayQuantumMs = (1000.0 / $swFreq) + $serverPrecMs

    $uncToServerMs = $delayMs / 2.0
    $uncToUtcMs = $uncToServerMs + ([Math]::Abs($rootDelayMs) / 2.0) + $rootDispMs

    $base.status = 'ok'
    $base.reason = ''
    $base.rootDelayMs = $rootDelayMs
    $base.rootDispersionMs = $rootDispMs
    $base.offsetMs = $offsetMs
    $base.delayMs = $delayMs
    $base.delayQuantumMs = $delayQuantumMs
    $base.uncToServerMs = $uncToServerMs
    $base.uncToUtcMs = $uncToUtcMs
    return $base
}

function Build-SntpProbeReadings {
    <# Converts one SNTP probe result into M/C/S tangoSHELL readings with explicit uncertainties. #>
    param([Parameter(Mandatory = $true)]$ProbeResult)
    $pm = [string][char]0x00B1
    $kToServer = "$pm to server"
    $kToUtc = "$pm to UTC"
    $obs = if ($null -ne $ProbeResult.observedAtUtc) { ([DateTime]$ProbeResult.observedAtUtc).ToUniversalTime() } else { [DateTime]::UtcNow }
    $srcHost = if ($ProbeResult.ip) { "sntp:$($ProbeResult.host) ($($ProbeResult.ip):$($ProbeResult.port))" } else { "sntp:$($ProbeResult.host)" }
    $readings = New-Object System.Collections.Generic.List[object]

    $status = [string]$ProbeResult.status
    $reason = if ([string]::IsNullOrWhiteSpace([string]$ProbeResult.reason)) { 'probe unavailable' } else { [string]$ProbeResult.reason }
    $shortQuantumMs = 1000.0 / 65536.0

    if ($status -eq 'ok') {
        $delayQuant = if ($null -ne $ProbeResult.delayQuantumMs -and [double]$ProbeResult.delayQuantumMs -gt 0.0) {
            [double]$ProbeResult.delayQuantumMs
        } else {
            $shortQuantumMs
        }
        $serverPrecFloor = [Math]::Max([double]$ProbeResult.uncToServerMs, $delayQuant / 2.0)
        $utcPrecFloor = [Math]::Max([double]$ProbeResult.uncToUtcMs, [Math]::Max($delayQuant / 2.0, $shortQuantumMs))

        $readings.Add((New-TangoReading `
            -Key 'offset' `
            -Value ([double]$ProbeResult.offsetMs) `
            -Unit 'ms' `
            -Uncertainty $utcPrecFloor `
            -Provenance 'M' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10 `
            -Note 'vs UTC'))

        $toServerStr = Format-TangoPrecisionValue -Value ([double]$ProbeResult.uncToServerMs) -Uncertainty $serverPrecFloor
        $readings.Add((New-TangoReading `
            -Key $kToServer `
            -Value $toServerStr `
            -Unit 'ms' `
            -Provenance 'C' `
            -Inputs @('round_trip_delay') `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10 `
            -Note 'delay/2'))

        $toUtcStr = Format-TangoPrecisionValue -Value ([double]$ProbeResult.uncToUtcMs) -Uncertainty $utcPrecFloor
        $readings.Add((New-TangoReading `
            -Key $kToUtc `
            -Value $toUtcStr `
            -Unit 'ms' `
            -Provenance 'C' `
            -Inputs @('round_trip_delay', 'root_delay', 'root_dispersion') `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10 `
            -Note 'delay/2 + rootDelay/2 + rootDispersion'))

        $readings.Add((New-TangoReading `
            -Key 'round-trip delay' `
            -Value ([double]$ProbeResult.delayMs) `
            -Unit 'ms' `
            -Uncertainty $delayQuant `
            -Provenance 'M' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10))

        $readings.Add((New-TangoReading `
            -Key 'stratum' `
            -Value ([int64]$ProbeResult.stratum) `
            -Provenance 'S' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10))

        $readings.Add((New-TangoReading `
            -Key 'refid' `
            -Value ([string]$ProbeResult.refId) `
            -Provenance 'S' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10))

        $readings.Add((New-TangoReading `
            -Key 'root delay' `
            -Value ([double]$ProbeResult.rootDelayMs) `
            -Unit 'ms' `
            -Uncertainty $shortQuantumMs `
            -Provenance 'S' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10))

        $readings.Add((New-TangoReading `
            -Key 'root dispersion' `
            -Value ([double]$ProbeResult.rootDispersionMs) `
            -Unit 'ms' `
            -Uncertainty $shortQuantumMs `
            -Provenance 'S' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10))

        $readings.Add((New-TangoReading `
            -Key 'leap indicator' `
            -Value ([string]$ProbeResult.leapText) `
            -Provenance 'S' `
            -Source $srcHost `
            -ObservedAtUtc $obs `
            -ValiditySeconds 10))

        return $readings.ToArray()
    }

    $readings.Add((New-TangoReading -Key 'offset' -Value $null -Provenance 'M' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
    $readings.Add((New-TangoReading -Key $kToServer -Value $null -Provenance 'C' -Inputs @('round_trip_delay') -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
    $readings.Add((New-TangoReading -Key $kToUtc -Value $null -Provenance 'C' -Inputs @('round_trip_delay', 'root_delay', 'root_dispersion') -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
    $readings.Add((New-TangoReading -Key 'round-trip delay' -Value $null -Provenance 'M' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))

    if ($status -eq 'kod' -or $status -eq 'unsynchronized') {
        if ($null -ne $ProbeResult.stratum) {
            $readings.Add((New-TangoReading -Key 'stratum' -Value ([int64]$ProbeResult.stratum) -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -ValiditySeconds 10))
        } else {
            $strReason = if ($status -eq 'kod') { "stratum 0 (kiss-o-death $($ProbeResult.kissCode))" } else { $reason }
            $readings.Add((New-TangoReading -Key 'stratum' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $strReason))
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$ProbeResult.refId)) {
            $readings.Add((New-TangoReading -Key 'refid' -Value ([string]$ProbeResult.refId) -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -ValiditySeconds 10))
        } else {
            $readings.Add((New-TangoReading -Key 'refid' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        }

        $readings.Add((New-TangoReading -Key 'root delay' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        $readings.Add((New-TangoReading -Key 'root dispersion' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))

        if (-not [string]::IsNullOrWhiteSpace([string]$ProbeResult.leapText)) {
            $readings.Add((New-TangoReading -Key 'leap indicator' -Value ([string]$ProbeResult.leapText) -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -ValiditySeconds 10))
        } else {
            $readings.Add((New-TangoReading -Key 'leap indicator' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        }
    } else {
        $readings.Add((New-TangoReading -Key 'stratum' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        $readings.Add((New-TangoReading -Key 'refid' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        $readings.Add((New-TangoReading -Key 'root delay' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        $readings.Add((New-TangoReading -Key 'root dispersion' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
        $readings.Add((New-TangoReading -Key 'leap indicator' -Value $null -Provenance 'S' -Source $srcHost -ObservedAtUtc $obs -Reason $reason))
    }

    return $readings.ToArray()
}

function New-SntpQueryBudget {
    <# Creates a run-scoped SNTP budget enforcing <= 6 queries, 1 per server, and >= 4 s spacing. #>
    param(
        [int]$MaxQueries = 6,
        [double]$MinIntervalSeconds = 4.0,
        [hashtable]$RateState = $null,
        [hashtable]$BlockedState = $null,
        [scriptblock]$ClockUtc = $null,
        $ElapsedMsOverride = $null
    )
    if ($MaxQueries -lt 1 -or $MaxQueries -gt $Script:SntpMaxQueriesHardLimit) {
        throw (New-TangoUsageException `
            -Why "MaxQueries ($MaxQueries) must be between 1 and $Script:SntpMaxQueriesHardLimit." `
            -Try "pass -MaxQueries between 1 and $Script:SntpMaxQueriesHardLimit")
    }
    if ($MinIntervalSeconds -lt $Script:SntpMinIntervalHardSeconds) {
        throw (New-TangoUsageException `
            -Why "MinIntervalSeconds ($MinIntervalSeconds) must be at least $Script:SntpMinIntervalHardSeconds s." `
            -Try "pass -MinIntervalSeconds >= $Script:SntpMinIntervalHardSeconds")
    }
    $effRate = if ($null -ne $RateState) { $RateState } else { $Script:SntpLastQueryByEndpoint }
    $effBlocked = if ($null -ne $BlockedState) { $BlockedState } else { $Script:SntpBlockedEndpoints }
    $effClock = if ($null -ne $ClockUtc) { $ClockUtc } else { { [DateTime]::UtcNow } }

    return [ordered]@{
        maxQueries         = $MaxQueries
        minIntervalSeconds = $MinIntervalSeconds
        queriesUsed        = 0
        queriedHosts       = @{}
        queriedEndpoints   = @{}
        rateState          = $effRate
        blockedState       = $effBlocked
        clockUtc           = $effClock
        elapsedMsOverride  = $ElapsedMsOverride
    }
}

function Resolve-SntpHostAddress {
    <# Resolves a hostname or IP literal to an IPAddress (preferring IPv4). #>
    param([Parameter(Mandatory = $true)][string]$HostName)
    $parsed = $null
    if ([System.Net.IPAddress]::TryParse($HostName.Trim(), [ref]$parsed)) {
        return $parsed
    }
    $addrs = [System.Net.Dns]::GetHostAddresses($HostName.Trim())
    if ($null -eq $addrs -or $addrs.Count -eq 0) {
        return $null
    }
    foreach ($a in $addrs) {
        if ($a.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork) {
            return $a
        }
    }
    return $addrs[0]
}

function New-SntpSkippedResult {
    <# Creates a standardized non-probed SNTP result object with -- readings and reason. #>
    param(
        [string]$HostName,
        [string]$IpAddress = '',
        [int]$Port = 123,
        [string]$Status = 'skipped',
        [Parameter(Mandatory = $true)][string]$Reason,
        [DateTime]$ObservedAtUtc = [DateTime]::UtcNow
    )
    $res = [ordered]@{
        host             = $HostName
        ip               = $IpAddress
        port             = $Port
        status           = $Status
        reason           = $Reason
        leapCode         = $null
        leapText         = $null
        stratum          = $null
        refId            = $null
        refIdKind        = $null
        isKod            = $false
        kissCode         = $null
        precision        = $null
        rootDelayMs      = $null
        rootDispersionMs = $null
        offsetMs         = $null
        delayMs          = $null
        delayQuantumMs   = $null
        uncToServerMs    = $null
        uncToUtcMs       = $null
        observedAtUtc    = $ObservedAtUtc.ToUniversalTime()
        readings         = @()
    }
    $res.readings = Build-SntpProbeReadings -ProbeResult $res
    return $res
}

function Invoke-SntpProbe {
    <# Sends at most one RFC 4330 SNTP UDP query within the shared budget and rate limits. #>
    param(
        [Parameter(Mandatory = $true)][string]$HostName,
        [int]$Port = 123,
        [int]$TimeoutMs = 2000,
        $Budget = $null
    )
    if ($Port -lt 1 -or $Port -gt 65535) {
        throw (New-TangoUsageException -Why "Port ($Port) must be between 1 and 65535." -Try 'use port 123')
    }
    if ($null -eq $Budget) {
        $Budget = New-SntpQueryBudget
    }
    $nowUtc = (& $Budget.clockUtc).ToUniversalTime()
    $hostKey = $HostName.Trim().ToLowerInvariant() + ":$Port"

    if ($Budget.queriedHosts.ContainsKey($hostKey)) {
        return New-SntpSkippedResult -HostName $HostName -Port $Port -Status 'skipped' -Reason 'already queried this run' -ObservedAtUtc $nowUtc
    }
    if ($Budget.queriesUsed -ge $Budget.maxQueries) {
        return New-SntpSkippedResult -HostName $HostName -Port $Port -Status 'skipped' -Reason "query budget reached ($($Budget.maxQueries) of $($Budget.maxQueries))" -ObservedAtUtc $nowUtc
    }

    $targetIp = $null
    try {
        $targetIp = Resolve-SntpHostAddress -HostName $HostName
    } catch {
        $Budget.queriedHosts[$hostKey] = $true
        return New-SntpSkippedResult -HostName $HostName -Port $Port -Status 'error' -Reason "dns resolution failed ($($_.Exception.Message))" -ObservedAtUtc $nowUtc
    }
    if ($null -eq $targetIp) {
        $Budget.queriedHosts[$hostKey] = $true
        return New-SntpSkippedResult -HostName $HostName -Port $Port -Status 'error' -Reason 'dns returned no addresses' -ObservedAtUtc $nowUtc
    }

    $ipStr = $targetIp.ToString()
    $epKey = "${ipStr}:$Port"

    if ($Budget.queriedEndpoints.ContainsKey($epKey)) {
        $Budget.queriedHosts[$hostKey] = $true
        return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'skipped' -Reason 'already queried this run' -ObservedAtUtc $nowUtc
    }
    if ($Budget.blockedState.ContainsKey($epKey)) {
        $kiss = [string]$Budget.blockedState[$epKey]
        $Budget.queriedHosts[$hostKey] = $true
        return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'skipped' -Reason "backed off after kiss-o-death ($kiss)" -ObservedAtUtc $nowUtc
    }
    if ($Budget.rateState.ContainsKey($epKey)) {
        $lastAt = ([DateTime]$Budget.rateState[$epKey]).ToUniversalTime()
        $elapsedSec = ($nowUtc - $lastAt).TotalSeconds
        if ($elapsedSec -lt $Budget.minIntervalSeconds) {
            return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'skipped' -Reason "$($Budget.minIntervalSeconds)-second minimum interval not elapsed" -ObservedAtUtc $nowUtc
        }
    }

    $Budget.queriedHosts[$hostKey] = $true
    $Budget.queriedEndpoints[$epKey] = $true
    $Budget.rateState[$epKey] = $nowUtc
    $Budget.queriesUsed++

    $udp = $null
    try {
        $udp = New-Object System.Net.Sockets.UdpClient($targetIp.AddressFamily)
        $udp.Client.SendTimeout = $TimeoutMs
        $udp.Client.ReceiveTimeout = $TimeoutMs
        $remoteEp = New-Object System.Net.IPEndPoint($targetIp, $Port)

        $t1Utc = (& $Budget.clockUtc).ToUniversalTime()
        $reqBytes = New-SntpRequestPacket -TransmitUtc $t1Utc
        $expectedOrigin = New-Object byte[] 8
        [Array]::Copy($reqBytes, 40, $expectedOrigin, 0, 8)

        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        [void]$udp.Send($reqBytes, $reqBytes.Length, $remoteEp)

        $anyAddr = if ($targetIp.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetworkV6) {
            [System.Net.IPAddress]::IPv6Any
        } else {
            [System.Net.IPAddress]::Any
        }
        $respEp = New-Object System.Net.IPEndPoint($anyAddr, 0)
        $respBytes = $udp.Receive([ref]$respEp)
        $sw.Stop()
        $t4Utc = if ($null -ne $Budget.elapsedMsOverride) {
            $t1Utc.AddMilliseconds([double]$Budget.elapsedMsOverride)
        } else {
            $t1Utc.Add($sw.Elapsed)
        }

        if (-not $respEp.Address.Equals($targetIp)) {
            return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'invalid' -Reason "unexpected responder $($respEp.Address)" -ObservedAtUtc $t4Utc
        }

        $parsed = Parse-SntpResponsePacket -Bytes $respBytes -ExpectedOriginBytes $expectedOrigin -T1Utc $t1Utc -T4Utc $t4Utc
        if ($parsed.isKod) {
            $Budget.blockedState[$epKey] = $parsed.kissCode
        }

        $out = [ordered]@{
            host             = $HostName
            ip               = $ipStr
            port             = $Port
            status           = $parsed.status
            reason           = $parsed.reason
            leapCode         = $parsed.leapCode
            leapText         = $parsed.leapText
            stratum          = $parsed.stratum
            refId            = $parsed.refId
            refIdKind        = $parsed.refIdKind
            isKod            = $parsed.isKod
            kissCode         = $parsed.kissCode
            precision        = $parsed.precision
            rootDelayMs      = $parsed.rootDelayMs
            rootDispersionMs = $parsed.rootDispersionMs
            offsetMs         = $parsed.offsetMs
            delayMs          = $parsed.delayMs
            delayQuantumMs   = $parsed.delayQuantumMs
            uncToServerMs    = $parsed.uncToServerMs
            uncToUtcMs       = $parsed.uncToUtcMs
            observedAtUtc    = $parsed.observedAtUtc
            readings         = @()
        }
        $out.readings = Build-SntpProbeReadings -ProbeResult $out
        return $out
    } catch [System.Net.Sockets.SocketException] {
        $sockEx = $_.Exception
        $tErrUtc = (& $Budget.clockUtc).ToUniversalTime()
        if ($sockEx.SocketErrorCode -eq [System.Net.Sockets.SocketError]::TimedOut) {
            return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'timeout' -Reason "timeout after $TimeoutMs ms" -ObservedAtUtc $tErrUtc
        }
        return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'error' -Reason "socket error ($($sockEx.SocketErrorCode))" -ObservedAtUtc $tErrUtc
    } catch {
        $tErrUtc = (& $Budget.clockUtc).ToUniversalTime()
        return New-SntpSkippedResult -HostName $HostName -IpAddress $ipStr -Port $Port -Status 'error' -Reason ($_.Exception.Message -replace '\r?\n', ' ') -ObservedAtUtc $tErrUtc
    } finally {
        if ($null -ne $udp) {
            try { $udp.Close() } catch {}
            try { $udp.Dispose() } catch {}
        }
    }
}

function Invoke-SntpChainClimb {
    <# Climbs upward from a probe result by following IPv4 refids within the shared query budget. #>
    param(
        [Parameter(Mandatory = $true)]$StartProbe,
        [Parameter(Mandatory = $true)]$Budget,
        [int]$TimeoutMs = 2000,
        [scriptblock]$HopResolver = $null
    )
    $hops = New-Object System.Collections.Generic.List[object]
    $seenTargets = @{}

    if ($StartProbe.status -ne 'ok') {
        $stopReason = if ($StartProbe.reason) { [string]$StartProbe.reason } else { 'initial server did not return synchronized time' }
        return [ordered]@{
            startHost     = $StartProbe.host
            hops          = @()
            stopReason    = $stopReason
            reachedTop    = $false
            observedAtUtc = $StartProbe.observedAtUtc
            readings      = (Build-SntpChainReadings -StartHost $StartProbe.host -Hops @() -StopReason $stopReason -ObservedAtUtc $StartProbe.observedAtUtc)
        }
    }

    $cur = $StartProbe
    while ($true) {
        $hops.Add($cur)
        if (-not [string]::IsNullOrWhiteSpace([string]$cur.ip)) {
            $seenTargets["$($cur.ip):$($cur.port)"] = $true
        }

        if ($cur.stratum -eq 1) {
            $stopReason = "stratum 1 primary reference ($($cur.refId)); top of ntp chain"
            $reachedTop = $true
            break
        }

        if ($cur.refIdKind -ne 'ipv4' -or [string]::IsNullOrWhiteSpace([string]$cur.refId)) {
            $stopReason = 'upstream refid not an ipv4 address; chain stops here'
            $reachedTop = $false
            break
        }

        $nextRef = [string]$cur.refId
        $resolvedTarget = $null
        if ($null -ne $HopResolver) {
            $resolvedTarget = & $HopResolver $nextRef
        }

        if ($null -eq $resolvedTarget) {
            $ipCheck = Test-SntpPublicIpv4 -Address $nextRef
            if (-not $ipCheck.isPublic) {
                $stopReason = "upstream refid $nextRef is private or non-routable ($($ipCheck.category)); hidden upstream"
                $reachedTop = $false
                break
            }
            $nextHost = $nextRef
            $nextPort = 123
        } else {
            $nextHost = [string]$resolvedTarget.host
            $nextPort = [int]$resolvedTarget.port
        }

        if ($seenTargets.ContainsKey("${nextHost}:$nextPort")) {
            $stopReason = "refid $nextRef already seen in chain (loop)"
            $reachedTop = $false
            break
        }

        if ($Budget.queriesUsed -ge $Budget.maxQueries) {
            $stopReason = "query budget reached ($($Budget.maxQueries) of $($Budget.maxQueries))"
            $reachedTop = $false
            break
        }

        $nextProbe = Invoke-SntpProbe -HostName $nextHost -Port $nextPort -TimeoutMs $TimeoutMs -Budget $Budget
        if ($nextProbe.status -ne 'ok') {
            if ($nextProbe.status -eq 'timeout' -or $nextProbe.status -eq 'error') {
                $stopReason = "upstream $nextRef did not answer (filtered, private, or ipv6 refid hash)"
            } else {
                $stopReason = "upstream $nextRef stopped: $($nextProbe.reason)"
            }
            $reachedTop = $false
            break
        }

        if ($nextProbe.stratum -ge $cur.stratum) {
            $hops.Add($nextProbe)
            $stopReason = "upstream $nextRef reported stratum $($nextProbe.stratum) (not lower than $($cur.stratum))"
            $reachedTop = $false
            break
        }

        $cur = $nextProbe
    }

    $obs = (& $Budget.clockUtc).ToUniversalTime()
    $readings = Build-SntpChainReadings -StartHost $StartProbe.host -Hops $hops.ToArray() -StopReason $stopReason -ObservedAtUtc $obs
    return [ordered]@{
        startHost     = $StartProbe.host
        hops          = $hops.ToArray()
        stopReason    = $stopReason
        reachedTop    = $reachedTop
        observedAtUtc = $obs
        readings      = $readings
    }
}

function Build-SntpChainReadings {
    <# Builds S readings for each observed hop and the honest -- chain-stop reading. #>
    param(
        [string]$StartHost,
        [object[]]$Hops = @(),
        [Parameter(Mandatory = $true)][string]$StopReason,
        [DateTime]$ObservedAtUtc = [DateTime]::UtcNow
    )
    $readings = New-Object System.Collections.Generic.List[object]
    $src = "sntp-chain:$StartHost"
    for ($i = 0; $i -lt $Hops.Count; $i++) {
        $h = $Hops[$i]
        $val = "$($h.host) ($($h.ip)) s$($h.stratum) -> $($h.refId)"
        $readings.Add((New-TangoReading `
            -Key "hop $i" `
            -Value $val `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $h.observedAtUtc `
            -ValiditySeconds 10))
    }
    $readings.Add((New-TangoReading `
        -Key 'chain stop' `
        -Value $null `
        -Provenance 'S' `
        -Source $src `
        -ObservedAtUtc $ObservedAtUtc `
        -Reason $StopReason))
    return $readings.ToArray()
}

function Get-SntpReadings {
    <# Probes configured/default SNTP servers and climbs upward within the 6-query budget. #>
    param(
        [string[]]$Servers = $null,
        [int]$Port = 123,
        [int]$TimeoutMs = 2000,
        [int]$MaxQueries = 6,
        [double]$MinIntervalSeconds = 4.0,
        [hashtable]$RateState = $null,
        [hashtable]$BlockedState = $null,
        [scriptblock]$ClockUtc = $null,
        [scriptblock]$HopResolver = $null,
        [switch]$NoClimb
    )
    $budget = New-SntpQueryBudget `
        -MaxQueries $MaxQueries `
        -MinIntervalSeconds $MinIntervalSeconds `
        -RateState $RateState `
        -BlockedState $BlockedState `
        -ClockUtc $ClockUtc

    $targets = if ($null -ne $Servers -and $Servers.Count -gt 0) { @($Servers) } else { Get-SntpDefaultServers }
    $probes = New-Object System.Collections.Generic.List[object]
    foreach ($srv in $targets) {
        if ([string]::IsNullOrWhiteSpace($srv)) { continue }
        $probes.Add((Invoke-SntpProbe -HostName $srv -Port $Port -TimeoutMs $TimeoutMs -Budget $budget))
    }

    $chains = New-Object System.Collections.Generic.List[object]
    if (-not $NoClimb) {
        foreach ($p in $probes) {
            if ($p.status -ne 'ok') { continue }
            if ($p.stratum -ne 1 -and $budget.queriesUsed -ge $budget.maxQueries) { continue }
            $chain = Invoke-SntpChainClimb -StartProbe $p -Budget $budget -TimeoutMs $TimeoutMs -HopResolver $HopResolver
            $chains.Add($chain)
            if ($chain.reachedTop -or $budget.queriesUsed -ge $budget.maxQueries) {
                break
            }
        }
    }

    return [ordered]@{
        servers     = $targets
        probes      = $probes.ToArray()
        chains      = $chains.ToArray()
        queriesUsed = $budget.queriesUsed
        maxQueries  = $budget.maxQueries
        budget      = $budget
    }
}

function Build-SntpReport {
    <# Projects Get-SntpReadings output into a canonical tangoSHELL report. #>
    param(
        [Parameter(Mandatory = $true)]$SntpResult,
        [switch]$Strict,
        $GeneratedAtUtc = $null
    )
    $sections = New-Object System.Collections.Generic.List[object]
    $okCount = 0
    $kodCount = 0

    foreach ($p in $SntpResult.probes) {
        if ($p.status -eq 'ok') { $okCount++ }
        elseif ($p.status -eq 'kod') { $kodCount++ }
        $secLabel = 'SNTP ' + ([string]$p.host).ToUpperInvariant()
        $secId = 'sntp-' + (([string]$p.host).ToLowerInvariant() -replace '[^a-z0-9]+', '-')
        $sections.Add((New-TangoSection -Id $secId -Label $secLabel -Readings $p.readings))
    }

    $ci = 0
    foreach ($ch in $SntpResult.chains) {
        $ci++
        $chLabel = 'CHAIN ' + ([string]$ch.startHost).ToUpperInvariant()
        $chId = "chain-$ci"
        $sections.Add((New-TangoSection -Id $chId -Label $chLabel -Readings $ch.readings))
    }

    $checks = New-Object System.Collections.Generic.List[object]
    if ($okCount -gt 0) {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'OK' -Detail "$okCount of $($SntpResult.probes.Count) answered" -Provenance 'M' -Source 'sntp:udp/123' -ObservedAtUtc $GeneratedAtUtc))
    } elseif ($kodCount -gt 0) {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'WARN' -Detail 'rate limited (kiss-o-death)' -Provenance 'S' -Source 'sntp:udp/123' -ObservedAtUtc $GeneratedAtUtc))
    } else {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'FAIL' -Detail '0 servers answered' -Provenance 'M' -Source 'sntp:udp/123' -ObservedAtUtc $GeneratedAtUtc))
    }

    $budgetStatus = if ($SntpResult.queriesUsed -le $SntpResult.maxQueries) { 'OK' } else { 'FAIL' }
    $checks.Add((New-TangoCheck -Key 'query budget' -Status $budgetStatus -Detail "$($SntpResult.queriesUsed) of $($SntpResult.maxQueries) used" -Provenance 'C' -Source 'sntp:budget' -ObservedAtUtc $GeneratedAtUtc))

    return New-TangoReport `
        -Instrument '01-fraction-clock/sntp' `
        -Sections $sections.ToArray() `
        -Checks $checks.ToArray() `
        -Strict:$Strict `
        -GeneratedAtUtc $GeneratedAtUtc
}
