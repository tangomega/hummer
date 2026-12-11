# 01-fraction-clock/HostClock.ps1
# Read-only collector for local clock, timezone, kernel tick, monotonic counter, and uptime.
# Works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux). Strictly 7-bit ASCII.

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoShell.ps1')
}

function Format-HostDurationNote {
    <# Formats an integer number of seconds into a compact human note (e.g. 1 h 2 m). #>
    param([int64]$TotalSeconds)
    if ($TotalSeconds -lt 60) { return "${TotalSeconds}s" }
    $days = [int64][Math]::Floor($TotalSeconds / 86400)
    $rem = $TotalSeconds % 86400
    $hours = [int64][Math]::Floor($rem / 3600)
    $mins = [int64][Math]::Floor(($rem % 3600) / 60)
    if ($days -gt 0) { return "${days}d ${hours}h ${mins}m" }
    if ($hours -gt 0) { return "${hours}h ${mins}m" }
    return "${mins}m"
}

function Parse-LinuxProcUptimeSeconds {
    <# Parses the first numeric field of /proc/uptime into floored exact integer seconds. #>
    param([string]$ProcUptimeText)
    if ([string]::IsNullOrWhiteSpace($ProcUptimeText)) { return $null }
    $parts = $ProcUptimeText.Trim() -split '\s+'
    if ($parts.Count -lt 1) { return $null }
    $val = 0.0
    $ok = [double]::TryParse(
        $parts[0],
        [System.Globalization.NumberStyles]::Float,
        [System.Globalization.CultureInfo]::InvariantCulture,
        [ref]$val
    )
    if (-not $ok -or $val -lt 0.0) { return $null }
    return [int64][Math]::Floor($val)
}

