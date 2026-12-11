# 01-fraction-clock/SyncDiary.ps1
# Read-only 90-day diary from System event log (Microsoft-Windows-Time-Service).
# On non-Windows systems (Raspberry Pi 5 / Linux), prints -- with "windows only".
# Works on Windows PowerShell 5.1 and PowerShell 7. Strictly 7-bit ASCII.

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoShell.ps1')
}

function Parse-DiaryUtcTime {
    <# Parses an event timestamp (DateTime or ISO string) into UTC DateTime. #>
    param($RawTime)
    if ($null -eq $RawTime) { return $null }
    if ($RawTime -is [DateTime]) { return $RawTime.ToUniversalTime() }
    return [DateTime]::Parse(
        [string]$RawTime,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    )
}

function Format-DiaryGapNote {
    <# Formats an integer number of minutes as hours/days for human reading. #>
    param([int64]$Minutes)
    if ($Minutes -lt 60) { return "${Minutes}m" }
    $days = [int64][Math]::Floor($Minutes / 1440)
    $remMin = $Minutes % 1440
    $hours = [int64][Math]::Floor($remMin / 60)
    $mins = $remMin % 60
    if ($days -gt 0) { return "${days}d ${hours}h ${mins}m" }
    return "${hours}h ${mins}m"
}

