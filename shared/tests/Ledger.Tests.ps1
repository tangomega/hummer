<#
Script: shared/tests/Ledger.Tests.ps1
What it does:
  Offline tests for shared/Ledger.ps1: append then read back with identical fields in both
  PowerShell engines (including the exact 'Z' text of observed_utc, which PowerShell 7 turns
  into a DateTime while parsing and Ledger.ps1 turns back), the split into one file per UTC day,
  separate folders per kind, refusal of replay rows, refusal of rows with no observed_utc,
  skipping and counting of lines that do not parse, and inclusive query bounds.
Inputs:
  Hand-written readings with fixed UTC instants. Every ledger lives in a fresh folder under the
  system temp folder, removed again when the file ends. Never touches the network, a sensor,
  or the live clock.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and the exit code (0 pass, 3 fail).
Units:
  Times are ISO-8601 UTC text ending in 'Z' with millisecond digits ('yyyy-MM-ddTHH:mm:ss.fffZ').
  Temperatures in degrees Celsius.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $sharedDir 'Ledger.ps1')

Reset-TestSuite

# One base folder per run, so a crashed earlier run can never leak rows into this one.
$ledgerTestBase = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-ledger-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Force -Path $ledgerTestBase | Out-Null

$Script:LedgerTestCounter = 0
$Script:LedgerTestUtf8 = New-Object System.Text.UTF8Encoding($false)

function New-LedgerTestRoot {
    <#
    What it does:
      Makes a fresh, empty ledger root inside the run's temp base folder.
    Inputs:
      none.
    Outputs:
      [string] path of the new empty folder.
    #>
    $Script:LedgerTestCounter++
    $rootPath = Join-Path $ledgerTestBase ('root' + $Script:LedgerTestCounter)
    New-Item -ItemType Directory -Force -Path $rootPath | Out-Null
    return $rootPath
}

function New-LedgerTestInstant {
    <#
    What it does:
      Builds a UTC DateTime from parts (Kind Utc, so no local-time conversion can creep in).
    Inputs:
      Year, Month, Day, Hour, Minute, Second, Millisecond [int].
    Outputs:
      [DateTime] with Kind Utc.
    #>
    param(
        [int]$Year = 2026, [int]$Month = 12, [int]$Day = 14,
        [int]$Hour = 0, [int]$Minute = 0, [int]$Second = 0, [int]$Millisecond = 0
    )
    return (New-Object DateTime($Year, $Month, $Day, $Hour, $Minute, $Second, $Millisecond, [DateTimeKind]::Utc))
}

function New-LedgerTestReading {
    <#
    What it does:
      Builds a reading shaped like New-HouseReading's output (same keys, same order), without
      needing chapter 2's code: Ledger.ps1 only needs 'kind' and 'observed_utc'.
    Inputs:
      Kind [string], ObservedUtcText [string] ending in 'Z', Celsius [double or null], Room [string].
    Outputs:
      Ordered hashtable.
    #>
    param(
        [string]$Kind = 'live',
        [string]$ObservedUtcText = '2026-12-14T08:15:00.123Z',
        $Celsius = 21.437,
        [string]$Room = 'kitchen'
    )
    return [ordered]@{
        room               = $Room
        sensor             = 'T1'
        quantity           = 'air'
        celsius            = $Celsius
        uncertainty_c      = 0.1
        uncertainty_reason = ''
        reason             = ''
        step_c             = $null
        label              = 'M'
        source             = 'unit test'
        inputs             = @('a', 'b')
        kind               = $Kind
        observed_utc       = $ObservedUtcText
        recorded_local     = ''
        note               = 'quote " and backslash \ and slash /'
    }
}

