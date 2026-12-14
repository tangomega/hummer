<#
Script: 02-since-breakfast/tests/HouseService.Tests.ps1
What it does:
  Offline tests for HouseService.ps1: a tick with injected readings and an injected clock stamp
  appends to the ledger with the stamp copied onto every row, keeps unknown bounds as null,
  measures repeatability only from the ledger's own quiet hours, writes texts only to the local
  outbox file, and keeps rule state between ticks. Everything happens in a temporary folder.
Inputs:
  Hand-built readings and stamps; no sensor, network or live clock.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; seconds.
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
. (Join-Path $chapterDir 'TextRules.ps1')
. (Join-Path $chapterDir 'SourceRegistry.ps1')
. (Join-Path $chapterDir 'HouseService.ps1')

Reset-TestSuite

$Script:TestRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-service-test-' + [Guid]::NewGuid().ToString('N'))

function New-TestStamp {
    <# A Build-HonestNow-shaped stamp. Bound $null or '--' means unknown. #>
    param([DateTime]$Utc, $Bound = 0.03)
    return [ordered]@{ utc = $Utc.ToString('yyyy-MM-ddTHH:mm:ss.ffZ'); uncertainty_s = $Bound; uncertainty_reason = $(if ($null -eq $Bound -or $Bound -is [string]) { 'offline' } else { '' }); source = 'test clock'; label = 'M' }
}

function New-TestKitchen {
    <# One fixture kitchen reading at a UTC instant. #>
    param([DateTime]$Utc, [double]$Celsius)
    return (New-HouseReading -Room 'kitchen' -Sensor 'test0' -Quantity 'air' -Celsius $Celsius -UncertaintyC 0.3 -UncertaintyReason '' -StepC 0.01 -Label 'M' -Source 'test' -Kind 'live' -ObservedUtc $Utc)
}

function Get-TestLocalUtc {
    <# A UTC instant for a local wall-clock time on 2026-01-13 (no daylight-saving change nearby). #>
    param([int]$Hour, [int]$Minute, [int]$DayOffset = 0)
    $localValue = [DateTime]::SpecifyKind(([DateTime]'2026-01-13').AddDays($DayOffset).AddHours($Hour).AddMinutes($Minute), [System.DateTimeKind]::Local)
    return $localValue.ToUniversalTime()
}