function Build-SyncDiaryReadings {
    <# Builds 90-day sync diary readings from injected event records (offline testable). #>
    param(
        [object[]]$Events = @(),
        [Parameter(Mandatory = $true)][DateTime]$NowUtc,
        [int]$WindowDays = 90,
        [bool]$OnWindows = $true,
        [string]$AccessError = ''
    )
    $utc = $NowUtc.ToUniversalTime()
    $winStart = $utc.AddDays(-1 * $WindowDays)
    $src = 'eventlog:Microsoft-Windows-Time-Service'
    $readings = New-Object System.Collections.Generic.List[object]

    if (-not $OnWindows) {
        foreach ($k in @('sync events (90d)', 'last sync event', 'last correction', 'longest sync gap')) {
            $prov = if ($k -eq 'sync events (90d)' -or $k -eq 'longest sync gap') { 'C' } else { 'S' }
            $inp = if ($k -eq 'sync events (90d)') { @('event_log_90d') } elseif ($k -eq 'longest sync gap') { @('sync_event_timestamps', 'window_start', 'now_utc') } else { @() }
            $readings.Add((New-TangoReading `
                -Key $k `
                -Value $null `
                -Provenance $prov `
                -Inputs $inp `
                -Source $src `
                -ObservedAtUtc $utc `
                -Reason 'windows only'))
        }
        return [ordered]@{
            readings  = $readings.ToArray()
            isWindows = $false
            counts    = @{}
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($AccessError)) {
        foreach ($k in @('sync events (90d)', 'last sync event', 'last correction', 'longest sync gap')) {
            $prov = if ($k -eq 'sync events (90d)' -or $k -eq 'longest sync gap') { 'C' } else { 'S' }
            $inp = if ($k -eq 'sync events (90d)') { @('event_log_90d') } elseif ($k -eq 'longest sync gap') { @('sync_event_timestamps', 'window_start', 'now_utc') } else { @() }
            $readings.Add((New-TangoReading `
                -Key $k `
                -Value $null `
                -Provenance $prov `
                -Inputs $inp `
                -Source $src `
                -ObservedAtUtc $utc `
                -Reason $AccessError))
        }
        return [ordered]@{
            readings  = $readings.ToArray()
            isWindows = $true
            counts    = @{}
        }
    }

    $counts = @{
        35  = 0
        37  = 0
        134 = 0
        158 = 0
        34  = 0
        50  = 0
        142 = 0
    }
    $syncTimes = New-Object System.Collections.Generic.List[DateTime]
    $dataTimes = New-Object System.Collections.Generic.List[DateTime]
    $corrections = New-Object System.Collections.Generic.List[object]

    foreach ($ev in $Events) {
        if ($null -eq $ev) { continue }
        $tUtc = Parse-DiaryUtcTime $ev.timeCreatedUtc
        if ($null -eq $tUtc) { continue }
        if ($tUtc -lt $winStart -or $tUtc -gt $utc) { continue }
        $id = [int]$ev.id
        if ($counts.ContainsKey($id)) {
            $counts[$id] = $counts[$id] + 1
        }
        # only id 35 is a sync; id 37 is valid time data received, not a sync
        if ($id -eq 35) {
            $syncTimes.Add($tUtc)
        } elseif ($id -eq 37) {
            $dataTimes.Add($tUtc)
        }
        $msg = [string]$ev.message
        if ($id -eq 34 -and $msg -match 'changed by\s+(-?\d+)\s+seconds') {
            $corrections.Add([ordered]@{
                timeUtc = $tUtc
                value   = [int64]$Matches[1]
                unit    = 's'
                note    = 'event id 34'
            })
        } elseif ($id -eq 50 -and $msg -match 'greater than\s+(\d+)\s+milliseconds') {
            $corrections.Add([ordered]@{
                timeUtc = $tUtc
                value   = [int64]$Matches[1]
                unit    = 'ms'
                note    = 'event id 50 threshold'
            })
        }
    }

    $summaryStr = "id35=$($counts[35]) id37=$($counts[37]) id134=$($counts[134]) id158=$($counts[158])"
    $extraParts = @()
    if ($counts[34] -gt 0) { $extraParts += "id34=$($counts[34])" }
    if ($counts[50] -gt 0) { $extraParts += "id50=$($counts[50])" }
    if ($counts[142] -gt 0) { $extraParts += "id142=$($counts[142])" }
    $extraNote = if ($extraParts.Count -gt 0) { $extraParts -join ' ' } else { '' }

    $readings.Add((New-TangoReading `
        -Key 'sync events (90d)' `
        -Value $summaryStr `
        -Provenance 'C' `
        -Inputs @('event_log_90d') `
        -Source $src `
        -ObservedAtUtc $utc `
        -ValiditySeconds 300 `
        -Note $extraNote))

    $lastSyncEventId = $null
    $sortedSync = @($syncTimes | Sort-Object)
    if ($sortedSync.Count -gt 0) {
        $lastSync = $sortedSync[$sortedSync.Count - 1]
        $lastWhole = New-Object DateTime($lastSync.Year, $lastSync.Month, $lastSync.Day, $lastSync.Hour, $lastSync.Minute, $lastSync.Second, [DateTimeKind]::Utc)
        $readings.Add((New-TangoReading `
            -Key 'last sync event' `
            -Value ($lastWhole.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)) `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $lastWhole `
            -Note 'event id 35'))
        $lastSyncEventId = 35
    } else {
        $readings.Add((New-TangoReading `
            -Key 'last sync event' `
            -Value $null `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $utc `
            -Reason "no sync event in last $WindowDays days"))
    }

    $sortedData = @($dataTimes | Sort-Object)
    if ($sortedData.Count -gt 0) {
        $lastData = $sortedData[$sortedData.Count - 1]
        $lastDataWhole = New-Object DateTime($lastData.Year, $lastData.Month, $lastData.Day, $lastData.Hour, $lastData.Minute, $lastData.Second, [DateTimeKind]::Utc)
        $readings.Add((New-TangoReading `
            -Key 'last time-data event' `
            -Value ($lastDataWhole.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)) `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $lastDataWhole `
            -Note 'event id 37, valid time data, not a sync'))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'last time-data event' `
            -Value $null `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $utc `
            -Reason "no time-data event in last $WindowDays days"))
    }

    if ($corrections.Count -gt 0) {
        $latestCorr = @($corrections | Sort-Object { $_.timeUtc })[-1]
        $readings.Add((New-TangoReading `
            -Key 'last correction' `
            -Value $latestCorr.value `
            -Unit $latestCorr.unit `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $latestCorr.timeUtc `
            -Note $latestCorr.note))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'last correction' `
            -Value $null `
            -Provenance 'S' `
            -Source $src `
            -ObservedAtUtc $utc `
            -Reason "no correction magnitude logged in last $WindowDays days"))
    }

    if ($sortedSync.Count -gt 0) {
        $maxGapSec = 0.0
        for ($i = 1; $i -lt $sortedSync.Count; $i++) {
            $gap = ($sortedSync[$i] - $sortedSync[$i - 1]).TotalSeconds
            if ($gap -gt $maxGapSec) { $maxGapSec = $gap }
        }
        $tailGap = ($utc - $sortedSync[$sortedSync.Count - 1]).TotalSeconds
        if ($tailGap -gt $maxGapSec) { $maxGapSec = $tailGap }
        $maxMin = [int64][Math]::Floor($maxGapSec / 60.0)
        $readings.Add((New-TangoReading `
            -Key 'longest sync gap' `
            -Value $maxMin `
            -Unit 'min' `
            -Provenance 'C' `
            -Inputs @('sync_event_timestamps', 'window_start', 'now_utc') `
            -Source $src `
            -ObservedAtUtc $utc `
            -Note (Format-DiaryGapNote -Minutes $maxMin)))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'longest sync gap' `
            -Value $null `
            -Provenance 'C' `
            -Inputs @('sync_event_timestamps', 'window_start', 'now_utc') `
            -Source $src `
            -ObservedAtUtc $utc `
            -Reason "no sync event in last $WindowDays days"))
    }

    return [ordered]@{
        readings  = $readings.ToArray()
        isWindows = $true
        counts    = $counts
        lastSyncEventId = $lastSyncEventId
    }
}

function Get-SyncDiaryReadings {
    <# Queries the last 90 days of Microsoft-Windows-Time-Service events unprivileged on Windows. #>
    param(
        [int]$WindowDays = 90,
        $IsWindowsOverride = $null
    )
    $isWin = if ($null -ne $IsWindowsOverride) { [bool]$IsWindowsOverride } else { Test-TangoIsWindows }
    $nowUtc = [DateTime]::UtcNow

    if (-not $isWin) {
        return Build-SyncDiaryReadings -NowUtc $nowUtc -WindowDays $WindowDays -OnWindows $false
    }

    $sinceLocal = [DateTime]::Now.AddDays(-1 * $WindowDays)
    $evObjs = New-Object System.Collections.Generic.List[object]
    $accessErr = ''
    try {
        $raw = Get-WinEvent -FilterHashtable @{
            LogName      = 'System'
            ProviderName = 'Microsoft-Windows-Time-Service'
            StartTime    = $sinceLocal
        } -ErrorAction Stop
        foreach ($ev in $raw) {
            $evObjs.Add([ordered]@{
                timeCreatedUtc = $ev.TimeCreated.ToUniversalTime()
                id             = [int]$ev.Id
                message        = [string]$ev.Message
            })
        }
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match 'No events were found') {
            $accessErr = ''
        } else {
            $accessErr = $msg
        }
    }

    return Build-SyncDiaryReadings `
        -Events $evObjs.ToArray() `
        -NowUtc $nowUtc `
        -WindowDays $WindowDays `
        -OnWindows $true `
        -AccessError $accessErr
}
