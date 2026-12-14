# 02-since-breakfast/tests/Sht45Source.Tests.ps1
# Offline tests for sources/Sht45Source.ps1 on hand-written byte fixtures. No hardware, no
# live clock, no network. Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HouseReading.ps1')
. (Join-Path (Join-Path $appDir 'sources') 'Sht45Source.ps1')

Reset-TestSuite

$observedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-14T08:15:00', [DateTimeKind]::Utc)

function Get-FixtureText {
    param([string]$Name)
    return (Get-Content -LiteralPath (Join-Path $fixDir $Name) -Raw)
}

Test-Case 'crc: datasheet vector CRC(0xBEEF) = 0x92' {
    Assert-Equal 0x92 (Get-Sht45Crc8 -Bytes ([byte[]]@(0xBE, 0xEF)))
}

Test-Case 'conversion: 0 ticks is -45 C and 65535 ticks is 130 C' {
    Assert-Equal -45 (ConvertTo-Sht45Celsius -Ticks 0)
    Assert-Equal 130 (ConvertTo-Sht45Celsius -Ticks 65535)
}

Test-Case 'conversion: midpoint ticks give 42.5 C within rounding' {
    $celsius = ConvertTo-Sht45Celsius -Ticks 32768
    Assert-True ([Math]::Abs($celsius - 42.5013) -lt 0.001) "got $celsius"
}

Test-Case 'parse text: i2ctransfer line gives six bytes, comment line ignored' {
    $bytes = ConvertFrom-Sht45I2cTransferText -Text (Get-FixtureText 'sht45-room-21c5.txt')
    Assert-Equal 6 $bytes.Count
    Assert-Equal 0x61 $bytes[0]
    Assert-Equal 0x79 $bytes[5]
}

Test-Case 'fixture room: about 21.5 C, label M, quantity air, bound 0.3 max, hand-written fixture kind' {
    $text = Get-FixtureText 'sht45-room-21c5.txt'
    $readings = @(Build-Sht45Readings -I2cTransferText $text -ObservedUtc $observedUtc -Room 'kitchen' -Kind 'fixture')
    Assert-Equal 1 $readings.Count
    $reading = $readings[0]
    Assert-True ([Math]::Abs($reading.celsius - 21.5) -lt 0.01) "celsius $($reading.celsius)"
    Assert-Equal 'M' $reading.label
    Assert-Equal 'air' $reading.quantity
    Assert-Equal 'kitchen' $reading.room
    Assert-Equal 'fixture' $reading.kind
    Assert-Equal 0.3 $reading.uncertainty_c
    Assert-Match $reading.observed_utc '^2026-12-14T08:15:00'
}

Test-Case 'bytes input gives the same reading as text input' {
    $fromText = @(Build-Sht45Readings -I2cTransferText (Get-FixtureText 'sht45-room-21c5.txt') -ObservedUtc $observedUtc -Room 'kitchen')[0]
    $fromBytes = @(Build-Sht45Readings -Bytes ([byte[]]@(0x61, 0x47, 0x8a, 0x68, 0x72, 0x79)) -ObservedUtc $observedUtc -Room 'kitchen')[0]
    Assert-Equal $fromText.celsius $fromBytes.celsius
}

Test-Case 'fixture cold: about -5.0 C is inside the bound range' {
    $reading = @(Build-Sht45Readings -I2cTransferText (Get-FixtureText 'sht45-cold-minus5.txt') -ObservedUtc $observedUtc -Room 'porch')[0]
    Assert-True ([Math]::Abs($reading.celsius - (-5.0)) -lt 0.01) "celsius $($reading.celsius)"
    Assert-Equal 0.3 $reading.uncertainty_c
}

Test-Case 'crc mismatch: no value, reason crc mismatch' {
    $reading = @(Build-Sht45Readings -I2cTransferText (Get-FixtureText 'sht45-bad-crc.txt') -ObservedUtc $observedUtc -Room 'kitchen')[0]
    Assert-True ($null -eq $reading.celsius) 'celsius must be null'
    Assert-Equal 'crc mismatch' $reading.reason
}

