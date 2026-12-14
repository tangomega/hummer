<#
Script: 02-since-breakfast/HouseService.ps1
What it does:
  One tick of the always-on house service: stamp the moment with HonestNow (the chapter 1 clock),
  read every live source that can run here, append the readings to the ledger with that stamp,
  measure each sensor's repeatability from the ledger's own quiet hours, run the text rules on
  today's and yesterday's ledger rows, and append any new texts to the local outbox file.
  Nothing is sent anywhere; the outbox is a file.
Inputs:
  Root [string] the service folder (ledger/ and outbox/ live under it), Config (breakfast_local),
  and for tests: injected Readings, Stamp and NowUtc so a tick runs with no sensor or network.
Outputs:
  Ordered hashtable {appended, texts, skipped, stamp, readings, state_path, outbox_path}.
Units:
  Degrees Celsius; seconds for clock bounds.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$Script:HouseServiceDir = $PSScriptRoot

function Get-HouseServicePaths {
    <#
    What it does:
      The service's file layout under one root folder.
    Inputs:
      Root [string].
    Outputs:
      Ordered hashtable {ledger, outbox, state}.
    #>
    param([Parameter(Mandatory = $true)][string]$Root)
    return [ordered]@{
        ledger = Join-Path $Root 'ledger'
        outbox = Join-Path (Join-Path $Root 'outbox') 'texts.jsonl'
        state  = Join-Path $Root 'text-rules-state.json'
    }
}

function Add-HouseServiceStamp {
    <#
    What it does:
      Copies the HonestNow stamp onto each reading, so every ledger row says how well its time
      is known: clock_utc, clock_uncertainty_s (or $null), clock_reason, clock_source, clock_label.
    Inputs:
      Readings [object[]], Stamp [hashtable] (Build-HonestNow output).
    Outputs:
      [object[]] the same readings with the clock fields added.
    #>
    param([AllowEmptyCollection()][object[]]$Readings = @(), [Parameter(Mandatory = $true)]$Stamp)
    foreach ($reading in $Readings) {
        $reading['clock_utc'] = [string]$Stamp.utc
        # HonestNow gives '--' text when the bound is unknown; the ledger keeps a number or null.
        $boundValue = $null
        if ($null -ne $Stamp.uncertainty_s -and -not ($Stamp.uncertainty_s -is [string])) { $boundValue = [double]$Stamp.uncertainty_s }
        $reading['clock_uncertainty_s'] = $boundValue
        $reading['clock_reason'] = [string]$Stamp.uncertainty_reason
        $reading['clock_source'] = [string]$Stamp.source
        $reading['clock_label'] = [string]$Stamp.label
        # A source that failed may give no observation time; the ledger needs one, so the
        # failure is filed at the tick's own clock time (the reason says no value was read).
        if ($null -eq $reading['observed_utc'] -or [string]::IsNullOrWhiteSpace([string]$reading['observed_utc'])) { $reading['observed_utc'] = [string]$Stamp.utc }
    }
    return $Readings
}

function Read-HouseServiceLiveReadings {
    <#
    What it does:
      Reads every live source plugin that says it can run here. Each plugin never throws; a source
      that cannot answer gives one reading with celsius $null and its reason, which is kept.
    Inputs:
      Registry [object[]] (Get-SourceRegistry), Config.
    Outputs:
      [object[]] readings.
    #>
    param([object[]]$Registry = @(), $Config = $null)
    $readingList = New-Object System.Collections.Generic.List[object]
    foreach ($entry in $Registry) {
        if ($null -eq $entry.info -or [string]$entry.info.kind -ne 'live' -or -not $entry.available) { continue }
        $readCommand = Get-Command ('Read-' + [string]$entry.name + 'Source') -ErrorAction SilentlyContinue
        if ($null -eq $readCommand) { continue }
        $readParameters = @{}
        if ($readCommand.Parameters.ContainsKey('Config')) { $readParameters['Config'] = $Config }
        # Sources that measure one room (the SHT45) take it from config.json 'rooms' by plugin name.
        if ($readCommand.Parameters.ContainsKey('Room') -and $null -ne $Config -and $null -ne $Config.rooms -and $null -ne $Config.rooms.([string]$entry.name)) { $readParameters['Room'] = [string]$Config.rooms.([string]$entry.name) }
        foreach ($liveReading in @(& $readCommand @readParameters)) { $readingList.Add($liveReading) }
    }
    return $readingList.ToArray()
}