try {

    Test-Case 'append then read back: every field comes back identical' {
        $root = New-LedgerTestRoot
        $written = New-LedgerTestReading
        $appended = Add-LedgerReadings -Root $root -Readings @($written)
        Assert-Equal 1 $appended
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        Assert-Equal 0 $result.skipped_lines
        Assert-Equal 1 $result.readings.Count
        $back = $result.readings[0]
        Assert-Equal ($written.Keys -join ',') ($back.Keys -join ',') 'key order'
        foreach ($keyName in @('room', 'sensor', 'quantity', 'uncertainty_c', 'uncertainty_reason', 'reason', 'label', 'source', 'kind', 'recorded_local', 'note')) {
            Assert-Equal $written[$keyName] $back[$keyName] $keyName
        }
        Assert-Equal 21.437 $back.celsius 'celsius'
        Assert-True ($null -eq $back.step_c) 'step_c stays null'
        Assert-Equal 2 @($back.inputs).Count 'inputs count'
        Assert-Equal 'a,b' (@($back.inputs) -join ',') 'inputs'
    }

    Test-Case 'observed_utc comes back as the exact same Z string (pwsh DateTime parsing is undone)' {
        $root = New-LedgerTestRoot
        $stampText = '2026-12-14T08:15:00.123Z'
        Add-LedgerReadings -Root $root -Readings @((New-LedgerTestReading -ObservedUtcText $stampText)) | Out-Null
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        $back = $result.readings[0]
        Assert-True ($back.observed_utc -is [string]) ('observed_utc came back as ' + $back.observed_utc.GetType().Name)
        Assert-Equal $stampText $back.observed_utc
    }

    Test-Case 'a null celsius with its reason is stored and read back as null, not 0' {
        $root = New-LedgerTestRoot
        $gap = New-LedgerTestReading -Celsius $null
        $gap['reason'] = 'sensor did not answer'
        Add-LedgerReadings -Root $root -Readings @($gap) | Out-Null
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        Assert-True ($null -eq $result.readings[0].celsius) 'celsius must stay null'
        Assert-Equal 'sensor did not answer' $result.readings[0].reason
    }

    Test-Case 'append order is read order, and several readings go in one call' {
        $root = New-LedgerTestRoot
        $batch = @(
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T08:00:00.000Z' -Room 'first'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T07:00:00.000Z' -Room 'second'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T09:00:00.000Z' -Room 'third')
        )
        Assert-Equal 3 (Add-LedgerReadings -Root $root -Readings $batch)
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        Assert-Equal 'first,second,third' (@($result.readings | ForEach-Object { $_.room }) -join ',')
    }

    Test-Case 'an empty batch appends nothing and creates nothing' {
        $root = New-LedgerTestRoot
        Assert-Equal 0 (Add-LedgerReadings -Root $root -Readings @())
        Assert-Equal 0 @(Get-ChildItem -LiteralPath $root).Count
    }

    Test-Case 'file is UTF-8 without a byte-order mark, one line per reading, ending in a newline' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @((New-LedgerTestReading), (New-LedgerTestReading)) | Out-Null
        $filePath = Join-Path (Join-Path $root 'live') '2026-12-14.jsonl'
        $fileBytes = [System.IO.File]::ReadAllBytes($filePath)
        Assert-True (-not ($fileBytes.Length -ge 3 -and $fileBytes[0] -eq 0xEF -and $fileBytes[1] -eq 0xBB -and $fileBytes[2] -eq 0xBF)) 'no BOM'
        Assert-Equal 10 $fileBytes[$fileBytes.Length - 1] 'last byte is a newline'
        Assert-Equal 2 @([System.IO.File]::ReadAllLines($filePath)).Count
    }

    Test-Case 'day files split by UTC day at midnight, to the millisecond' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @(
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T23:59:59.999Z' -Room 'late'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-15T00:00:00.000Z' -Room 'early'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-15T00:00:00.001Z' -Room 'early2')
        ) | Out-Null
        $liveFolder = Join-Path $root 'live'
        $dayOne = Join-Path $liveFolder '2026-12-14.jsonl'
        $dayTwo = Join-Path $liveFolder '2026-12-15.jsonl'
        Assert-True (Test-Path -LiteralPath $dayOne) 'day one file exists'
        Assert-True (Test-Path -LiteralPath $dayTwo) 'day two file exists'
        Assert-Equal 1 @([System.IO.File]::ReadAllLines($dayOne)).Count 'day one lines'
        Assert-Equal 2 @([System.IO.File]::ReadAllLines($dayTwo)).Count 'day two lines'
        Assert-Equal 2 @(Get-ChildItem -LiteralPath $liveFolder -Filter '*.jsonl').Count
    }

    Test-Case 'Get-LedgerFilePath names <root>/<kind>/<utc day>.jsonl from text or DateTime' {
        $root = New-LedgerTestRoot
        $fromText = Get-LedgerFilePath -Root $root -Kind 'live' -ObservedUtc '2026-01-02T03:04:05.000Z'
        $fromInstant = Get-LedgerFilePath -Root $root -Kind 'live' -ObservedUtc (New-LedgerTestInstant -Year 2026 -Month 1 -Day 2 -Hour 3)
        $expected = Join-Path (Join-Path $root 'live') '2026-01-02.jsonl'
        Assert-Equal $expected $fromText 'from text'
        Assert-Equal $expected $fromInstant 'from DateTime'
        Assert-False (Test-Path -LiteralPath (Join-Path $root 'live')) 'path lookup creates nothing'
    }

    Test-Case 'kind folders are kept apart: live and fixture never mix' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @(
            (New-LedgerTestReading -Kind 'live' -Room 'live room'),
            (New-LedgerTestReading -Kind 'fixture' -Room 'fixture room')
        ) | Out-Null
        Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $root 'live') '2026-12-14.jsonl')) 'live file'
        Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $root 'fixture') '2026-12-14.jsonl')) 'fixture file'
        $fromInstant = New-LedgerTestInstant -Hour 0
        $toInstant = New-LedgerTestInstant -Hour 23
        $liveResult = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc $fromInstant -ToUtc $toInstant
        $fixtureResult = Get-LedgerReadings -Root $root -Kind 'fixture' -FromUtc $fromInstant -ToUtc $toInstant
        Assert-Equal 1 $liveResult.readings.Count 'live count'
        Assert-Equal 'live room' $liveResult.readings[0].room
        Assert-Equal 1 $fixtureResult.readings.Count 'fixture count'
        Assert-Equal 'fixture room' $fixtureResult.readings[0].room
        $replayResult = Get-LedgerReadings -Root $root -Kind 'replay' -FromUtc $fromInstant -ToUtc $toInstant
        Assert-Equal 0 $replayResult.readings.Count 'replay folder is empty'
        Assert-Equal 0 $replayResult.files.Count 'replay has no files'
    }

    Test-Case 'replay rows are refused with an error and nothing is written' {
        $root = New-LedgerTestRoot
        $replayRow = New-LedgerTestReading -Kind 'replay'
        $replayRow['recorded_local'] = '2016-01-12 07:00:00'
        Assert-Throws -Body { Add-LedgerReadings -Root $root -Readings @($replayRow) } -Pattern 'replay readings are not written'
        Assert-False (Test-Path -LiteralPath (Join-Path $root 'replay')) 'no replay folder'
        Assert-Equal 0 @(Get-ChildItem -LiteralPath $root).Count 'ledger root stays empty'
    }

    Test-Case 'a reading with no observed_utc is refused (missing, empty, and blank)' {
        $root = New-LedgerTestRoot
        $missing = New-LedgerTestReading
        $missing.Remove('observed_utc')
        Assert-Throws -Body { Add-LedgerReadings -Root $root -Readings @($missing) } -Pattern 'needs observed_utc'
        $nullStamp = New-LedgerTestReading
        $nullStamp['observed_utc'] = $null
        Assert-Throws -Body { Add-LedgerReadings -Root $root -Readings @($nullStamp) } -Pattern 'needs observed_utc'
        $blankStamp = New-LedgerTestReading
        $blankStamp['observed_utc'] = '   '
        Assert-Throws -Body { Add-LedgerReadings -Root $root -Readings @($blankStamp) } -Pattern 'needs observed_utc'
        Assert-Equal 0 @(Get-ChildItem -LiteralPath $root).Count 'ledger root stays empty'
    }

    Test-Case 'corrupt lines are skipped and counted; good lines around them still come back' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @((New-LedgerTestReading -ObservedUtcText '2026-12-14T08:00:00.000Z' -Room 'before')) | Out-Null
        $filePath = Join-Path (Join-Path $root 'live') '2026-12-14.jsonl'
        # One line of plain garbage and one line cut off mid-write, as a power cut would leave it.
        [System.IO.File]::AppendAllText($filePath, "this is not json {`n", $Script:LedgerTestUtf8)
        [System.IO.File]::AppendAllText($filePath, '{"kind":"live","observed_utc":"2026-12-14T0' + "`n", $Script:LedgerTestUtf8)
        # A line that is valid JSON but has no observed_utc is skipped and counted as well.
        [System.IO.File]::AppendAllText($filePath, '{"a":1}' + "`n", $Script:LedgerTestUtf8)
        Add-LedgerReadings -Root $root -Readings @((New-LedgerTestReading -ObservedUtcText '2026-12-14T09:00:00.000Z' -Room 'after')) | Out-Null
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        Assert-Equal 3 $result.skipped_lines 'skipped'
        Assert-Equal 'before,after' (@($result.readings | ForEach-Object { $_.room }) -join ',')
    }

    Test-Case 'blank lines are ignored and are not counted as corrupt' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @((New-LedgerTestReading)) | Out-Null
        $filePath = Join-Path (Join-Path $root 'live') '2026-12-14.jsonl'
        [System.IO.File]::AppendAllText($filePath, "`n   `n", $Script:LedgerTestUtf8)
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        Assert-Equal 0 $result.skipped_lines
        Assert-Equal 1 $result.readings.Count
    }

    Test-Case 'query window bounds are inclusive at both ends, exclusive just outside' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @(
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T08:00:00.000Z' -Room 'r08'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T09:00:00.000Z' -Room 'r09'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T10:00:00.000Z' -Room 'r10')
        ) | Out-Null
        $eight = New-LedgerTestInstant -Hour 8
        $nine = New-LedgerTestInstant -Hour 9
        $ten = New-LedgerTestInstant -Hour 10
        $both = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc $eight -ToUtc $ten
        Assert-Equal 'r08,r09,r10' (@($both.readings | ForEach-Object { $_.room }) -join ',') 'both ends included'
        $afterFirst = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 8 -Millisecond 1) -ToUtc $ten
        Assert-Equal 'r09,r10' (@($afterFirst.readings | ForEach-Object { $_.room }) -join ',') 'one ms after the first excludes it'
        $beforeLast = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc $eight -ToUtc (New-LedgerTestInstant -Hour 9 -Minute 59 -Second 59 -Millisecond 999)
        Assert-Equal 'r08,r09' (@($beforeLast.readings | ForEach-Object { $_.room }) -join ',') 'one ms before the last excludes it'
        $single = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc $nine -ToUtc $nine
        Assert-Equal 'r09' (@($single.readings | ForEach-Object { $_.room }) -join ',') 'a zero-width window holds the exact instant'
    }

    Test-Case 'query across several days reads each day file in order and lists the files used' {
        $root = New-LedgerTestRoot
        Add-LedgerReadings -Root $root -Readings @(
            (New-LedgerTestReading -ObservedUtcText '2026-12-13T23:00:00.000Z' -Room 'd13'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-14T12:00:00.000Z' -Room 'd14'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-16T01:00:00.000Z' -Room 'd16'),
            (New-LedgerTestReading -ObservedUtcText '2026-12-17T01:00:00.000Z' -Room 'd17')
        ) | Out-Null
        # The 15th has no file: a missing day is simply empty, not an error.
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Day 13 -Hour 12) -ToUtc (New-LedgerTestInstant -Day 16 -Hour 12)
        Assert-Equal 'd13,d14,d16' (@($result.readings | ForEach-Object { $_.room }) -join ',')
        Assert-Equal 3 $result.files.Count 'files used'
        Assert-Equal 0 $result.skipped_lines
    }

    Test-Case 'a query on an empty ledger returns no readings, no files, no skipped lines' {
        $root = New-LedgerTestRoot
        $result = Get-LedgerReadings -Root $root -Kind 'live' -FromUtc (New-LedgerTestInstant -Hour 0) -ToUtc (New-LedgerTestInstant -Hour 23)
        Assert-Equal 0 $result.readings.Count
        Assert-Equal 0 $result.files.Count
        Assert-Equal 0 $result.skipped_lines
    }

} finally {
    # The ledger root lives in the temp folder only; remove it even when a test above threw.
    if (Test-Path -LiteralPath $ledgerTestBase) {
        Remove-Item -LiteralPath $ledgerTestBase -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
