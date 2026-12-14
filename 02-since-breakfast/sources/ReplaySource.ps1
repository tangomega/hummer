<#
Script: 02-since-breakfast/sources/ReplaySource.ps1
What it does:
  The replay source: a real recording of a real house, read back row by row. It is the UCI
  "appliances energy prediction" dataset (Candanedo, Feldheim and Deramaix 2017, CC BY 4.0,
  DOI 10.24432/C5VC8G), trimmed to its timestamp and temperature columns in
  02-since-breakfast/data/replay/uci-appliances-energy-2016.csv. It is never this house, and every
  reading it returns says so.
Inputs:
  The trimmed CSV (or lines of it, for tests), a window of recorded local times.
Outputs:
  A columnar table (times plus one array per column), and New-HouseReading hashtables with kind
  'replay', label 'S', and the recording's own local time.
Units:
  Degrees Celsius as recorded. Times are recorded local wall-clock values 'yyyy-MM-dd HH:mm:ss';
  the source states no time zone, so they are never converted to UTC.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
  The table is columnar (typed arrays) because building one hashtable per cell for 19,735 rows
  took about 17 s on PowerShell 7; typed arrays parse in about 2 s.
#>

$Script:ReplaySourceDataPath = Join-Path (Join-Path (Join-Path (Join-Path $PSScriptRoot '..') 'data') 'replay') 'uci-appliances-energy-2016.csv'

# Column to room, from the dataset's own variable list (UCI dataset 374, "Additional Variable
# Information"). T6 is a sensor outside the north side of the building; T_out comes from the
# Chievres airport weather station (hourly, interpolated by the dataset's authors).
$Script:ReplaySourceColumns = @(
    [ordered]@{ column = 'T1'; room = 'kitchen'; quantity = 'air'; sensor = 'T1' },
    [ordered]@{ column = 'T2'; room = 'living room'; quantity = 'air'; sensor = 'T2' },
    [ordered]@{ column = 'T3'; room = 'laundry room'; quantity = 'air'; sensor = 'T3' },
    [ordered]@{ column = 'T4'; room = 'office'; quantity = 'air'; sensor = 'T4' },
    [ordered]@{ column = 'T5'; room = 'bathroom'; quantity = 'air'; sensor = 'T5' },
    [ordered]@{ column = 'T7'; room = 'ironing room'; quantity = 'air'; sensor = 'T7' },
    [ordered]@{ column = 'T8'; room = 'teenager room 2'; quantity = 'air'; sensor = 'T8' },
    [ordered]@{ column = 'T9'; room = 'parents room'; quantity = 'air'; sensor = 'T9' },
    [ordered]@{ column = 'T6'; room = 'outside, north side'; quantity = 'outside air'; sensor = 'T6' },
    [ordered]@{ column = 'T_out'; room = 'airport station'; quantity = 'outside air'; sensor = 'T_out' }
)

$Script:ReplaySourceText = 'REPLAY . UCI appliances energy prediction, a low-energy house in Belgium, 2016 (Candanedo, Feldheim, Deramaix 2017, CC BY 4.0) . not this house'
$Script:ReplaySourceBoundReason = 'accuracy not stated by source'
$Script:ReplaySourceTableCache = $null
$Script:ReplaySourceLocalFormat = 'yyyy-MM-dd HH:mm:ss'

function Get-ReplaySourceInfo {
    <#
    What it does:
      Describes the replay source for the sensors page and the plugin registry.
    Inputs:
      none.
    Outputs:
      Ordered hashtable per sources/FORMAT.md.
    #>
    return [ordered]@{
        name         = 'replay house'
        kind         = 'replay'
        label        = 'S'
        quantity     = 'air'
        bound        = $null
        bound_source = $Script:ReplaySourceBoundReason
        platforms    = @('windows', 'linux')
        needs        = 'nothing'
        rooms        = @($Script:ReplaySourceColumns | ForEach-Object { $_.room })
        cadence      = '10-minute averages of about 3 samples each (UCI dataset page)'
        source       = $Script:ReplaySourceText
    }
}

function Test-ReplaySourceAvailable {
    <#
    What it does:
      Reports whether the trimmed recording is present.
    Inputs:
      none.
    Outputs:
      Ordered hashtable {available, reason}.
    #>
    if (Test-Path -LiteralPath $Script:ReplaySourceDataPath) {
        return [ordered]@{ available = $true; reason = '' }
    }
    return [ordered]@{ available = $false; reason = 'replay file missing' }
}

