<#
Script: 02-since-breakfast/LiveRoom.ps1
What it does:
  The LIVE test room: this machine's own sensors, read by the always-on service into the ledger,
  asked the same question as the replay rooms ("colder than at breakfast?"). Nothing here is
  replayed or invented. When the ledger has no reading at breakfast today, or not yet enough
  quiet-hour readings (01:00 to 05:00) to measure the sensor's change bound, the answer is '--'
  with that reason; the rules are the ones in Breakfast.ps1, never relaxed for a live room.
Inputs:
  The service's ledger folder (shared/Ledger.ps1 layout), this machine's local clock, the
  breakfast time from config.json, and the readings taken now (for the sensors that are live).
Outputs:
  An ordered hashtable {line, ledger_root, ledger_rows, ledger_first_local, ledger_last_local,
  sensors[{key, room, sensor, quantity, label, rows, answer}], note, reason}.
Units:
  Degrees Celsius; local wall-clock times.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$Script:LiveRoomLine = 'LIVE . this machine . measured here, today'
# Two nights of quiet hours are more than enough for the 30 differences the bound needs, and
# keep the read small (the service writes one row per sensor per tick).
$Script:LiveRoomHistoryDays = 3

function Build-LiveRoom {
    <#
    What it does:
      Reads the last few days of live ledger rows and answers the breakfast question for each
      sensor of this machine that has rows.
    Inputs:
      LedgerRoot [string], NowLocal [DateTime], BreakfastTime [string 'HH:mm' or ''].
    Outputs:
      Ordered hashtable (see the file header). Never throws: a ledger that cannot be read gives
      no sensors and the reason.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$LedgerRoot,
        [Parameter(Mandatory = $true)][DateTime]$NowLocal,
        [string]$BreakfastTime = ''
    )
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $result = [ordered]@{
        line               = $Script:LiveRoomLine
        ledger_root        = $LedgerRoot
        ledger_rows        = 0
        ledger_first_local = $null
        ledger_last_local  = $null
        sensors            = @()
        note               = 'a laptop chip is not room air: it shows what this machine measures, under the same rules as the rooms'
        reason             = ''
    }
    if (-not (Test-Path -LiteralPath $LedgerRoot)) {
        $result.reason = 'no ledger yet: start since-breakfast-service'
        return $result
    }
    $rows = @()
    try {
        $nowUtc = $NowLocal.ToUniversalTime()
        $rows = @((Get-LedgerReadings -Root $LedgerRoot -Kind 'live' -FromUtc $nowUtc.AddDays(-1 * $Script:LiveRoomHistoryDays) -ToUtc $nowUtc.AddMinutes(1)).readings)
    } catch {
        $result.reason = 'ledger not readable: ' + $_.Exception.Message
        return $result
    }
    # Only this machine's own measurements: stated readings (weather, peers) are not a test room.
    $ownRows = @($rows | Where-Object { [string]$_.label -eq 'M' -and $null -ne $_.celsius })
    $result.ledger_rows = $ownRows.Count
    if ($ownRows.Count -eq 0) {
        $result.reason = 'no measured row in the ledger in the last ' + $Script:LiveRoomHistoryDays.ToString($invariantCulture) + ' days'
        return $result
    }
    $allTimes = @($ownRows | ForEach-Object { Get-HouseReadingLocalTime -Reading $_ } | Where-Object { $null -ne $_ } | Sort-Object)
    if ($allTimes.Count -gt 0) {
        $result.ledger_first_local = $allTimes[0].ToString('yyyy-MM-dd HH:mm', $invariantCulture)
        $result.ledger_last_local = $allTimes[$allTimes.Count - 1].ToString('yyyy-MM-dd HH:mm', $invariantCulture)
    }
    $sensorList = New-Object System.Collections.Generic.List[object]
    foreach ($sensorGroup in @($ownRows | Group-Object -Property { [string]$_.room + '|' + [string]$_.sensor } | Sort-Object Name)) {
        $groupRows = @($sensorGroup.Group)
        $first = $groupRows[0]
        $answer = Build-BreakfastAnswer -Room ([string]$first.room) -Readings $groupRows -NowLocal $NowLocal -BreakfastTime $BreakfastTime -StepC $first.step_c
        $sensorList.Add([ordered]@{
                key      = [string]$sensorGroup.Name
                room     = [string]$first.room
                sensor   = [string]$first.sensor
                quantity = [string]$first.quantity
                label    = 'C'
                rows     = $groupRows.Count
                answer   = $answer
            })
    }
    $result.sensors = $sensorList.ToArray()
    return $result
}