function Get-HouseServiceRepeatability {
    <#
    What it does:
      Measures each room's repeatability from the ledger's own readings (quiet hours rule in
      Breakfast.ps1). A room with too few quiet readings gets no bound, so its texts are skipped
      with that reason rather than sent with a guessed bound.
    Inputs:
      Readings [object[]] ledger readings for the measuring window.
    Outputs:
      Hashtable 'room|sensor' -> bound in C, and room -> the largest of its sensors' bounds (only measured ones).
    #>
    param([AllowEmptyCollection()][object[]]$Readings = @())
    $boundMap = @{}
    foreach ($roomGroup in ($Readings | Where-Object { $null -ne $_.celsius } | Group-Object -Property { [string]$_.room + '|' + [string]$_.sensor })) {
        $series = @(ConvertTo-BreakfastSeries -Readings @($roomGroup.Group))
        if ($series.Count -lt 2) { continue }
        $stepValue = $roomGroup.Group[0].step_c
        $result = Measure-SensorRepeatability -Series $series -StepC $stepValue
        if ($null -ne $result.bound_c) {
            $roomName = [string]$roomGroup.Group[0].room
            # Each sensor keeps its own bound under 'room|sensor'; the room key holds the largest, for callers that know only the room.
            $boundMap[[string]$roomGroup.Name] = [double]$result.bound_c
            if (-not $boundMap.ContainsKey($roomName) -or [double]$result.bound_c -gt [double]$boundMap[$roomName]) { $boundMap[$roomName] = [double]$result.bound_c }
        }
    }
    return $boundMap
}

function Invoke-HouseServiceTick {
    <#
    What it does:
      One service tick (see the script header). Never sends anything.
    Inputs:
      Root [string]; Config; Readings [object[] or $null] (injected; $null reads live sources);
      Stamp [hashtable or $null] (injected; $null asks Get-HonestNow); Offline [switch] (no
      network: the stamp is the laptop clock with '--' and network sources are not read);
      NowUtc [DateTime or $null]; RepeatDays [int] how many past days of ledger to measure
      repeatability from (default 7).
    Outputs:
      Ordered hashtable {appended, texts, skipped, stamp, readings, state_path, outbox_path}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        $Config = $null,
        $Readings = $null,
        $Stamp = $null,
        [switch]$Offline,
        $NowUtc = $null,
        [int]$RepeatDays = 7
    )
    $paths = Get-HouseServicePaths -Root $Root
    $tickUtc = [DateTime]::UtcNow
    if ($null -ne $NowUtc) { $tickUtc = ([DateTime]$NowUtc).ToUniversalTime() }

    $stampValue = $Stamp
    if ($null -eq $stampValue) {
        if ($null -ne $NowUtc) { $stampValue = Get-HonestNow -Offline:$Offline -NowUtc $tickUtc } else { $stampValue = Get-HonestNow -Offline:$Offline }
    }

    $tickReadings = $Readings
    if ($null -eq $tickReadings) {
        $registry = @(Get-SourceRegistry)
        # The weather station and peer machines are the network sources; -Offline leaves them out.
        if ($Offline) { $registry = @($registry | Where-Object { @('WeatherGov', 'Peer') -notcontains [string]$_.name }) }
        $tickReadings = Read-HouseServiceLiveReadings -Registry $registry -Config $Config
    }
    $tickReadings = @(Add-HouseServiceStamp -Readings @($tickReadings) -Stamp $stampValue)
    $appendedCount = 0
    if ($tickReadings.Count -gt 0) { $appendedCount = Add-LedgerReadings -Root $paths.ledger -Readings $tickReadings }

    $ledgerResult = Get-LedgerReadings -Root $paths.ledger -Kind 'live' -FromUtc $tickUtc.AddDays(-1 * [Math]::Max(1, $RepeatDays)) -ToUtc $tickUtc.AddMinutes(1)
    $allRows = @($ledgerResult.readings)
    $repeatMap = Get-HouseServiceRepeatability -Readings $allRows
    $recentRows = @($allRows | Where-Object { (ConvertTo-LedgerUtc -Value $_.observed_utc) -ge $tickUtc.AddDays(-2) })

    $stateValue = $null
    if (Test-Path -LiteralPath $paths.state) {
        try { $stateValue = Get-Content -LiteralPath $paths.state -Raw | ConvertFrom-Json } catch { $stateValue = $null }
    }
    $breakfastText = ''
    if ($null -ne $Config -and $null -ne $Config.breakfast_local) { $breakfastText = [string]$Config.breakfast_local }
    $ruleResult = Invoke-TextRules -Readings $recentRows -Repeatability $repeatMap -BreakfastTime $breakfastText -State $stateValue -NowLocal ($tickUtc.ToLocalTime())
    $newTexts = @($ruleResult.records)
    if ($newTexts.Count -gt 0) { $null = Add-TextOutbox -Path $paths.outbox -Records $newTexts }
    $stateFolder = [System.IO.Path]::GetDirectoryName([System.IO.Path]::GetFullPath($paths.state))
    if (-not (Test-Path -LiteralPath $stateFolder)) { New-Item -ItemType Directory -Path $stateFolder -Force | Out-Null }
    [System.IO.File]::WriteAllText($paths.state, ($ruleResult.state | ConvertTo-Json -Depth 4), (New-Object System.Text.UTF8Encoding($false)))

    return [ordered]@{
        appended    = $appendedCount
        texts       = $newTexts
        skipped     = @($ruleResult.skipped)
        stamp       = $stampValue
        readings    = $tickReadings
        state_path  = $paths.state
        outbox_path = $paths.outbox
    }
}