function Build-HostClockReadings {
    <# Builds M/C/S host clock readings from an injected snapshot (offline testable). #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$NowUtc,
        [Parameter(Mandatory = $true)][TimeZoneInfo]$TimeZone,
        [Parameter(Mandatory = $true)][bool]$OnWindows,
        $TickIncrement100Ns = $null,
        $TickAdjustment100Ns = $null,
        $TickAdjustmentDisabled = $null,
        $StopwatchFrequencyHz = $null,
        $StopwatchIsHighResolution = $null,
        $LastBootUtc = $null,
        [string]$ProcUptimeText = '',
        [string]$SyncUncertaintyReason = 'no recent sync'
    )
    $utc = $NowUtc.ToUniversalTime()
    $utcWhole = New-Object DateTime($utc.Year, $utc.Month, $utc.Day, $utc.Hour, $utc.Minute, $utc.Second, [DateTimeKind]::Utc)
    $utcStr = $utcWhole.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)

    $readings = New-Object System.Collections.Generic.List[object]

    $readings.Add((New-TangoReading `
        -Key 'utc now' `
        -Value $utcStr `
        -Uncertainty '--' `
        -Provenance 'M' `
        -Source 'dotnet:DateTime.UtcNow' `
        -ObservedAtUtc $utc `
        -ValiditySeconds 1 `
        -Note $SyncUncertaintyReason))

    $localWall = [TimeZoneInfo]::ConvertTimeFromUtc($utcWhole, $TimeZone)
    $localOffset = $TimeZone.GetUtcOffset($localWall)
    $sign = if ($localOffset.TotalMinutes -lt 0) { '-' } else { '+' }
    $absOff = $localOffset.Duration()
    $offStr = "{0}{1:D2}:{2:D2}" -f $sign, $absOff.Hours, $absOff.Minutes
    $localStr = $localWall.ToString('yyyy-MM-ddTHH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture) + $offStr

    $readings.Add((New-TangoReading `
        -Key 'local time' `
        -Value $localStr `
        -Provenance 'C' `
        -Inputs @('utc_now', 'timezone') `
        -Source 'dotnet:TimeZoneInfo.ConvertTimeFromUtc' `
        -ObservedAtUtc $utc `
        -ValiditySeconds 1))

    $isDst = $TimeZone.IsDaylightSavingTime($localWall)
    $dstLabel = if ($isDst) { 'DST active' } elseif ($TimeZone.SupportsDaylightSavingTime) { 'standard' } else { 'no DST' }
    $tzSummary = "$($TimeZone.Id) (UTC$offStr, $dstLabel)"
    $readings.Add((New-TangoReading `
        -Key 'timezone' `
        -Value $tzSummary `
        -Provenance 'S' `
        -Source 'dotnet:TimeZoneInfo.Local' `
        -ObservedAtUtc $utc))

    if (-not $OnWindows) {
        $readings.Add((New-TangoReading `
            -Key 'clock tick' `
            -Value $null `
            -Provenance 'S' `
            -Source 'kernel32:GetSystemTimeAdjustment' `
            -ObservedAtUtc $utc `
            -Reason 'windows only'))
    } elseif ($null -ne $TickIncrement100Ns) {
        $slewState = if ($TickAdjustmentDisabled) { 'disabled' } else { 'enabled' }
        $adjText = if ($null -ne $TickAdjustment100Ns) { "slewing $slewState, adj $TickAdjustment100Ns x100ns" } else { "slewing $slewState" }
        $readings.Add((New-TangoReading `
            -Key 'clock tick' `
            -Value ([int64]$TickIncrement100Ns) `
            -Unit 'x100ns' `
            -Provenance 'S' `
            -Source 'kernel32:GetSystemTimeAdjustment' `
            -ObservedAtUtc $utc `
            -Note $adjText))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'clock tick' `
            -Value $null `
            -Provenance 'S' `
            -Source 'kernel32:GetSystemTimeAdjustment' `
            -ObservedAtUtc $utc `
            -Reason 'GetSystemTimeAdjustment unavailable'))
    }

    if ($null -ne $StopwatchFrequencyHz -and [int64]$StopwatchFrequencyHz -gt 0) {
        $resLabel = if ($StopwatchIsHighResolution) { 'high-resolution' } else { 'low-resolution' }
        $readings.Add((New-TangoReading `
            -Key 'monotonic counter' `
            -Value ([int64]$StopwatchFrequencyHz) `
            -Unit 'Hz' `
            -Provenance 'S' `
            -Source 'dotnet:Stopwatch' `
            -ObservedAtUtc $utc `
            -Note $resLabel))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'monotonic counter' `
            -Value $null `
            -Provenance 'S' `
            -Source 'dotnet:Stopwatch' `
            -ObservedAtUtc $utc `
            -Reason 'Stopwatch frequency unavailable'))
    }

    if ($OnWindows) {
        if ($null -ne $LastBootUtc) {
            $boot = ([DateTime]$LastBootUtc).ToUniversalTime()
            $bootWhole = New-Object DateTime($boot.Year, $boot.Month, $boot.Day, $boot.Hour, $boot.Minute, $boot.Second, [DateTimeKind]::Utc)
            $bootStr = $bootWhole.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            $readings.Add((New-TangoReading `
                -Key 'last boot' `
                -Value $bootStr `
                -Provenance 'S' `
                -Source 'cim:Win32_OperatingSystem.LastBootUpTime' `
                -ObservedAtUtc $utc))

            $upSec = [int64][Math]::Max(0, [Math]::Floor(($utcWhole - $bootWhole).TotalSeconds))
            $readings.Add((New-TangoReading `
                -Key 'uptime' `
                -Value $upSec `
                -Unit 's' `
                -Provenance 'C' `
                -Inputs @('utc_now', 'last_boot_utc') `
                -Source 'cim:Win32_OperatingSystem.LastBootUpTime' `
                -ObservedAtUtc $utc `
                -Note (Format-HostDurationNote -TotalSeconds $upSec)))
        } else {
            $readings.Add((New-TangoReading `
                -Key 'last boot' `
                -Value $null `
                -Provenance 'S' `
                -Source 'cim:Win32_OperatingSystem.LastBootUpTime' `
                -ObservedAtUtc $utc `
                -Reason 'LastBootUpTime unavailable'))
            $readings.Add((New-TangoReading `
                -Key 'uptime' `
                -Value $null `
                -Provenance 'C' `
                -Inputs @('utc_now', 'last_boot_utc') `
                -Source 'cim:Win32_OperatingSystem.LastBootUpTime' `
                -ObservedAtUtc $utc `
                -Reason 'LastBootUpTime unavailable'))
        }
    } else {
        $linuxUp = Parse-LinuxProcUptimeSeconds -ProcUptimeText $ProcUptimeText
        if ($null -ne $linuxUp) {
            $bootWhole = $utcWhole.AddSeconds(-1 * $linuxUp)
            $bootStr = $bootWhole.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
            $readings.Add((New-TangoReading `
                -Key 'last boot' `
                -Value $bootStr `
                -Provenance 'C' `
                -Inputs @('utc_now', 'uptime') `
                -Source 'linux:/proc/uptime' `
                -ObservedAtUtc $utc))
            $readings.Add((New-TangoReading `
                -Key 'uptime' `
                -Value $linuxUp `
                -Unit 's' `
                -Provenance 'M' `
                -Source 'linux:/proc/uptime' `
                -ObservedAtUtc $utc `
                -Note (Format-HostDurationNote -TotalSeconds $linuxUp)))
        } else {
            $readings.Add((New-TangoReading `
                -Key 'last boot' `
                -Value $null `
                -Provenance 'C' `
                -Inputs @('utc_now', 'uptime') `
                -Source 'linux:/proc/uptime' `
                -ObservedAtUtc $utc `
                -Reason '/proc/uptime unavailable'))
            $readings.Add((New-TangoReading `
                -Key 'uptime' `
                -Value $null `
                -Provenance 'M' `
                -Source 'linux:/proc/uptime' `
                -ObservedAtUtc $utc `
                -Reason '/proc/uptime unavailable'))
        }
    }

    return [ordered]@{
        readings = $readings.ToArray()
        utcNow   = $utcWhole
    }
}

