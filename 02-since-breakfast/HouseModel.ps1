<#
Script: 02-since-breakfast/HouseModel.ps1
What it does:
  Builds the one data model every chapter 2 surface draws from (the -Json output is this model;
  the screens, the phone page and the prints are views of it):
  - the replay house at a replay cursor: each room's change since breakfast with its measured
    bound, and each room's recorded value (absolute accuracy not stated by the source);
  - the live readings taken on this machine now (laptop chip, outside station), as given;
  - the heat machine: each replay room's cooling time constant fitted over the whole recording;
  - the ladder of warmth rungs, with the replay kitchen at the cursor as the live rung.
Inputs:
  Config [hashtable] (breakfast_local), NowLocal [DateTime] (this machine's clock, for the
  header and the replay cursor rule), ReplayDay [DateTime or null], LiveReadings [object[]].
Outputs:
  Ordered hashtable (see Build-HouseModel).
Units:
  Degrees Celsius; time constants in hours (h); rung values in kelvin (K).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$Script:HouseModelDir = $PSScriptRoot

# The first whole day in the recording (it starts 2016-01-11 17:00). The replay cursor defaults to
# this day at this machine's own clock time, a stated rule, so the replay is never shown as today.
$Script:HouseModelDefaultReplayDay = [DateTime]::new(2016, 1, 12)

# The outside series used against each room in the heat machine: T6, the sensor on the house's
# own north side, because it sits where the house loses heat to (UCI variable list).
$Script:HouseModelHeatOutsideColumn = 'T6'

$Script:HouseModelHeatCache = $null
$Script:HouseModelRepeatabilityCache = $null

function Get-HouseModelReplayCursor {
    <#
    What it does:
      Places the replay cursor: the given replay day (or 2016-01-12) at this machine's local clock
      time, clamped to the recording's span.
    Inputs:
      NowLocal [DateTime], ReplayDay [DateTime or null], Span [hashtable {first, last}].
    Outputs:
      Ordered hashtable {cursor [DateTime], rule [string]}.
    #>
    param([Parameter(Mandatory = $true)][DateTime]$NowLocal, $ReplayDay = $null, [Parameter(Mandatory = $true)]$Span)
    $ruleText = 'replay day 2016-01-12 (first whole recorded day) at this machine''s clock time'
    $dayValue = $Script:HouseModelDefaultReplayDay
    if ($null -ne $ReplayDay) {
        $dayValue = ([DateTime]$ReplayDay).Date
        $ruleText = 'replay day chosen with -ReplayDay, at this machine''s clock time'
    }
    $cursorValue = $dayValue.Add($NowLocal.TimeOfDay)
    # Whole seconds only: the recording has no finer times, and the cursor is a choice, not a reading.
    $cursorValue = $cursorValue.AddTicks(-($cursorValue.Ticks % [TimeSpan]::TicksPerSecond))
    if ($cursorValue -lt $Span.first) { $cursorValue = $Span.first; $ruleText = $ruleText + ', clamped to the first recorded row' }
    if ($cursorValue -gt $Span.last) { $cursorValue = $Span.last; $ruleText = $ruleText + ', clamped to the last recorded row' }
    return [ordered]@{ cursor = $cursorValue; rule = $ruleText }
}

function Get-HouseModelRepeatability {
    <#
    What it does:
      Measures each replay column's repeatability once over the whole recording and caches it.
    Inputs:
      Table [hashtable] - the replay table.
    Outputs:
      Hashtable column -> Measure-SensorRepeatabilityFromArrays result.
    #>
    param([Parameter(Mandatory = $true)]$Table)
    if ($null -ne $Script:HouseModelRepeatabilityCache) { return $Script:HouseModelRepeatabilityCache }
    $resultTable = @{}
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        $resultTable[$columnInfo.column] = Measure-SensorRepeatabilityFromArrays -Times $Table.times -Values $Table.columns[$columnInfo.column]
    }
    $Script:HouseModelRepeatabilityCache = $resultTable
    return $resultTable
}

