# 02-since-breakfast/tests/PvvxBleSource.Tests.ps1
# Offline tests for sources/PvvxBleSource.ps1 on hand-written advertisement fixtures. No
# bluetooth, no live clock, no network. Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HouseReading.ps1')
. (Join-Path (Join-Path $appDir 'sources') 'PvvxBleSource.ps1')

Reset-TestSuite

$observedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-14T08:15:00', [DateTimeKind]::Utc)

function Get-FixtureJson {
    param([string]$Name)
    return (Get-Content -LiteralPath (Join-Path $fixDir $Name) -Raw | ConvertFrom-Json)
}

$roomMap = @{ 'a4:c1:38:00:00:01' = 'bedroom'; 'A4:C1:38:00:00:02' = 'porch' }

Test-Case 'fixtures say hand-written in their first field' {
    foreach ($name in @('pvvx-warm-21c37.json', 'pvvx-cold-minus5c25.json')) {
        $firstLine = (Get-Content -LiteralPath (Join-Path $fixDir $name) | Select-Object -Skip 1 -First 1)
        Assert-Match $firstLine '"hand_written"'
    }
}

Test-Case 'full 19-byte advertisement: 21.37 C, room from map (case-insensitive), mac reversed' {
    $fixture = Get-FixtureJson 'pvvx-warm-21c37.json'
    $reading = @(Build-PvvxBleReadings -ServiceDataHex $fixture.service_data_hex -ObservedUtc $observedUtc -RoomMap $roomMap -Kind 'fixture')[0]
    Assert-True ([Math]::Abs($reading.celsius - $fixture.expect_celsius) -lt 0.0001) "celsius $($reading.celsius)"
    Assert-Equal $fixture.expect_mac $reading.sensor
    Assert-Equal 'bedroom' $reading.room
    Assert-Equal 'M' $reading.label
    Assert-Equal 'air' $reading.quantity
    Assert-Equal 'fixture' $reading.kind
    Assert-Equal 0.01 $reading.step_c
    Assert-Match $reading.observed_utc '^2026-12-14T08:15:00'
}

Test-Case 'payload-only 15-byte form: negative temperature -5.25 C (int16 two''s complement)' {
    $fixture = Get-FixtureJson 'pvvx-cold-minus5c25.json'
    $reading = @(Build-PvvxBleReadings -ServiceDataHex $fixture.service_data_hex -ObservedUtc $observedUtc -RoomMap $roomMap -Kind 'fixture')[0]
    Assert-True ($reading.celsius -lt 0) 'must be negative'
    Assert-True ([Math]::Abs($reading.celsius - $fixture.expect_celsius) -lt 0.0001) "celsius $($reading.celsius)"
    Assert-Equal 'porch' $reading.room
}

Test-Case 'signed int16 helper: edges' {
    Assert-Equal 0 (ConvertTo-PvvxSignedInt16 -LowByte 0 -HighByte 0)
    Assert-Equal 32767 (ConvertTo-PvvxSignedInt16 -LowByte 0xFF -HighByte 0x7F)
    Assert-Equal -32768 (ConvertTo-PvvxSignedInt16 -LowByte 0x00 -HighByte 0x80)
    Assert-Equal -1 (ConvertTo-PvvxSignedInt16 -LowByte 0xFF -HighByte 0xFF)
}

Test-Case 'spaced hex text parses the same as packed hex text' {
    $fixture = Get-FixtureJson 'pvvx-cold-minus5c25.json'
    $packed = $fixture.service_data_hex
    $spaced = ($packed -replace '(..)', '$1 ').Trim()
    $one = @(Build-PvvxBleReadings -ServiceDataHex $packed -ObservedUtc $observedUtc -RoomMap $roomMap)[0]
    $two = @(Build-PvvxBleReadings -ServiceDataHex $spaced -ObservedUtc $observedUtc -RoomMap $roomMap)[0]
    Assert-Equal $one.celsius $two.celsius
}

Test-Case 'bound is unknown with the stated reason (advertisement carries no sensor revision)' {
    $fixture = Get-FixtureJson 'pvvx-warm-21c37.json'
    $reading = @(Build-PvvxBleReadings -ServiceDataHex $fixture.service_data_hex -ObservedUtc $observedUtc -RoomMap $roomMap)[0]
    Assert-True ($null -eq $reading.uncertainty_c) 'bound must be null'
    Assert-Equal 'sensor revision unknown; measure side by side' $reading.uncertainty_reason
}

Test-Case 'mac not in the room map: no value, reason names the mac' {
    $fixture = Get-FixtureJson 'pvvx-warm-21c37.json'
    $reading = @(Build-PvvxBleReadings -ServiceDataHex $fixture.service_data_hex -ObservedUtc $observedUtc -RoomMap @{ 'A4:C1:38:00:00:09' = 'attic' })[0]
    Assert-True ($null -eq $reading.celsius) 'celsius must be null'
    Assert-Equal 'room not set for A4:C1:38:00:00:01' $reading.reason
}

Test-Case 'no room map at all: no value' {
    $fixture = Get-FixtureJson 'pvvx-warm-21c37.json'
    $reading = @(Build-PvvxBleReadings -ServiceDataHex $fixture.service_data_hex -ObservedUtc $observedUtc)[0]
    Assert-True ($null -eq $reading.celsius) 'celsius must be null'
    Assert-Match $reading.reason '^room not set for '
}

Test-Case 'bad input: not hex, wrong length, wrong uuid all give reasons' {
    $notHex = @(Build-PvvxBleReadings -ServiceDataHex 'zz' -ObservedUtc $observedUtc -RoomMap $roomMap)[0]
    Assert-Equal 'hex text not valid' $notHex.reason
    $short = @(Build-PvvxBleReadings -ServiceDataHex '0102030405' -ObservedUtc $observedUtc -RoomMap $roomMap)[0]
    Assert-Equal 'expected 15, 18 or 19 bytes, got 5' $short.reason
    $wrongUuid = @(Build-PvvxBleReadings -ServiceDataHex '12162a1801000038c1a45908a011b80b572a00' -ObservedUtc $observedUtc -RoomMap $roomMap)[0]
    Assert-Equal 'not a 0x181a service data advertisement' $wrongUuid.reason
    Assert-True ($null -eq $wrongUuid.celsius) 'celsius must be null'
}

Test-Case 'live read: returns one reading with null celsius and the not-wired reason' {
    $readings = @(Read-PvvxBleSource)
    Assert-Equal 1 $readings.Count
    Assert-True ($null -eq $readings[0].celsius) 'celsius must be null'
    Assert-Equal 'live bluetooth listener not wired yet (optional kit)' $readings[0].reason
}

Test-Case 'info and availability' {
    $info = Get-PvvxBleSourceInfo
    Assert-Equal 'M' $info.label
    Assert-Equal 'air' $info.quantity
    Assert-True ($null -eq $info.bound) 'bound must be null'
    Assert-Equal 'not stated by source' $info.bound_source
    Assert-Equal 'the optional kit' $info.needs
    $availability = Test-PvvxBleSourceAvailable
    Assert-False $availability.available
    Assert-Equal 'live bluetooth listener not wired yet (optional kit)' $availability.reason
}

Test-Case 'source file is 7-bit ASCII' {
    $bytes = [System.IO.File]::ReadAllBytes((Join-Path (Join-Path $appDir 'sources') 'PvvxBleSource.ps1'))
    foreach ($oneByte in $bytes) { if ($oneByte -gt 0x7F) { throw 'byte above 0x7F found' } }
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
