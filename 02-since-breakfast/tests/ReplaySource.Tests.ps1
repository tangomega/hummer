<#
Script: 02-since-breakfast/tests/ReplaySource.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/sources/ReplaySource.ps1 on a 40-row slice of the real
  UCI recording (fixtures/replay-slice.csv, verbatim rows) and the same slice with one blanked
  cell (fixtures/replay-slice-gap.csv). Checks window selection (inclusive both ends), ten
  readings per row, label S, kind replay, recorded local time kept as text, the absolute bound
  being null with its reason, a blank cell reading as an unknown value with a reason (never a
  number), the binary search edge cases, the span, the source description, and that the real
  data file is present with 19,735 data rows and the expected header.
Inputs:
  fixtures/replay-slice.csv, fixtures/replay-slice-gap.csv, and (read only, line by line, never
  parsed whole) data/replay/uci-appliances-energy-2016.csv. Never touches a sensor, the live
  clock, or the network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and the exit code (0 pass, 3 fail).
Units:
  Degrees Celsius as recorded. Times are the recording's own local wall-clock text
  'yyyy-MM-dd HH:mm:ss'; the source states no time zone, so none is applied here either.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixtureDir = Join-Path $PSScriptRoot 'fixtures'
$slicePath = Join-Path $fixtureDir 'replay-slice.csv'
$gapPath = Join-Path $fixtureDir 'replay-slice-gap.csv'
$realDataPath = Join-Path (Join-Path (Join-Path $appDir 'data') 'replay') 'uci-appliances-energy-2016.csv'

. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HouseReading.ps1')
. (Join-Path (Join-Path $appDir 'sources') 'ReplaySource.ps1')

Reset-TestSuite

# The same header the real file has; the slice files must start with it (the loader reads line 1).
$expectedHeader = 'date,T1,T2,T3,T4,T5,T6,T7,T8,T9,T_out'

function ConvertTo-LocalTime {
    <#
    What it does:
      Parses the recording's own wall-clock text into a DateTime (Kind Unspecified, no zone).
    Inputs:
      Text [string] 'yyyy-MM-dd HH:mm:ss'.
    Outputs:
      [DateTime]
    #>
    param([Parameter(Mandatory = $true)][string]$Text)
    return [DateTime]::ParseExact($Text, 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture)
}

function Get-RoomList {
    <# Joins the room of each reading with commas, in order, for one-line comparisons. #>
    param($Readings)
    return (@($Readings | ForEach-Object { $_.room }) -join ',')
}

# ---- fixture sanity ------------------------------------------------------------------------

Test-Case 'fixtures: both slices have the header on line 1 and 40 data rows, 10-minute steps' {
    foreach ($fixtureFile in @($slicePath, $gapPath)) {
        $fixtureLines = [System.IO.File]::ReadAllLines($fixtureFile)
        Assert-Equal $expectedHeader $fixtureLines[0] 'header'
        Assert-Equal 41 $fixtureLines.Count 'line count'
        Assert-Equal '2016-01-12 07:00:00' $fixtureLines[1].Substring(0, 19) 'first row'
        Assert-Equal '2016-01-12 13:30:00' $fixtureLines[40].Substring(0, 19) 'last row'
    }
}

Test-Case 'fixtures: slice rows are verbatim lines of the real data file; the gap file differs by one cell' {
    $realLineSet = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($realLine in [System.IO.File]::ReadAllLines($realDataPath)) { [void]$realLineSet.Add($realLine) }
    $sliceLines = [System.IO.File]::ReadAllLines($slicePath)
    $gapLines = [System.IO.File]::ReadAllLines($gapPath)
    $differingLines = 0
    for ($lineIndex = 0; $lineIndex -lt $sliceLines.Count; $lineIndex++) {
        Assert-True $realLineSet.Contains($sliceLines[$lineIndex]) ("slice line " + ($lineIndex + 1) + ' is not a line of the real file')
        if ($sliceLines[$lineIndex] -ne $gapLines[$lineIndex]) {
            $differingLines++
            Assert-Equal '2016-01-12 07:50:00,19.7900,19.1000,,19.1667,18.1000,5.0000,17.7900,18.8567,17.1500,5.1000' $gapLines[$lineIndex] 'blanked row'
        }
    }
    Assert-Equal 1 $differingLines 'lines that differ'
}

