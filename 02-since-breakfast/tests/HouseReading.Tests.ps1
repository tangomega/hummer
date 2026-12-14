<#
Script: 02-since-breakfast/tests/HouseReading.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/HouseReading.ps1: the refusals New-HouseReading makes
  (unknown quantity, unknown kind, a computed reading with no inputs, an unknown value with no
  reason, a value with neither a bound nor a reason for having none, a bound that is not a
  positive number, a replay row with no recorded local time), the shape of a good reading, and
  the text Format-HouseCelsiusText prints (digits never finer than the bound; no bound means
  '--' with its reason, except that a whole-kelvin sensor still shows its whole number).
Inputs:
  Hand-written values only. Never touches a sensor, the live clock, or the network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and the exit code (0 pass, 3 fail).
Units:
  Temperatures in degrees Celsius; bounds in kelvin-sized degrees; times as ISO-8601 text.
Compatibility:
  Strictly 7-bit ASCII (the degree and plus-minus signs are built from code points 0x00B0 and
  0x00B1); Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'

. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HouseReading.ps1')

Reset-TestSuite

# Glyphs from code points so this file stays 7-bit ASCII.
$degreeSign = [string][char]0x00B0
$plusMinusSign = [string][char]0x00B1

function Get-GoodReadingArguments {
    <#
    What it does:
      Returns the arguments of a valid live reading, so each refusal test changes exactly one thing.
    Inputs:
      none.
    Outputs:
      Hashtable for splatting into New-HouseReading.
    #>
    return @{
        Room         = 'kitchen'
        Sensor       = 'T1'
        Quantity     = 'air'
        Celsius      = 21.437
        UncertaintyC = 0.1
        Label        = 'M'
        Source       = 'unit test'
        Kind         = 'live'
        ObservedUtc  = (New-Object DateTime(2026, 12, 14, 8, 15, 0, 123, [DateTimeKind]::Utc))
    }
}

# ---- New-HouseReading: a good reading ------------------------------------------------------

Test-Case 'New-HouseReading: a good live reading carries every field, with UTC text to the millisecond' {
    $goodArguments = Get-GoodReadingArguments
    $reading = New-HouseReading @goodArguments
    Assert-Equal 'kitchen' $reading.room
    Assert-Equal 'T1' $reading.sensor
    Assert-Equal 'air' $reading.quantity
    Assert-Equal 21.437 $reading.celsius
    Assert-Equal 0.1 $reading.uncertainty_c
    Assert-Equal 'M' $reading.label
    Assert-Equal 'live' $reading.kind
    Assert-Equal '2026-12-14T08:15:00.123Z' $reading.observed_utc
    Assert-Equal '' $reading.recorded_local
    Assert-True ($null -eq $reading.step_c) 'step_c stays null when not given'
    Assert-Equal 0 @($reading.inputs).Count
    Assert-Equal 'room,sensor,quantity,celsius,uncertainty_c,uncertainty_reason,reason,step_c,label,source,inputs,kind,observed_utc,recorded_local,note' ($reading.Keys -join ',') 'key order'
}

Test-Case 'New-HouseReading: a whole-second UTC instant still prints its millisecond digits' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments['ObservedUtc'] = New-Object DateTime(2026, 12, 14, 8, 15, 0, 0, [DateTimeKind]::Utc)
    $reading = New-HouseReading @goodArguments
    Assert-Equal '2026-12-14T08:15:00.000Z' $reading.observed_utc
}

Test-Case 'New-HouseReading: an unknown value with a reason is allowed and keeps null, not 0' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments.Remove('Celsius')
    $goodArguments.Remove('UncertaintyC')
    $goodArguments['Reason'] = 'sensor did not answer'
    $reading = New-HouseReading @goodArguments
    Assert-True ($null -eq $reading.celsius) 'celsius must be null'
    Assert-Equal 'sensor did not answer' $reading.reason
}