function Get-HostClockReadings {
    <# Collects read-only host clock state on Windows or Linux and returns M/C/S readings. #>
    param(
        $IsWindowsOverride = $null,
        [string]$SyncUncertaintyReason = 'no recent sync'
    )
    $isWin = if ($null -ne $IsWindowsOverride) { [bool]$IsWindowsOverride } else { Test-TangoIsWindows }
    $nowUtc = [DateTime]::UtcNow
    $tz = [TimeZoneInfo]::Local
    $freq = [System.Diagnostics.Stopwatch]::Frequency
    $highRes = [System.Diagnostics.Stopwatch]::IsHighResolution

    $tickInc = $null
    $tickAdj = $null
    $tickDis = $null
    $bootUtc = $null
    $procUptime = ''

    if ($isWin) {
        try {
            if (-not ([System.Management.Automation.PSTypeName]'Hummer.Win32ClockProbe').Type) {
                Add-Type -Namespace 'Hummer' -Name 'Win32ClockProbe' -MemberDefinition '[DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetSystemTimeAdjustment(out uint adj, out uint inc, out bool disabled);'
            }
            [uint32]$adjOut = 0
            [uint32]$incOut = 0
            [bool]$disOut = $false
            if ([Hummer.Win32ClockProbe]::GetSystemTimeAdjustment([ref]$adjOut, [ref]$incOut, [ref]$disOut)) {
                $tickInc = [int64]$incOut
                $tickAdj = [int64]$adjOut
                $tickDis = $disOut
            }
        } catch {
            $tickInc = $null
        }

        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            if ($null -ne $os -and $null -ne $os.LastBootUpTime) {
                $bootUtc = ([DateTime]$os.LastBootUpTime).ToUniversalTime()
            }
        } catch {
            $bootUtc = $null
        }
    } else {
        try {
            if (Test-Path -LiteralPath '/proc/uptime') {
                $procUptime = [System.IO.File]::ReadAllText('/proc/uptime')
            }
        } catch {
            $procUptime = ''
        }
    }

    return Build-HostClockReadings `
        -NowUtc $nowUtc `
        -TimeZone $tz `
        -OnWindows $isWin `
        -TickIncrement100Ns $tickInc `
        -TickAdjustment100Ns $tickAdj `
        -TickAdjustmentDisabled $tickDis `
        -StopwatchFrequencyHz $freq `
        -StopwatchIsHighResolution $highRes `
        -LastBootUtc $bootUtc `
        -ProcUptimeText $procUptime `
        -SyncUncertaintyReason $SyncUncertaintyReason
}