# ---- Read-ReplaySource ---------------------------------------------------------------------

Test-Case 'Read-ReplaySource: ten readings per row, window inclusive at both ends' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:20:00') -Path $slicePath)
    Assert-Equal 30 $readings.Count 'three rows of ten'
    $rowTimes = @($readings | ForEach-Object { $_.recorded_local } | Select-Object -Unique)
    Assert-Equal '2016-01-12 07:00:00,2016-01-12 07:10:00,2016-01-12 07:20:00' ($rowTimes -join ',')
}

Test-Case 'Read-ReplaySource: bounds between rows pick only the rows inside' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:05:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:25:00') -Path $slicePath)
    $rowTimes = @($readings | ForEach-Object { $_.recorded_local } | Select-Object -Unique)
    Assert-Equal '2016-01-12 07:10:00,2016-01-12 07:20:00' ($rowTimes -join ',')
    Assert-Equal 20 $readings.Count
}

Test-Case 'Read-ReplaySource: a zero-width window on one recorded time returns that one row' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 09:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 09:00:00') -Path $slicePath)
    Assert-Equal 10 $readings.Count
    Assert-Equal '2016-01-12 09:00:00' $readings[0].recorded_local
}

Test-Case 'Read-ReplaySource: a window between two rows returns nothing' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:01:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:09:00') -Path $slicePath)
    Assert-Equal 0 $readings.Count
}

Test-Case 'Read-ReplaySource: windows outside the recording return nothing; one that overlaps an edge returns the overlap' {
    $before = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 05:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 06:50:00') -Path $slicePath)
    Assert-Equal 0 $before.Count 'before the first row'
    $after = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 13:40:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 18:00:00') -Path $slicePath)
    Assert-Equal 0 $after.Count 'after the last row'
    $overlapStart = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 05:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:10:00') -Path $slicePath)
    Assert-Equal 20 $overlapStart.Count 'overlap at the start'
    $overlapEnd = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 13:20:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 20:00:00') -Path $slicePath)
    Assert-Equal 20 $overlapEnd.Count 'overlap at the end'
}

Test-Case 'Read-ReplaySource: the whole slice window gives 400 readings' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 00:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-13 00:00:00') -Path $slicePath)
    Assert-Equal 400 $readings.Count
}

Test-Case 'Read-ReplaySource: every reading is label S, kind replay, with the REPLAY source text and no UTC instant' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:10:00') -Path $slicePath)
    Assert-Equal 20 $readings.Count
    foreach ($reading in $readings) {
        Assert-Equal 'S' $reading.label ($reading.sensor + ' label')
        Assert-Equal 'replay' $reading.kind ($reading.sensor + ' kind')
        Assert-Match $reading.source '^REPLAY \. ' ($reading.sensor + ' source')
        Assert-Match $reading.source 'not this house' ($reading.sensor + ' source')
        Assert-True ($null -eq $reading.observed_utc) ($reading.sensor + ' must carry no UTC instant')
        Assert-Match $reading.recorded_local '^2016-01-12 07:[01]0:00$' ($reading.sensor + ' recorded_local')
    }
}

Test-Case 'Read-ReplaySource: recorded_local is kept as the recording''s own text, with no zone added' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -Path $slicePath)
    Assert-True ($readings[0].recorded_local -is [string]) 'recorded_local must be text'
    Assert-Equal '2016-01-12 07:00:00' $readings[0].recorded_local
    Assert-NotMatch $readings[0].recorded_local '[TZ+]' 'no zone marker'
}

Test-Case 'Read-ReplaySource: absolute bound is null, with the reason accuracy not stated by source' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -Path $slicePath)
    foreach ($reading in $readings) {
        Assert-True ($null -eq $reading.uncertainty_c) ($reading.sensor + ' bound must be null')
        Assert-Equal 'accuracy not stated by source' $reading.uncertainty_reason ($reading.sensor + ' reason')
    }
}