Test-Case 'crc mismatch on the humidity bytes also gives no value' {
    $reading = @(Build-Sht45Readings -Bytes ([byte[]]@(0x61, 0x47, 0x8a, 0x68, 0x72, 0x00)) -ObservedUtc $observedUtc -Room 'kitchen')[0]
    Assert-True ($null -eq $reading.celsius) 'celsius must be null'
    Assert-Equal 'crc mismatch' $reading.reason
}

Test-Case 'room not set: no value, reason room not set' {
    $reading = @(Build-Sht45Readings -I2cTransferText (Get-FixtureText 'sht45-room-21c5.txt') -ObservedUtc $observedUtc)[0]
    Assert-True ($null -eq $reading.celsius) 'celsius must be null'
    Assert-Equal 'room not set' $reading.reason
}

Test-Case 'wrong length and empty input give reasons, never values' {
    $short = @(Build-Sht45Readings -Bytes ([byte[]]@(0x61, 0x47, 0x8a)) -ObservedUtc $observedUtc -Room 'kitchen')[0]
    Assert-Equal 'expected 6 bytes, got 3' $short.reason
    $empty = @(Build-Sht45Readings -I2cTransferText '' -ObservedUtc $observedUtc -Room 'kitchen')[0]
    Assert-Equal 'no bytes given' $empty.reason
}

Test-Case 'bound: 0.3 C max inside -40 to 80 C, endpoints included' {
    Assert-Equal 0.3 (Get-Sht45BoundC -Celsius 21.5).bound
    Assert-Equal 0.3 (Get-Sht45BoundC -Celsius -40).bound
    Assert-Equal 0.3 (Get-Sht45BoundC -Celsius 80).bound
    Assert-Equal 'max' (Get-Sht45BoundC -Celsius 21.5).basis
}

Test-Case 'bound: outside the range there is no bound and a reason' {
    $hot = Get-Sht45BoundC -Celsius 95
    Assert-True ($null -eq $hot.bound) 'bound must be null'
    Assert-Match $hot.reason 'outside -40 to 80 C'
    Assert-True ($null -eq (Get-Sht45BoundC -Celsius -41).bound) 'bound must be null below range'
}

Test-Case 'fixture hot: 95 C keeps its value but carries no bound and a reason' {
    $reading = @(Build-Sht45Readings -I2cTransferText (Get-FixtureText 'sht45-hot-95.txt') -ObservedUtc $observedUtc -Room 'attic')[0]
    Assert-True ([Math]::Abs($reading.celsius - 95.0) -lt 0.01) "celsius $($reading.celsius)"
    Assert-True ($null -eq $reading.uncertainty_c) 'bound must be null'
    Assert-Match $reading.uncertainty_reason 'outside'
}

Test-Case 'info: name, label, quantity, platform, needs, bound and its source' {
    $info = Get-Sht45SourceInfo
    Assert-Equal 'M' $info.label
    Assert-Equal 'air' $info.quantity
    Assert-Equal 'the optional kit' $info.needs
    Assert-Equal 0.3 $info.bound
    Assert-Match $info.bound_source 'Sensirion SHT4x datasheet'
    Assert-Equal 'linux' $info.platforms[0]
    Assert-Equal 1 $info.platforms.Count
}

Test-Case 'availability: returns available and reason without throwing (no hardware here)' {
    $availability = Test-Sht45SourceAvailable
    Assert-True ($availability.Contains('available')) 'missing available'
    Assert-True (-not [string]::IsNullOrWhiteSpace($availability.reason)) 'missing reason'
}

Test-Case 'source file is 7-bit ASCII' {
    $bytes = [System.IO.File]::ReadAllBytes((Join-Path (Join-Path $appDir 'sources') 'Sht45Source.ps1'))
    foreach ($oneByte in $bytes) { if ($oneByte -gt 0x7F) { throw 'byte above 0x7F found' } }
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
