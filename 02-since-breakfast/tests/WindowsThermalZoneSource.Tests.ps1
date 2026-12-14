<#
Script: 02-since-breakfast/tests/WindowsThermalZoneSource.Tests.ps1
What it does:
  Offline tests for sources/WindowsThermalZoneSource.ps1. Only the pure Build- function, the
  info function and the unavailable path are exercised, with hand-written fixture input.
  Never reads a live sensor, the live clock or the network.
Inputs:
  02-since-breakfast/tests/fixtures/windows-thermal-zones.json.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code 0 (pass) or 3 (fail).
Units:
  Fixture counter values in whole kelvin; readings in degrees Celsius.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = (Resolve-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') (Join-Path '..' 'shared'))).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path (Join-Path $chapterDir 'sources') 'WindowsThermalZoneSource.ps1')

Reset-TestSuite

$fixturePath = Join-Path (Join-Path $PSScriptRoot 'fixtures') 'windows-thermal-zones.json'
$fixture = Get-Content -LiteralPath $fixturePath -Raw | ConvertFrom-Json
# Built literally: PowerShell 7 ConvertFrom-Json turns date-like strings into local DateTime values.
$fixtureObservedUtc = New-Object DateTime(2026, 12, 14, 12, 0, 0, [DateTimeKind]::Utc)

Test-Case 'fixture file says it is hand-written' {
    Assert-Match $fixture.note '^hand-written'
}

Test-Case 'info function carries the contract fields' {
    $info = Get-WindowsThermalZoneSourceInfo
    Assert-Equal 'chip' $info.quantity
    Assert-Equal 'M' $info.label
    Assert-Equal 'live' $info.kind
    Assert-Equal $null $info.bound
    Assert-Equal 'not stated by source' $info.bound_source
    Assert-Equal 'windows' ($info.platforms -join ',')
    Assert-Equal 'nothing' $info.needs
}

Test-Case '315 K is stored as 41.85 C' {
    $readings = @(Build-WindowsThermalZoneReadings -Samples @($fixture.samples) -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 2 $readings.Count
    Assert-True ([Math]::Abs($readings[0].celsius - 41.85) -lt 1e-9) "got $($readings[0].celsius)"
    Assert-True ([Math]::Abs($readings[1].celsius - 40.85) -lt 1e-9) "got $($readings[1].celsius)"
    Assert-Equal '\_tz.tzs0' $readings[0].sensor
    Assert-Equal 'laptop' $readings[0].room
    Assert-Equal 'M' $readings[0].label
    Assert-Equal 'live' $readings[0].kind
    Assert-Equal 1 $readings[0].step_c
}

Test-Case 'display is whole units with the bound unknown' {
    $readings = @(Build-WindowsThermalZoneReadings -Samples @($fixture.samples) -ObservedUtc $fixtureObservedUtc)
    $text = Format-HouseCelsiusText -Celsius $readings[0].celsius -UncertaintyC $readings[0].uncertainty_c -StepC $readings[0].step_c -Reason $readings[0].uncertainty_reason
    $degree = [string][char]0x00B0
    Assert-Match $text '^42 '
    Assert-NotMatch $text '41\.85'
    Assert-True ($text.Contains($degree + 'C')) 'degree unit missing'
    Assert-True ($text.Contains('-- (accuracy not documented)')) "got '$text'"
    Assert-Equal $null $readings[0].uncertainty_c
    Assert-Equal 'accuracy not documented' $readings[0].uncertainty_reason
}

Test-Case 'quantity is never air' {
    $readings = @(Build-WindowsThermalZoneReadings -Samples @($fixture.samples) -ObservedUtc $fixtureObservedUtc)
    foreach ($reading in $readings) {
        Assert-Equal 'chip' $reading.quantity
        Assert-NotEqual 'air' $reading.quantity
    }
    Assert-Equal 'chip' (Get-WindowsThermalZoneSourceInfo).quantity
}

Test-Case 'observed time is stamped in UTC' {
    $readings = @(Build-WindowsThermalZoneReadings -Samples @($fixture.samples) -ObservedUtc $fixtureObservedUtc)
    Assert-Equal '2026-12-14T12:00:00.000Z' $readings[0].observed_utc
}

Test-Case 'malformed samples become null readings with reasons and never throw' {
    $readings = @(Build-WindowsThermalZoneReadings -Samples @($fixture.malformed_samples) -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 3 $readings.Count
    foreach ($reading in $readings) {
        Assert-Equal $null $reading.celsius
        Assert-True (-not [string]::IsNullOrWhiteSpace($reading.reason)) 'reason missing'
    }
    Assert-Equal '\_tz.bad0' $readings[0].sensor
}

Test-Case 'empty and null input give one null reading with a reason' {
    $emptyReadings = @(Build-WindowsThermalZoneReadings -Samples @() -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 1 $emptyReadings.Count
    Assert-Equal $null $emptyReadings[0].celsius
    Assert-Equal 'no thermal zone samples' $emptyReadings[0].reason
    $nullReadings = @(Build-WindowsThermalZoneReadings -Samples $null -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 1 $nullReadings.Count
    Assert-Equal $null $nullReadings[0].celsius
}

Test-Case 'sample with no instance name is still handled' {
    $oddSample = [pscustomobject]@{ CookedValue = 300 }
    $readings = @(Build-WindowsThermalZoneReadings -Samples @($oddSample) -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 'unknown' $readings[0].sensor
    Assert-True ([Math]::Abs($readings[0].celsius - 26.85) -lt 1e-9) 'conversion wrong'
}

Test-Case 'zone values below 200 K or above 400 K are -- with the value, the ends are kept' {
    $oddSamples = @(
        [pscustomobject]@{ InstanceName = '\_tz.cold'; CookedValue = 199 },
        [pscustomobject]@{ InstanceName = '\_tz.hot'; CookedValue = 401 },
        [pscustomobject]@{ InstanceName = '\_tz.zero'; CookedValue = 0 },
        [pscustomobject]@{ InstanceName = '\_tz.low'; CookedValue = 200 },
        [pscustomobject]@{ InstanceName = '\_tz.high'; CookedValue = 400 })
    $readings = @(Build-WindowsThermalZoneReadings -Samples $oddSamples -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 5 $readings.Count
    Assert-Equal $null $readings[0].celsius
    Assert-Equal 'zone reported 199 K, not plausible' $readings[0].reason
    Assert-Equal '-- (zone reported 199 K, not plausible)' (Format-HouseCelsiusText -Celsius $null -Reason $readings[0].reason)
    Assert-Equal $null $readings[1].celsius
    Assert-Equal 'zone reported 401 K, not plausible' $readings[1].reason
    Assert-Equal 'zone reported 0 K, not plausible' $readings[2].reason
    Assert-True ([Math]::Abs($readings[3].celsius - (-73.15)) -lt 1e-9) '200 K kept'
    Assert-True ([Math]::Abs($readings[4].celsius - 126.85) -lt 1e-9) '400 K kept'
}

# On Windows the availability check would look at the live counter set, so it is only run
# where it cannot: on Linux it must answer 'windows only' without touching anything.
Test-Case 'availability on a non-windows machine says windows only' {
    if (-not (Test-TangoIsWindows)) {
        $availability = Test-WindowsThermalZoneSourceAvailable
        Assert-False $availability.available
        Assert-Equal 'windows only' $availability.reason
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