Test-Case 'Read-ReplaySource: first row values, rooms, quantities and order match the recording' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -Path $slicePath)
    Assert-Equal 'T1,T2,T3,T4,T5,T7,T8,T9,T6,T_out' (@($readings | ForEach-Object { $_.sensor }) -join ',') 'sensor order'
    Assert-Equal 'kitchen' $readings[0].room
    Assert-Equal 'air' $readings[0].quantity
    Assert-Equal 19.8233 $readings[0].celsius 'T1'
    Assert-Equal 'laundry room' $readings[2].room
    Assert-Equal 20.2 $readings[2].celsius 'T3'
    Assert-Equal 'parents room' $readings[7].room
    Assert-Equal 17.2 $readings[7].celsius 'T9'
    Assert-Equal 'outside, north side' $readings[8].room
    Assert-Equal 'outside air' $readings[8].quantity
    Assert-Equal 4.9 $readings[8].celsius 'T6'
    Assert-Equal 'airport station' $readings[9].room
    Assert-Equal 'outside air' $readings[9].quantity
    Assert-Equal 5.1 $readings[9].celsius 'T_out'
}

Test-Case 'Read-ReplaySource: no value in the clean slice is null' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 00:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-13 00:00:00') -Path $slicePath)
    $nullCount = @($readings | Where-Object { $null -eq $_.celsius }).Count
    Assert-Equal 0 $nullCount
}

Test-Case 'Read-ReplaySource: the Columns subset limits readings to those columns, in list order' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 07:10:00') -Columns @('T_out', 'T1') -Path $slicePath)
    Assert-Equal 4 $readings.Count
    Assert-Equal 'T1,T_out,T1,T_out' (@($readings | ForEach-Object { $_.sensor }) -join ',')
}

Test-Case 'Read-ReplaySource: a blank cell reads as a null celsius with a reason, never a number' {
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:40:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 08:00:00') -Path $gapPath)
    Assert-Equal 30 $readings.Count
    $gapReadings = @($readings | Where-Object { $null -eq $_.celsius })
    Assert-Equal 1 $gapReadings.Count 'exactly one unknown reading'
    $gap = $gapReadings[0]
    Assert-Equal 'T3' $gap.sensor
    Assert-Equal 'laundry room' $gap.room
    Assert-Equal '2016-01-12 07:50:00' $gap.recorded_local
    Assert-Equal 'no value in the recording' $gap.reason
    Assert-Equal 'S' $gap.label
    Assert-Equal 'replay' $gap.kind
    # The rest of that row, and the same cell one row earlier and later, are untouched.
    $sameRow = @($readings | Where-Object { $_.recorded_local -eq '2016-01-12 07:50:00' })
    Assert-Equal 10 $sameRow.Count
    Assert-Equal 9 @($sameRow | Where-Object { $null -ne $_.celsius }).Count 'other columns of the gap row'
    $neighbourT3 = @($readings | Where-Object { $_.sensor -eq 'T3' -and $null -ne $_.celsius })
    Assert-Equal 2 $neighbourT3.Count 'T3 on the neighbouring rows'
}

Test-Case 'ConvertFrom-ReplayCsvLines: a blank cell becomes NaN in the table, a filled one a number' {
    $table = Get-ReplaySourceTable -Path $gapPath
    Assert-Equal 40 $table.count
    Assert-True ([double]::IsNaN($table.columns['T3'][5])) 'T3 at row 5 is NaN'
    Assert-False ([double]::IsNaN($table.columns['T3'][4])) 'T3 at row 4 is a number'
    Assert-False ([double]::IsNaN($table.columns['T3'][6])) 'T3 at row 6 is a number'
    Assert-Equal '2016-01-12 07:50:00' $table.local[5]
}

Test-Case 'Read-ReplaySource: a missing file gives one unknown reading with the reason replay file missing' {
    $missingPath = Join-Path $fixtureDir 'no-such-replay-file.csv'
    $readings = @(Read-ReplaySource -FromLocal (ConvertTo-LocalTime '2016-01-12 07:00:00') -ToLocal (ConvertTo-LocalTime '2016-01-12 08:00:00') -Path $missingPath)
    Assert-Equal 1 $readings.Count
    Assert-True ($null -eq $readings[0].celsius) 'celsius must be null'
    Assert-Equal 'replay file missing' $readings[0].reason
    Assert-Equal 'replay' $readings[0].kind
    Assert-Equal '2016-01-12 07:00:00' $readings[0].recorded_local
}

# ---- Find-ReplayRowIndex -------------------------------------------------------------------