Test-Case 'New-HouseReading: a value with no bound but a reason for it is allowed' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments.Remove('UncertaintyC')
    $goodArguments['UncertaintyReason'] = 'accuracy not stated by source'
    $reading = New-HouseReading @goodArguments
    Assert-True ($null -eq $reading.uncertainty_c) 'bound must be null'
    Assert-Equal 'accuracy not stated by source' $reading.uncertainty_reason
}

Test-Case 'New-HouseReading: a computed reading with inputs is allowed' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments['Label'] = 'C'
    $goodArguments['Inputs'] = @('kitchen/T1', 'living room/T2')
    $reading = New-HouseReading @goodArguments
    Assert-Equal 'C' $reading.label
    Assert-Equal 'kitchen/T1,living room/T2' (@($reading.inputs) -join ',')
}

Test-Case 'New-HouseReading: every quantity and kind on the closed lists is accepted' {
    foreach ($quantityName in @('air', 'outside air', 'chip', 'battery', 'board')) {
        $goodArguments = Get-GoodReadingArguments
        $goodArguments['Quantity'] = $quantityName
        $reading = New-HouseReading @goodArguments
        Assert-Equal $quantityName $reading.quantity
    }
    foreach ($kindName in @('live', 'fixture')) {
        $goodArguments = Get-GoodReadingArguments
        $goodArguments['Kind'] = $kindName
        $reading = New-HouseReading @goodArguments
        Assert-Equal $kindName $reading.kind
    }
}

# ---- New-HouseReading: refusals ------------------------------------------------------------

Test-Case 'New-HouseReading refuses an unknown quantity' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments['Quantity'] = 'room mood'
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern "unknown quantity 'room mood'"
}

Test-Case 'New-HouseReading refuses an unknown kind' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments['Kind'] = 'forecast'
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern "unknown kind 'forecast'"
}

Test-Case 'New-HouseReading refuses a computed (C) reading with no inputs' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments['Label'] = 'C'
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires inputs'
    $goodArguments['Inputs'] = @()
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires inputs'
}

Test-Case 'New-HouseReading refuses a null value with no reason (missing, empty, blank)' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments.Remove('Celsius')
    $goodArguments.Remove('UncertaintyC')
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires a reason'
    $goodArguments['Reason'] = ''
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires a reason'
    $goodArguments['Reason'] = '   '
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires a reason'
}

Test-Case 'New-HouseReading refuses a value with no bound and no reason for the missing bound' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments.Remove('UncertaintyC')
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'no bound and no reason'
    $goodArguments['UncertaintyReason'] = '  '
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'no bound and no reason'
}

Test-Case 'New-HouseReading refuses a bound that is zero, negative, NaN, or infinite' {
    foreach ($badBound in @(0.0, -0.1, [double]::NaN, [double]::PositiveInfinity, [double]::NegativeInfinity)) {
        $goodArguments = Get-GoodReadingArguments
        $goodArguments['UncertaintyC'] = $badBound
        Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'bound must be a positive number'
    }
}

Test-Case 'New-HouseReading refuses a replay row with no recorded local time, accepts one with it' {
    $goodArguments = Get-GoodReadingArguments
    $goodArguments['Kind'] = 'replay'
    $goodArguments.Remove('ObservedUtc')
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires its recorded local time'
    $goodArguments['RecordedLocal'] = '   '
    Assert-Throws -Body { New-HouseReading @goodArguments } -Pattern 'requires its recorded local time'
    $goodArguments['RecordedLocal'] = '2016-01-12 07:00:00'
    $reading = New-HouseReading @goodArguments
    Assert-Equal 'replay' $reading.kind
    Assert-Equal '2016-01-12 07:00:00' $reading.recorded_local
    Assert-True ($null -eq $reading.observed_utc) 'a replay row has no UTC instant'
}

# ---- Get-HouseReadingTimeText --------------------------------------------------------------