function ConvertFrom-ReplayCsvLines {
    <#
    What it does:
      Parses the trimmed CSV into a columnar table. A cell that does not parse becomes NaN, which
      every reader treats as a gap ('--'), never as a value.
    Inputs:
      Lines [string[]] - the CSV, header first.
    Outputs:
      Ordered hashtable {count, times [DateTime[]], local [string[]], columns {name = double[]}}.
    #>
    param([Parameter(Mandatory = $true)][string[]]$Lines)
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $commaSeparator = [char[]]@(',')
    $headerCells = $Lines[0].Split($commaSeparator)
    $rowCount = 0
    for ($lineIndex = 1; $lineIndex -lt $Lines.Count; $lineIndex++) {
        if (-not [string]::IsNullOrWhiteSpace($Lines[$lineIndex])) { $rowCount++ }
    }
    $timeArray = New-Object 'DateTime[]' $rowCount
    $localArray = New-Object 'string[]' $rowCount
    $columnArrays = New-Object 'double[][]' $headerCells.Count
    for ($columnIndex = 1; $columnIndex -lt $headerCells.Count; $columnIndex++) {
        $columnArrays[$columnIndex] = New-Object 'double[]' $rowCount
    }
    $rowIndex = 0
    for ($lineIndex = 1; $lineIndex -lt $Lines.Count; $lineIndex++) {
        $lineText = $Lines[$lineIndex]
        if ([string]::IsNullOrWhiteSpace($lineText)) { continue }
        $cells = $lineText.Split($commaSeparator)
        $localArray[$rowIndex] = $cells[0]
        $timeArray[$rowIndex] = [DateTime]::ParseExact($cells[0], $Script:ReplaySourceLocalFormat, $invariantCulture)
        for ($columnIndex = 1; $columnIndex -lt $headerCells.Count; $columnIndex++) {
            $parsedValue = [double]::NaN
            if ($columnIndex -lt $cells.Count) {
                $cellValue = 0.0
                if ([double]::TryParse($cells[$columnIndex], [System.Globalization.NumberStyles]::Float, $invariantCulture, [ref]$cellValue)) {
                    $parsedValue = $cellValue
                }
            }
            $columnArrays[$columnIndex][$rowIndex] = $parsedValue
        }
        $rowIndex++
    }
    $columnTable = @{}
    for ($columnIndex = 1; $columnIndex -lt $headerCells.Count; $columnIndex++) {
        $columnTable[$headerCells[$columnIndex]] = $columnArrays[$columnIndex]
    }
    return [ordered]@{ count = $rowCount; times = $timeArray; local = $localArray; columns = $columnTable }
}

function Get-ReplaySourceTable {
    <#
    What it does:
      Loads and caches the whole recording once per session (tests pass a small slice by Path).
    Inputs:
      Path [string] - optional CSV override.
    Outputs:
      The ConvertFrom-ReplayCsvLines table.
    #>
    param([string]$Path = '')
    if ([string]::IsNullOrWhiteSpace($Path)) {
        if ($null -eq $Script:ReplaySourceTableCache) {
            $Script:ReplaySourceTableCache = ConvertFrom-ReplayCsvLines -Lines ([System.IO.File]::ReadAllLines($Script:ReplaySourceDataPath))
        }
        return $Script:ReplaySourceTableCache
    }
    return (ConvertFrom-ReplayCsvLines -Lines ([System.IO.File]::ReadAllLines($Path)))
}

function Find-ReplayRowIndex {
    <#
    What it does:
      Binary search: the index of the last row at or before a local time, or -1 if none.
    Inputs:
      Table [hashtable], TargetLocal [DateTime].
    Outputs:
      [int]
    #>
    param([Parameter(Mandatory = $true)]$Table, [Parameter(Mandatory = $true)][DateTime]$TargetLocal)
    $lowIndex = 0
    $highIndex = $Table.count - 1
    $foundIndex = -1
    while ($lowIndex -le $highIndex) {
        $middleIndex = [int][Math]::Floor(($lowIndex + $highIndex) / 2)
        if ($Table.times[$middleIndex] -le $TargetLocal) {
            $foundIndex = $middleIndex
            $lowIndex = $middleIndex + 1
        } else {
            $highIndex = $middleIndex - 1
        }
    }
    return $foundIndex
}