Test-Case 'Find-ReplayRowIndex: before the first row is -1' {
    $table = Get-ReplaySourceTable -Path $slicePath
    Assert-Equal -1 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 06:59:59'))
    Assert-Equal -1 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2015-01-01 00:00:00'))
}

Test-Case 'Find-ReplayRowIndex: an exact hit returns that row (first, middle, last)' {
    $table = Get-ReplaySourceTable -Path $slicePath
    Assert-Equal 0 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 07:00:00')) 'first'
    Assert-Equal 5 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 07:50:00')) 'middle'
    Assert-Equal 39 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 13:30:00')) 'last'
}

Test-Case 'Find-ReplayRowIndex: between rows returns the last row at or before; after the end returns the last row' {
    $table = Get-ReplaySourceTable -Path $slicePath
    Assert-Equal 0 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 07:09:59')) 'just before the second row'
    Assert-Equal 1 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 07:15:00')) 'halfway'
    Assert-Equal 5 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-01-12 07:59:59')) 'just before 08:00'
    Assert-Equal 39 (Find-ReplayRowIndex -Table $table -TargetLocal (ConvertTo-LocalTime '2016-12-31 00:00:00')) 'long after the end'
}

# ---- Get-ReplaySourceSpan, Get-ReplaySourceInfo, Get-ReplayColumnRoom ----------------------

Test-Case 'Get-ReplaySourceSpan: first and last recorded local times of the slice' {
    $span = Get-ReplaySourceSpan -Path $slicePath
    Assert-Equal (ConvertTo-LocalTime '2016-01-12 07:00:00') $span.first 'first'
    Assert-Equal (ConvertTo-LocalTime '2016-01-12 13:30:00') $span.last 'last'
}

Test-Case 'Get-ReplaySourceInfo: describes a replay, label S source with no stated bound' {
    $info = Get-ReplaySourceInfo
    Assert-Equal 'replay house' $info.name
    Assert-Equal 'replay' $info.kind
    Assert-Equal 'S' $info.label
    Assert-Equal 'air' $info.quantity
    Assert-True ($null -eq $info.bound) 'bound must be null'
    Assert-Equal 'accuracy not stated by source' $info.bound_source
    Assert-Equal 'windows,linux' (@($info.platforms) -join ',')
    Assert-Equal 'nothing' $info.needs
    Assert-Equal 10 @($info.rooms).Count 'rooms'
    Assert-Equal 'kitchen' @($info.rooms)[0]
    Assert-Match $info.cadence '10-minute' 'cadence'
    Assert-Match $info.source '^REPLAY \. ' 'source'
    Assert-Match $info.source 'CC BY 4\.0' 'source licence'
    Assert-Match $info.source 'not this house' 'source'
}

Test-Case 'Get-ReplayColumnRoom: known columns give room and quantity, unknown gives null' {
    $kitchen = Get-ReplayColumnRoom -Column 'T1'
    Assert-Equal 'kitchen' $kitchen.room
    Assert-Equal 'air' $kitchen.quantity
    $outside = Get-ReplayColumnRoom -Column 'T6'
    Assert-Equal 'outside air' $outside.quantity
    Assert-True ($null -eq (Get-ReplayColumnRoom -Column 'T99')) 'unknown column'
}

Test-Case 'Test-ReplaySourceAvailable: the real recording is present in the repo' {
    $availability = Test-ReplaySourceAvailable
    Assert-True $availability.available 'recording missing'
    Assert-Equal '' $availability.reason
}

# ---- the real data file --------------------------------------------------------------------

Test-Case 'real data file: expected header, 19,735 data rows, first and last timestamps' {
    $realLines = [System.IO.File]::ReadAllLines($realDataPath)
    Assert-Equal $expectedHeader $realLines[0] 'header'
    $dataRowCount = 0
    for ($lineIndex = 1; $lineIndex -lt $realLines.Count; $lineIndex++) {
        if (-not [string]::IsNullOrWhiteSpace($realLines[$lineIndex])) { $dataRowCount++ }
    }
    Assert-Equal 19735 $dataRowCount 'data rows'
    Assert-Equal '2016-01-11 17:00:00' $realLines[1].Substring(0, 19) 'first timestamp'
    Assert-Equal '2016-05-27 18:00:00' $realLines[$realLines.Count - 1].Substring(0, 19) 'last timestamp'
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