Test-Case 'Get-HouseReadingTimeText: replay shows recorded time, live shows UTC, neither shows --' {
    $replayArguments = Get-GoodReadingArguments
    $replayArguments['Kind'] = 'replay'
    $replayArguments['RecordedLocal'] = '2016-01-12 07:00:00'
    $replayArguments.Remove('ObservedUtc')
    Assert-Equal '2016-01-12 07:00:00 recorded' (Get-HouseReadingTimeText -Reading (New-HouseReading @replayArguments))
    $liveArguments = Get-GoodReadingArguments
    Assert-Equal '2026-12-14T08:15:00.123Z' (Get-HouseReadingTimeText -Reading (New-HouseReading @liveArguments))
    $untimedArguments = Get-GoodReadingArguments
    $untimedArguments.Remove('ObservedUtc')
    Assert-Equal '-- (no time)' (Get-HouseReadingTimeText -Reading (New-HouseReading @untimedArguments))
}

# ---- Format-HouseCelsiusText ---------------------------------------------------------------

Test-Case 'Format-HouseCelsiusText: 21.437 with bound 0.1 prints one decimal and the bound' {
    $expected = '21.4 ' + $degreeSign + 'C ' + $plusMinusSign + ' 0.1'
    Assert-Equal $expected (Format-HouseCelsiusText -Celsius 21.437 -UncertaintyC 0.1)
}

Test-Case 'Format-HouseCelsiusText: a bound of 0.05 prints two decimals' {
    # A finer bound earns a finer digit. (A bound of 0.25 is left out on purpose: see the report.)
    $expected = '21.44 ' + $degreeSign + 'C ' + $plusMinusSign + ' 0.05'
    Assert-Equal $expected (Format-HouseCelsiusText -Celsius 21.437 -UncertaintyC 0.05)
}

Test-Case 'Format-HouseCelsiusText: a bound of 1 prints whole degrees' {
    $expected = '21 ' + $degreeSign + 'C ' + $plusMinusSign + ' 1'
    Assert-Equal $expected (Format-HouseCelsiusText -Celsius 21.437 -UncertaintyC 1)
}

Test-Case 'Format-HouseCelsiusText: a stated bound is used even when the sensor has a whole-kelvin step' {
    $expected = '21.4 ' + $degreeSign + 'C ' + $plusMinusSign + ' 0.1'
    Assert-Equal $expected (Format-HouseCelsiusText -Celsius 21.437 -UncertaintyC 0.1 -StepC 1)
}

Test-Case 'Format-HouseCelsiusText: no bound prints -- with the reason, never invented decimals' {
    Assert-Equal '-- (accuracy not stated by source)' (Format-HouseCelsiusText -Celsius 21.437 -Reason 'accuracy not stated by source')
    Assert-Equal '-- (no bound)' (Format-HouseCelsiusText -Celsius 21.437)
}

Test-Case 'Format-HouseCelsiusText: a step below one kelvin does not rescue a missing bound' {
    Assert-Equal '-- (no bound)' (Format-HouseCelsiusText -Celsius 21.437 -StepC 0.1)
}

Test-Case 'Format-HouseCelsiusText: whole-kelvin step with no bound prints the whole number and says the bound is unknown' {
    $expected = '42 ' + $degreeSign + 'C ' + $plusMinusSign + ' -- (accuracy not stated by source)'
    Assert-Equal $expected (Format-HouseCelsiusText -Celsius 41.85 -StepC 1 -Reason 'accuracy not stated by source')
}

Test-Case 'Format-HouseCelsiusText: a null value prints -- with its reason, never 0' {
    Assert-Equal '-- (sensor did not answer)' (Format-HouseCelsiusText -Celsius $null -Reason 'sensor did not answer')
    Assert-Equal '-- (sensor did not answer)' (Format-HouseCelsiusText -Celsius $null -UncertaintyC 0.1 -StepC 1 -Reason 'sensor did not answer')
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