function Build-ReplayReadings {
    <#
    What it does:
      Turns table rows FirstIndex..LastIndex into house readings, one per room per row. Absolute
      values carry no bound (the source states none), so they display as '--' with that reason;
      changes on one sensor get their bound from Breakfast.ps1's measured repeatability.
    Inputs:
      Table [hashtable], FirstIndex [int], LastIndex [int], Columns [string[]] - optional subset.
    Outputs:
      [object[]] New-HouseReading hashtables.
    #>
    param(
        [Parameter(Mandatory = $true)]$Table,
        [Parameter(Mandatory = $true)][int]$FirstIndex,
        [Parameter(Mandatory = $true)][int]$LastIndex,
        [string[]]$Columns = @()
    )
    $readingList = New-Object System.Collections.Generic.List[object]
    if ($FirstIndex -lt 0) { $FirstIndex = 0 }
    if ($LastIndex -ge $Table.count) { $LastIndex = $Table.count - 1 }
    for ($rowIndex = $FirstIndex; $rowIndex -le $LastIndex; $rowIndex++) {
        foreach ($columnInfo in $Script:ReplaySourceColumns) {
            if ($Columns.Count -gt 0 -and $Columns -notcontains $columnInfo.column) { continue }
            $celsiusValue = $null
            $missingReason = ''
            if ($Table.columns.ContainsKey($columnInfo.column) -and -not [double]::IsNaN($Table.columns[$columnInfo.column][$rowIndex])) {
                $celsiusValue = $Table.columns[$columnInfo.column][$rowIndex]
            } else {
                $missingReason = 'no value in the recording'
            }
            $readingList.Add((New-HouseReading -Room $columnInfo.room -Sensor $columnInfo.sensor -Quantity $columnInfo.quantity `
                        -Celsius $celsiusValue -UncertaintyReason $Script:ReplaySourceBoundReason -Reason $missingReason `
                        -Label 'S' -Source $Script:ReplaySourceText -Kind 'replay' -RecordedLocal ([string]$Table.local[$rowIndex])))
        }
    }
    return $readingList.ToArray()
}

function Read-ReplaySource {
    <#
    What it does:
      Returns replay readings for recorded local times from FromLocal to ToLocal (inclusive).
    Inputs:
      FromLocal [DateTime], ToLocal [DateTime], Columns [string[]] optional, Path [string] optional.
    Outputs:
      [object[]] readings; one reading with a reason if the file is missing.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$FromLocal,
        [Parameter(Mandatory = $true)][DateTime]$ToLocal,
        [string[]]$Columns = @(),
        [string]$Path = ''
    )
    try {
        $replayTable = Get-ReplaySourceTable -Path $Path
    } catch {
        return @(New-HouseReading -Room 'kitchen' -Sensor 'T1' -Quantity 'air' -Reason 'replay file missing' -Label 'S' `
                -Source $Script:ReplaySourceText -Kind 'replay' -RecordedLocal $FromLocal.ToString($Script:ReplaySourceLocalFormat, [System.Globalization.CultureInfo]::InvariantCulture))
    }
    $lastIndex = Find-ReplayRowIndex -Table $replayTable -TargetLocal $ToLocal
    $firstIndex = Find-ReplayRowIndex -Table $replayTable -TargetLocal $FromLocal
    if ($firstIndex -lt 0 -or $replayTable.times[$firstIndex] -lt $FromLocal) { $firstIndex++ }
    if ($lastIndex -lt $firstIndex) { return @() }
    return (Build-ReplayReadings -Table $replayTable -FirstIndex $firstIndex -LastIndex $lastIndex -Columns $Columns)
}

function Get-ReplaySourceSpan {
    <#
    What it does:
      Returns the first and last recorded local times in the recording.
    Inputs:
      Path [string] - optional CSV override.
    Outputs:
      Ordered hashtable {first, last} as DateTime (recorded local).
    #>
    param([string]$Path = '')
    $replayTable = Get-ReplaySourceTable -Path $Path
    return [ordered]@{ first = $replayTable.times[0]; last = $replayTable.times[$replayTable.count - 1] }
}

function Get-ReplayColumnRoom {
    <#
    What it does:
      Returns the column description (room, quantity, sensor) for a column name.
    Inputs:
      Column [string].
    Outputs:
      Ordered hashtable or $null.
    #>
    param([Parameter(Mandatory = $true)][string]$Column)
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        if ($columnInfo.column -eq $Column) { return $columnInfo }
    }
    return $null
}
