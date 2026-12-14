<#
Script: 02-since-breakfast/tests/LinuxSysfsSource.Tests.ps1
What it does:
  Offline tests for sources/LinuxSysfsSource.ps1. Only the pure Build- function, the info
  function and the non-Linux unavailable path are exercised, with hand-written fixture text.
  Never reads /sys, a live sensor, the live clock or the network.
Inputs:
  02-since-breakfast/tests/fixtures/linux-sysfs.json.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code 0 (pass) or 3 (fail).
Units:
  Fixture integers in millidegree C (thermal_zone, hwmon) or tenths of a degree C (power_supply);
  readings in degrees Celsius.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = (Resolve-Path -LiteralPath (Join-Path (Join-Path $PSScriptRoot '..') (Join-Path '..' 'shared'))).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path (Join-Path $chapterDir 'sources') 'LinuxSysfsSource.ps1')

Reset-TestSuite

$fixturePath = Join-Path (Join-Path $PSScriptRoot 'fixtures') 'linux-sysfs.json'
$fixture = Get-Content -LiteralPath $fixturePath -Raw | ConvertFrom-Json
# Built literally: PowerShell 7 ConvertFrom-Json turns date-like strings into local DateTime values.
$fixtureObservedUtc = New-Object DateTime(2026, 12, 14, 12, 0, 0, [DateTimeKind]::Utc)
$fixtureReadings = @(Build-LinuxSysfsReadings -Entries @($fixture.entries) -ObservedUtc $fixtureObservedUtc)

Test-Case 'fixture file says it is hand-written' {
    Assert-Match $fixture.note '^hand-written'
}

Test-Case 'info function carries the contract fields' {
    $info = Get-LinuxSysfsSourceInfo
    Assert-Equal 'M' $info.label
    Assert-Equal 'live' $info.kind
    Assert-Equal $null $info.bound
    Assert-Equal 'not stated by source' $info.bound_source
    Assert-Equal 'linux' ($info.platforms -join ',')
    Assert-Equal 'nothing' $info.needs
    Assert-NotEqual 'air' $info.quantity
}

Test-Case 'millidegree thermal zone: 41850 is 41.85 C, chip, step 0.001' {
    Assert-Equal 4 $fixtureReadings.Count
    $zone = $fixtureReadings[0]
    Assert-True ([Math]::Abs($zone.celsius - 41.85) -lt 1e-9) "got $($zone.celsius)"
    Assert-Equal 'chip' $zone.quantity
    Assert-Equal 0.001 $zone.step_c
    Assert-Equal 'thermal_zone0 (x86_pkg_temp)' $zone.sensor
    Assert-Equal 'this machine' $zone.room
}

Test-Case 'acpitz thermal zone is classed as board' {
    Assert-Equal 'board' $fixtureReadings[1].quantity
    Assert-True ([Math]::Abs($fixtureReadings[1].celsius - 27.8) -lt 1e-9) 'conversion wrong'
}

Test-Case 'tenths power_supply: 298 is 29.8 C, battery, step 0.1' {
    $battery = $fixtureReadings[2]
    Assert-True ([Math]::Abs($battery.celsius - 29.8) -lt 1e-9) "got $($battery.celsius)"
    Assert-Equal 'battery' $battery.quantity
    Assert-Equal 0.1 $battery.step_c
    Assert-Equal 'BAT0' $battery.sensor
}

Test-Case 'hwmon input is millidegree and named chip' {
    $chipReading = $fixtureReadings[3]
    Assert-True ([Math]::Abs($chipReading.celsius - 45.0) -lt 1e-9) 'conversion wrong'
    Assert-Equal 'chip' $chipReading.quantity
    Assert-Equal 'hwmon1/temp1_input (coretemp)' $chipReading.sensor
}

Test-Case 'no reading is ever air and no bound is invented' {
    foreach ($reading in $fixtureReadings) {
        Assert-NotEqual 'air' $reading.quantity
        Assert-Equal $null $reading.uncertainty_c
        Assert-Equal 'accuracy not documented' $reading.uncertainty_reason
        Assert-Equal 'M' $reading.label
        Assert-Equal '2026-12-14T12:00:00.000Z' $reading.observed_utc
    }
}

Test-Case 'display with no bound and a sub-degree step prints -- with the reason' {
    foreach ($reading in $fixtureReadings) {
        $text = Format-HouseCelsiusText -Celsius $reading.celsius -UncertaintyC $reading.uncertainty_c -StepC $reading.step_c -Reason $reading.uncertainty_reason
        Assert-Equal '-- (accuracy not documented)' $text
    }
}

Test-Case 'malformed entries become null readings with reasons and never throw' {
    $badReadings = @(Build-LinuxSysfsReadings -Entries @($fixture.malformed_entries) -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 4 $badReadings.Count
    foreach ($reading in $badReadings) {
        Assert-Equal $null $reading.celsius
        Assert-True (-not [string]::IsNullOrWhiteSpace($reading.reason)) 'reason missing'
    }
}

Test-Case 'empty and null input give one null reading with a reason' {
    $emptyReadings = @(Build-LinuxSysfsReadings -Entries @() -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 1 $emptyReadings.Count
    Assert-Equal $null $emptyReadings[0].celsius
    $nullReadings = @(Build-LinuxSysfsReadings -Entries $null -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 1 $nullReadings.Count
    Assert-Equal $null $nullReadings[0].celsius
}

Test-Case 'backslash paths are classified the same way' {
    $windowsStyle = @{ path = '\sys\class\power_supply\BAT1\temp'; text = '305'; type_text = '' }
    $readings = @(Build-LinuxSysfsReadings -Entries @($windowsStyle) -ObservedUtc $fixtureObservedUtc)
    Assert-Equal 'battery' $readings[0].quantity
    Assert-True ([Math]::Abs($readings[0].celsius - 30.5) -lt 1e-9) 'conversion wrong'
}

# On Windows the check must refuse without touching anything; on Linux it would look at /sys,
# which tests must not do.
Test-Case 'availability on a windows machine says linux only' {
    if (Test-TangoIsWindows) {
        $availability = Test-LinuxSysfsSourceAvailable
        Assert-False $availability.available
        Assert-Equal 'linux only' $availability.reason
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