function Get-HouseModelHeatMachine {
    <#
    What it does:
      Fits each replay room's cooling time constant over the whole recording against the house's
      own outside sensor (T6), and ranks the rooms. Cached once per session.
    Inputs:
      Table [hashtable], Repeatability [hashtable column -> result].
    Outputs:
      Ordered hashtable {summaries, ranking, outside, span_text, inputs}.
    #>
    param([Parameter(Mandatory = $true)]$Table, [Parameter(Mandatory = $true)]$Repeatability)
    if ($null -ne $Script:HouseModelHeatCache) { return $Script:HouseModelHeatCache }
    $firstTime = $Table.times[0]
    $hoursArray = New-Object 'double[]' $Table.count
    for ($rowIndex = 0; $rowIndex -lt $Table.count; $rowIndex++) {
        $hoursArray[$rowIndex] = ($Table.times[$rowIndex] - $firstTime).TotalHours
    }
    $outsideArray = $Table.columns[$Script:HouseModelHeatOutsideColumn]
    $summaryList = New-Object System.Collections.Generic.List[object]
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        if ($columnInfo.quantity -ne 'air') { continue }
        $repeatInfo = $Repeatability[$columnInfo.column]
        if ($null -eq $repeatInfo.bound_c) { continue }
        $summary = Build-HeatMachineRoomSummary -Room $columnInfo.room -Times $hoursArray -RoomCelsius $Table.columns[$columnInfo.column] `
            -OutsideCelsius $outsideArray -RepeatabilityC ([double]$repeatInfo.bound_c) -TimeLabels $Table.local
        $summaryList.Add($summary)
    }
    $rankingList = @(Build-HeatMachineRanking -Summaries $summaryList.ToArray())
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $Script:HouseModelHeatCache = [ordered]@{
        summaries = $summaryList.ToArray()
        ranking   = $rankingList
        outside   = 'T6, outside the north side of the replay house'
        span_text = $Table.times[0].ToString('yyyy-MM-dd', $invariantCulture) + ' to ' + $Table.times[$Table.count - 1].ToString('yyyy-MM-dd', $invariantCulture)
        inputs    = @('replay rooms T1-T5 and T7-T9', 'outside T6', 'cooling windows per HeatMachine.ps1', 'Newton''s law of cooling, see research/newton-cooling.md')
    }
    return $Script:HouseModelHeatCache
}

function Build-HouseModel {
    <#
    What it does:
      Builds the whole model (see the script header).
    Inputs:
      Config [hashtable] - must hold breakfast_local ('HH:mm') or the answers are '--'.
      NowLocal [DateTime] - this machine's local clock reading.
      ReplayDay [DateTime or null] - which recorded day to replay.
      LiveReadings [object[]] - readings taken now by live sources (already built by them).
      IncludeHeat [switch] - fit the heat machine (a few seconds; screens that need it ask).
      Version [string] - app version from VERSION.
    Outputs:
      Ordered hashtable {app, version, local_time, breakfast_time, replay{...}, here{...},
      heat{...} or $null, ladder{...}}.
    #>
    param(
        $Config = $null,
        [Parameter(Mandatory = $true)][DateTime]$NowLocal,
        $ReplayDay = $null,
        [object[]]$LiveReadings = @(),
        [switch]$IncludeHeat,
        [scriptblock]$OnProgress = $null,
        [string]$Version = ''
    )
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $breakfastText = ''
    if ($null -ne $Config -and $null -ne $Config.breakfast_local) { $breakfastText = [string]$Config.breakfast_local }

    $replayTable = Get-ReplaySourceTable
    $span = [ordered]@{ first = $replayTable.times[0]; last = $replayTable.times[$replayTable.count - 1] }
    $cursorInfo = Get-HouseModelReplayCursor -NowLocal $NowLocal -ReplayDay $ReplayDay -Span $span
    $cursorValue = $cursorInfo.cursor
    $derived = Get-HouseModelDerived -Table $replayTable -OnProgress $OnProgress
    $repeatability = $derived.repeatability

    # Readings from the day before the cursor's day through the cursor: enough for yesterday's
    # breakfast when the cursor is before breakfast. Nothing after the cursor is read.
    $windowReadings = @(Read-ReplaySource -FromLocal $cursorValue.Date.AddDays(-1) -ToLocal $cursorValue)
    $roomList = New-Object System.Collections.Generic.List[object]
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        $roomReadings = @($windowReadings | Where-Object { $_.sensor -eq $columnInfo.sensor })
        $answer = Build-BreakfastAnswer -Room $columnInfo.room -Readings $roomReadings -NowLocal $cursorValue -BreakfastTime $breakfastText -Repeatability $repeatability[$columnInfo.column]
        $latestReading = $null
        if ($roomReadings.Count -gt 0) { $latestReading = $roomReadings[$roomReadings.Count - 1] }
        $recordedText = '-- (no reading)'
        if ($null -ne $latestReading) {
            $recordedText = Format-HouseCelsiusText -Celsius $latestReading.celsius -UncertaintyC $latestReading.uncertainty_c -Reason ([string]$latestReading.uncertainty_reason)
        }
        $roomList.Add([ordered]@{
                room          = $columnInfo.room
                sensor        = $columnInfo.sensor
                quantity      = $columnInfo.quantity
                answer        = $answer
                recorded_text = $recordedText
                recorded_c    = $(if ($null -ne $latestReading) { $latestReading.celsius } else { $null })
                recorded_at   = $(if ($null -ne $latestReading) { [string]$latestReading.recorded_local } else { $null })
                repeatability = $repeatability[$columnInfo.column]
            })
    }

    $heatModel = $null
    if ($IncludeHeat) { $heatModel = $derived.heat }

    $rungPath = Join-Path (Join-Path $Script:HouseModelDir 'data') 'warmth-rungs.json'
    $rungData = $null
    if (Test-Path -LiteralPath $rungPath) { $rungData = Get-Content -LiteralPath $rungPath -Raw | ConvertFrom-Json }
    $kitchenRoom = $roomList[0]

    return [ordered]@{
        app            = 'since breakfast'
        version        = $Version
        local_time     = $NowLocal.ToString('yyyy-MM-dd HH:mm:ss', $invariantCulture)
        breakfast_time = $(if ($breakfastText) { $breakfastText } else { $null })
        breakfast_note = $(if (-not $breakfastText) { 'breakfast time not set' } elseif ($null -ne $Config.breakfast_set_by) { 'set by ' + [string]$Config.breakfast_set_by } else { 'set in config.json' })
        replay         = [ordered]@{
            line        = 'REPLAY . a low-energy house in Belgium . not this house'
            source      = $Script:ReplaySourceText
            cursor      = $cursorValue.ToString('yyyy-MM-dd HH:mm:ss', $invariantCulture)
            cursor_rule = $cursorInfo.rule
            span        = ($span.first.ToString('yyyy-MM-dd HH:mm', $invariantCulture) + ' to ' + $span.last.ToString('yyyy-MM-dd HH:mm', $invariantCulture))
            time_note   = 'recorded local time; the source states no time zone'
            rooms       = $roomList.ToArray()
        }
        here           = [ordered]@{
            readings = @($LiveReadings)
            note     = 'measured or fetched on this machine now; a laptop chip is not room air'
        }
        heat           = $heatModel
        ladder         = [ordered]@{
            rungs        = $(if ($null -ne $rungData) { @($rungData.rungs) } else { @() })
            live_room    = $kitchenRoom.room
            live_c       = $kitchenRoom.recorded_c
            live_at      = $kitchenRoom.recorded_at
            live_note    = 'replay kitchen at the cursor; absolute accuracy not stated by source'
        }
    }
}

# Derived replay results (repeatability per column, heat machine fits) take about 20 s to compute on
# PowerShell 7, so they are computed once and kept in 02-since-breakfast/cache/ (not committed).
# The cache key is the recording's size and write time plus this format number; any change to the
# recording or to the format recomputes everything. Bump the number when the maths changes.
$Script:HouseModelDerivedFormat = 3

function Get-HouseModelDerived {
    <#
    What it does:
      Returns the replay repeatability and heat machine results, from the cache when its key
      matches, otherwise computed now (and saved). Loaded values carry the same fields as fresh ones.
    Inputs:
      Table [hashtable] - the replay table. CacheDir [string] - optional override.
      OnProgress [scriptblock] - optional; called with (done, total, label) after each real step,
      so a screen can show a true counter while it computes.
    Outputs:
      Ordered hashtable {repeatability (column -> result), heat, from_cache [bool], key}.
    #>
    param([Parameter(Mandatory = $true)]$Table, [string]$CacheDir = '', [scriptblock]$OnProgress = $null)
    $cacheFolder = Join-Path $Script:HouseModelDir 'cache'
    if (-not [string]::IsNullOrWhiteSpace($CacheDir)) { $cacheFolder = $CacheDir }
    $dataFile = Get-Item -LiteralPath $Script:ReplaySourceDataPath
    $keyText = ('{0}|{1}|{2}' -f $dataFile.Length, $dataFile.LastWriteTimeUtc.Ticks, $Script:HouseModelDerivedFormat)
    $cachePath = Join-Path $cacheFolder 'replay-derived.json'
    if (Test-Path -LiteralPath $cachePath) {
        try {
            $cached = Get-Content -LiteralPath $cachePath -Raw | ConvertFrom-Json
            if ([string]$cached.key -eq $keyText) {
                $repeatTable = @{}
                foreach ($property in $cached.repeatability.PSObject.Properties) { $repeatTable[$property.Name] = $property.Value }
                $Script:HouseModelRepeatabilityCache = $repeatTable
                $Script:HouseModelHeatCache = $cached.heat
                return [ordered]@{ repeatability = $repeatTable; heat = $cached.heat; from_cache = $true; key = $keyText }
            }
        } catch {
            # A cache that does not parse is recomputed, never trusted.
        }
    }
    $airColumns = @($Script:ReplaySourceColumns | Where-Object { $_.quantity -eq 'air' })
    $totalSteps = $Script:ReplaySourceColumns.Count + $airColumns.Count
    $doneSteps = 0
    $repeatTable = @{}
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        $repeatTable[$columnInfo.column] = Measure-SensorRepeatabilityFromArrays -Times $Table.times -Values $Table.columns[$columnInfo.column]
        $doneSteps++
        if ($null -ne $OnProgress) { & $OnProgress $doneSteps $totalSteps ('repeatability ' + $columnInfo.room) }
    }
    $Script:HouseModelRepeatabilityCache = $repeatTable
    $Script:HouseModelHeatCache = $null
    $heatResult = Get-HouseModelHeatMachine -Table $Table -Repeatability $repeatTable
    $doneSteps = $totalSteps
    if ($null -ne $OnProgress) { & $OnProgress $doneSteps $totalSteps 'heat machine fits' }
    if (-not (Test-Path -LiteralPath $cacheFolder)) { New-Item -ItemType Directory -Force -Path $cacheFolder | Out-Null }
    $cacheObject = [ordered]@{ key = $keyText; note = 'computed by HouseModel.ps1 from the replay recording; delete to recompute'; repeatability = $repeatTable; heat = $heatResult }
    [System.IO.File]::WriteAllText($cachePath, ($cacheObject | ConvertTo-Json -Depth 12 -Compress), (New-Object System.Text.UTF8Encoding($false)))
    return [ordered]@{ repeatability = $repeatTable; heat = $heatResult; from_cache = $false; key = $keyText }
}
