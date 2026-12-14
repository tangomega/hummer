<#
Script: 02-since-breakfast/tests/LiveRoom.Tests.ps1
What it does:
  Offline tests for LiveRoom.ps1: the LIVE test room answers from a temporary ledger under the
  same breakfast rules as the replay rooms; no ledger, no breakfast reading and no quiet hours
  each give '--' with the reason; stated readings (weather, peers) are not part of the room.
Inputs:
  Hand-made readings written to a temporary ledger folder. No network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; local wall-clock times on 2026-01-13 (no daylight-saving change nearby).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'Ledger.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path $chapterDir 'Breakfast.ps1')
. (Join-Path $chapterDir 'LiveRoom.ps1')

Reset-TestSuite

$Script:TestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-liveroom-test-' + [Guid]::NewGuid().ToString('N'))

function Get-TestLocal {
    <# A local wall-clock time on 2026-01-13 (DayOffset moves the day). #>
    param([int]$Hour, [int]$Minute, [int]$DayOffset = 0)
    return [DateTime]::SpecifyKind(([DateTime]'2026-01-13').AddDays($DayOffset).AddHours($Hour).AddMinutes($Minute), [System.DateTimeKind]::Local)
}

function New-TestChip {
    <# One chip reading measured here at a local time. #>
    param([DateTime]$Local, [double]$Celsius, [string]$Label = 'M')
    return (New-HouseReading -Room 'laptop' -Sensor 'tz0' -Quantity 'chip' -Celsius $Celsius -UncertaintyReason 'accuracy not documented' -StepC 0.01 -Label $Label -Source 'test' -Kind 'live' -ObservedUtc ($Local.ToUniversalTime()))
}

try {
    Test-Case 'no ledger folder gives no sensors and says to start the service' {
        $room = Build-LiveRoom -LedgerRoot (Join-Path $Script:TestRoot 'none') -NowLocal (Get-TestLocal -Hour 12 -Minute 0) -BreakfastTime '08:15'
        Assert-Equal 0 @($room.sensors).Count
        Assert-Match $room.reason 'start since-breakfast-service'
        Assert-Equal 'LIVE . this machine . measured here, today' $room.line
    }

    Test-Case 'a ledger that starts after breakfast gives -- with the reason, never a number' {
        $root = Join-Path $Script:TestRoot 'late'
        $null = Add-LedgerReadings -Root $root -Readings @((New-TestChip -Local (Get-TestLocal -Hour 12 -Minute 40) -Celsius 45.0), (New-TestChip -Local (Get-TestLocal -Hour 12 -Minute 45) -Celsius 46.0))
        $room = Build-LiveRoom -LedgerRoot $root -NowLocal (Get-TestLocal -Hour 12 -Minute 46) -BreakfastTime '08:15'
        Assert-Equal 1 @($room.sensors).Count
        Assert-Equal '--' $room.sensors[0].answer.verdict
        Assert-Match $room.sensors[0].answer.text '^-- \(no reading at or before 08:15'
        Assert-Equal 2 $room.ledger_rows
    }

    Test-Case 'quiet hours and a breakfast reading give an answer with a measured bound' {
        $root = Join-Path $Script:TestRoot 'full'
        $rowList = New-Object System.Collections.Generic.List[object]
        # 01:00 to 05:00 every 5 minutes, alternating 40.00 / 40.02: a small measured spread.
        for ($step = 0; $step -le 48; $step++) {
            $rowList.Add((New-TestChip -Local ((Get-TestLocal -Hour 1 -Minute 0).AddMinutes(5 * $step)) -Celsius (40.0 + 0.02 * ($step % 2))))
        }
        $rowList.Add((New-TestChip -Local (Get-TestLocal -Hour 8 -Minute 10) -Celsius 41.0))
        $rowList.Add((New-TestChip -Local (Get-TestLocal -Hour 11 -Minute 55) -Celsius 46.0))
        # A stated reading in the same ledger is not part of the test room.
        $rowList.Add((New-HouseReading -Room 'outside' -Sensor 'nws:KXYZ' -Quantity 'outside air' -Celsius 3.0 -UncertaintyC 1.0 -Label 'S' -Source 'weather.gov' -Kind 'live' -ObservedUtc ((Get-TestLocal -Hour 11 -Minute 55).ToUniversalTime())))
        $null = Add-LedgerReadings -Root $root -Readings $rowList.ToArray()
        $room = Build-LiveRoom -LedgerRoot $root -NowLocal (Get-TestLocal -Hour 12 -Minute 0) -BreakfastTime '08:15'
        Assert-Equal 1 @($room.sensors).Count 'only the measured chip'
        Assert-Equal 'warmer' $room.sensors[0].answer.verdict
        Assert-True ($null -ne $room.sensors[0].answer.bound_c) 'bound measured from quiet hours'
        Assert-Match $room.sensors[0].answer.text 'warmer than at 08:10'
    }

    Test-Case 'live room source is 7-bit ASCII and has no default breakfast time' {
        $sourceText = [System.IO.File]::ReadAllText((Join-Path $chapterDir 'LiveRoom.ps1'))
        foreach ($character in $sourceText.ToCharArray()) { if ([int]$character -gt 127) { throw 'non-ASCII character' } }
        Assert-NotMatch $sourceText "BreakfastTime = '\d" 'no invented breakfast time'
    }
} finally {
    if (Test-Path -LiteralPath $Script:TestRoot) { Remove-Item -LiteralPath $Script:TestRoot -Recurse -Force }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