try {
    Test-Case 'a tick appends readings with the clock stamp on every row' {
        $root = Join-Path $Script:TestRoot 'one'
        $tickUtc = Get-TestLocalUtc -Hour 9 -Minute 0
        $tick = Invoke-HouseServiceTick -Root $root -Readings @((New-TestKitchen -Utc $tickUtc -Celsius 20.5)) -Stamp (New-TestStamp -Utc $tickUtc) -NowUtc $tickUtc
        Assert-Equal 1 $tick.appended
        $rows = @((Get-LedgerReadings -Root (Join-Path $root 'ledger') -Kind 'live' -FromUtc $tickUtc.AddHours(-1) -ToUtc $tickUtc.AddHours(1)).readings)
        Assert-Equal 1 $rows.Count
        Assert-Equal 'test clock' ([string]$rows[0].clock_source)
        Assert-Equal 0.03 ([double]$rows[0].clock_uncertainty_s)
        Assert-Equal 20.5 ([double]$rows[0].celsius)
    }

    Test-Case 'a failed source with no observation time is filed at the tick time, not a crash' {
        $root = Join-Path $Script:TestRoot 'failed'
        $tickUtc = Get-TestLocalUtc -Hour 9 -Minute 0
        $failed = New-HouseReading -Room 'outside' -Sensor 'nws' -Quantity 'outside air' -Reason 'weather service not reachable' -Label 'S' -Source 'weather.gov' -Kind 'live'
        $tick = Invoke-HouseServiceTick -Root $root -Readings @($failed) -Stamp (New-TestStamp -Utc $tickUtc) -NowUtc $tickUtc
        Assert-Equal 1 $tick.appended
        $rows = @((Get-LedgerReadings -Root (Join-Path $root 'ledger') -Kind 'live' -FromUtc $tickUtc.AddHours(-1) -ToUtc $tickUtc.AddHours(1)).readings)
        Assert-Equal 1 $rows.Count
        Assert-True ($null -eq $rows[0].celsius) 'still no value'
        Assert-Equal 'weather service not reachable' ([string]$rows[0].reason)
    }

    Test-Case 'an unknown clock bound is stored as null with its reason, never 0' {
        $root = Join-Path $Script:TestRoot 'two'
        $tickUtc = Get-TestLocalUtc -Hour 9 -Minute 0
        $null = Invoke-HouseServiceTick -Root $root -Readings @((New-TestKitchen -Utc $tickUtc -Celsius 20.5)) -Stamp (New-TestStamp -Utc $tickUtc -Bound '--') -NowUtc $tickUtc
        $rows = @((Get-LedgerReadings -Root (Join-Path $root 'ledger') -Kind 'live' -FromUtc $tickUtc.AddHours(-1) -ToUtc $tickUtc.AddHours(1)).readings)
        Assert-True ($null -eq $rows[0].clock_uncertainty_s) 'null bound'
        Assert-Equal 'offline' ([string]$rows[0].clock_reason)
    }

    Test-Case 'with no quiet-hour history there is no bound, so no text is written and the skip says why' {
        $root = Join-Path $Script:TestRoot 'three'
        $config = [ordered]@{ breakfast_local = '08:15' }
        $null = Invoke-HouseServiceTick -Root $root -Config $config -Readings @((New-TestKitchen -Utc (Get-TestLocalUtc -Hour 8 -Minute 10) -Celsius 21.0)) -Stamp (New-TestStamp -Utc (Get-TestLocalUtc -Hour 8 -Minute 10)) -NowUtc (Get-TestLocalUtc -Hour 8 -Minute 10)
        $tick = Invoke-HouseServiceTick -Root $root -Config $config -Readings @((New-TestKitchen -Utc (Get-TestLocalUtc -Hour 11 -Minute 0) -Celsius 17.0)) -Stamp (New-TestStamp -Utc (Get-TestLocalUtc -Hour 11 -Minute 0)) -NowUtc (Get-TestLocalUtc -Hour 11 -Minute 0)
        Assert-Equal 0 @($tick.texts).Count
        Assert-True (@($tick.skipped | Where-Object { $_.reason -match 'no repeatability bound' }).Count -ge 1) 'skip reason recorded'
        Assert-False (Test-Path -LiteralPath $tick.outbox_path) 'no outbox file when there is nothing to write'
    }

    Test-Case 'quiet hours in the ledger give a bound; a large change then writes one text to the local outbox only' {
        $root = Join-Path $Script:TestRoot 'four'
        $config = [ordered]@{ breakfast_local = '08:15' }
        # Quiet night 01:00-04:55 at 5-minute steps (48 readings, 47 differences of 0.01 C alternating).
        $night = New-Object System.Collections.Generic.List[object]
        for ($stepIndex = 0; $stepIndex -lt 48; $stepIndex++) {
            $night.Add((New-TestKitchen -Utc (Get-TestLocalUtc -Hour 1 -Minute (5 * $stepIndex)) -Celsius (20.0 + 0.01 * ($stepIndex % 2))))
        }
        $null = Invoke-HouseServiceTick -Root $root -Config $config -Readings $night.ToArray() -Stamp (New-TestStamp -Utc (Get-TestLocalUtc -Hour 5 -Minute 0)) -NowUtc (Get-TestLocalUtc -Hour 5 -Minute 0)
        $null = Invoke-HouseServiceTick -Root $root -Config $config -Readings @((New-TestKitchen -Utc (Get-TestLocalUtc -Hour 8 -Minute 10) -Celsius 21.0)) -Stamp (New-TestStamp -Utc (Get-TestLocalUtc -Hour 8 -Minute 10)) -NowUtc (Get-TestLocalUtc -Hour 8 -Minute 10)
        $tick = Invoke-HouseServiceTick -Root $root -Config $config -Readings @((New-TestKitchen -Utc (Get-TestLocalUtc -Hour 11 -Minute 0) -Celsius 18.0)) -Stamp (New-TestStamp -Utc (Get-TestLocalUtc -Hour 11 -Minute 0)) -NowUtc (Get-TestLocalUtc -Hour 11 -Minute 0)
        $breakfastTexts = @($tick.texts | Where-Object { $_.rule -eq 'breakfast-change' })
        Assert-Equal 1 $breakfastTexts.Count 'one breakfast-change text'
        Assert-Match ([string]$breakfastTexts[0].text) 'kitchen: 3\.00 .C colder than at 08:10 . 0\.04 .C'
        $outbox = @(Read-TextOutbox -Path $tick.outbox_path)
        Assert-True ($outbox.Count -ge 1) 'written to the outbox file'
        Assert-True ($tick.outbox_path.StartsWith($root)) 'the outbox is under the service folder'
        $again = Invoke-HouseServiceTick -Root $root -Config $config -Readings @((New-TestKitchen -Utc (Get-TestLocalUtc -Hour 11 -Minute 10) -Celsius 18.0)) -Stamp (New-TestStamp -Utc (Get-TestLocalUtc -Hour 11 -Minute 10)) -NowUtc (Get-TestLocalUtc -Hour 11 -Minute 10)
        Assert-Equal 0 @($again.texts | Where-Object { $_.rule -eq 'breakfast-change' }).Count 'state kept: once per day'
    }

    Test-Case 'live reading from registry skips plugins that are not live or not available' {
        $registry = @(
            [ordered]@{ name = 'Replay'; info = [ordered]@{ kind = 'replay' }; available = $true },
            [ordered]@{ name = 'Sht45'; info = [ordered]@{ kind = 'live' }; available = $false },
            [ordered]@{ name = 'Broken'; info = $null; available = $false }
        )
        Assert-Equal 0 @(Read-HouseServiceLiveReadings -Registry $registry).Count
    }

    Test-Case 'live reading passes -Room from config.rooms.<PluginName> when the plugin Read- function takes -Room' {
        function Read-FakeSource {
            param([string]$Room = 'default-room')
            return @(New-HouseReading -Room $Room -Sensor 'fake0' -Quantity 'air' -Celsius 21.0 -UncertaintyC 0.3 -StepC 0.01 -Label 'M' -Source 'fake' -Kind 'live' -ObservedUtc (Get-TestLocalUtc -Hour 9 -Minute 0))
        }
        $registry = @([ordered]@{ name = 'Fake'; info = [ordered]@{ kind = 'live' }; available = $true })
        $config = [ordered]@{ rooms = [ordered]@{ Fake = 'kitchen' } }
        $readings = @(Read-HouseServiceLiveReadings -Registry $registry -Config $config)
        Assert-Equal 1 $readings.Count
        Assert-Equal 'kitchen' ([string]$readings[0].room)
        $withoutRoom = @(Read-HouseServiceLiveReadings -Registry $registry -Config ([ordered]@{}))
        Assert-Equal 'default-room' ([string]$withoutRoom[0].room)
    }

    Test-Case 'tick with -Offline leaves out registry entries named WeatherGov and Peer' {
        $root = Join-Path $Script:TestRoot 'offline-filter'
        $tickUtc = Get-TestLocalUtc -Hour 9 -Minute 0
        $called = New-Object System.Collections.Generic.List[string]
        function Get-SourceRegistry {
            return @(
                [ordered]@{ name = 'WeatherGov'; info = [ordered]@{ kind = 'live' }; available = $true },
                [ordered]@{ name = 'Peer'; info = [ordered]@{ kind = 'live' }; available = $true },
                [ordered]@{ name = 'FakeLocal'; info = [ordered]@{ kind = 'live' }; available = $true }
            )
        }
        function Read-WeatherGovSource { $called.Add('WeatherGov'); return @() }
        function Read-PeerSource { $called.Add('Peer'); return @() }
        function Read-FakeLocalSource { $called.Add('FakeLocal'); return @((New-TestKitchen -Utc $tickUtc -Celsius 20.5)) }
        $tick = Invoke-HouseServiceTick -Root $root -Stamp (New-TestStamp -Utc $tickUtc) -NowUtc $tickUtc -Offline
        Assert-Equal 1 $tick.appended
        Assert-Equal 1 $called.Count
        Assert-Equal 'FakeLocal' ([string]$called[0])
        Assert-False ($called.Contains('WeatherGov')) 'WeatherGov not read under -Offline'
        Assert-False ($called.Contains('Peer')) 'Peer not read under -Offline'
    }

    Test-Case 'service sources are 7-bit ASCII and make no network call of their own' {
        foreach ($fileName in @('HouseService.ps1', 'since-breakfast-service.ps1')) {
            $sourceText = [System.IO.File]::ReadAllText((Join-Path $chapterDir $fileName))
            foreach ($character in $sourceText.ToCharArray()) { if ([int]$character -gt 127) { throw ($fileName + ' has a non-ASCII character') } }
            Assert-NotMatch $sourceText '(?i)Invoke-WebRequest|Invoke-RestMethod|Send-MailMessage|smtp|twilio' ($fileName + ' sends nothing')
        }
    }
} finally {
    if (Test-Path -LiteralPath $Script:TestRoot) { Remove-Item -LiteralPath $Script:TestRoot -Recurse -Force }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
