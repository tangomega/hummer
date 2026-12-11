# 01-fraction-clock/W32Time.ps1
# Read-only collector and pure parsers for Windows Time service (w32time).
# On non-Windows systems (Raspberry Pi 5 / Linux), prints -- with "windows only".
# Works on Windows PowerShell 5.1 and PowerShell 7. Strictly 7-bit ASCII.

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoShell.ps1')
}

function Remove-FixtureCommentLines {
    <# Strips leading blank and # comment lines used in hand-written test fixtures. #>
    param([string[]]$Lines)
    $out = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Lines) { return $out.ToArray() }
    foreach ($ln in $Lines) {
        if ($null -eq $ln) { continue }
        $t = $ln.Trim()
        if ($t.StartsWith('#')) { continue }
        $out.Add($ln)
    }
    return $out.ToArray()
}

function Parse-NtpServerSpec {
    <# Parses a Windows W32Time NtpServer specification (e.g. time.windows.com,0x9). #>
    param([string]$Spec)
    if ([string]::IsNullOrWhiteSpace($Spec)) {
        return [ordered]@{ raw = $Spec; host = $null; flagsHex = $null; flagNames = @() }
    }
    $firstToken = ($Spec.Trim() -split '\s+')[0]
    $parts = $firstToken -split ','
    $serverHost = $parts[0].Trim()
    $flagsHex = $null
    $flagNames = New-Object System.Collections.Generic.List[string]
    if ($parts.Count -gt 1) {
        $flagsHex = $parts[1].Trim()
        $flagVal = 0
        if ($flagsHex -match '^0x([0-9a-fA-F]+)$') {
            $flagVal = [Convert]::ToInt32($Matches[1], 16)
        } elseif ([int]::TryParse($flagsHex, [ref]$flagVal)) {
            $flagsHex = ('0x{0:x}' -f $flagVal)
        }
        if (($flagVal -band 0x1) -ne 0) { $flagNames.Add('SpecialInterval') }
        if (($flagVal -band 0x2) -ne 0) { $flagNames.Add('UseAsFallbackOnly') }
        if (($flagVal -band 0x4) -ne 0) { $flagNames.Add('SymmetricActive') }
        if (($flagVal -band 0x8) -ne 0) { $flagNames.Add('Client') }
    }
    return [ordered]@{
        raw       = $firstToken
        host      = $serverHost
        flagsHex  = $flagsHex
        flagNames = $flagNames.ToArray()
    }
}

function Parse-W32TmStatus {
    <# Parses w32tm /query /status (/verbose) lines into normalized fields. #>
    param([string[]]$Lines)
    $clean = Remove-FixtureCommentLines -Lines $Lines
    $map = @{}
    $errorLine = $null
    foreach ($ln in $clean) {
        $t = $ln.Trim()
        if ([string]::IsNullOrWhiteSpace($t)) { continue }
        if ($t -match '^The following error occurred:\s*(.+)$') {
            $errorLine = $Matches[1].Trim()
            continue
        }
        $idx = $t.IndexOf(':')
        if ($idx -gt 0) {
            $k = $t.Substring(0, $idx).Trim()
            $v = $t.Substring($idx + 1).Trim()
            $map[$k] = $v
        }
    }

    $leapRaw = if ($map.ContainsKey('Leap Indicator')) { $map['Leap Indicator'] } else { $null }
    $leapCode = $null
    if ($leapRaw -match '^(\d+)') { $leapCode = [int]$Matches[1] }

    $stratumRaw = if ($map.ContainsKey('Stratum')) { $map['Stratum'] } else { $null }
    $stratumVal = $null
    $stratumReason = 'missing from w32tm status'
    if ($null -ne $stratumRaw) {
        if ($stratumRaw -match 'unspecified') {
            $stratumReason = 'unspecified (not synchronized)'
        } elseif ($stratumRaw -match '^(\d+)') {
            $parsedS = [int]$Matches[1]
            if ($parsedS -gt 0) {
                $stratumVal = $parsedS
                $stratumReason = ''
            } else {
                $stratumReason = 'stratum 0 (unspecified)'
            }
        }
    }

    $lastSyncRaw = if ($map.ContainsKey('Last Successful Sync Time')) { $map['Last Successful Sync Time'] } else { $null }
    $lastSyncVal = $null
    $lastSyncReason = 'missing from w32tm status'
    if ($null -ne $lastSyncRaw) {
        if ($lastSyncRaw -match 'unspecified') {
            $lastSyncReason = 'unspecified'
        } else {
            $lastSyncVal = $lastSyncRaw
            $lastSyncReason = ''
        }
    }

    $sourceRaw = if ($map.ContainsKey('Source')) { $map['Source'] } else { $null }
    $refIdRaw = if ($map.ContainsKey('ReferenceId')) { $map['ReferenceId'] } else { $null }
    $lastErrRaw = if ($map.ContainsKey('Last Sync Error')) { $map['Last Sync Error'] } else { $null }

    return [ordered]@{
        error                 = $errorLine
        leapRaw               = $leapRaw
        leapCode              = $leapCode
        stratum               = $stratumVal
        stratumRaw            = $stratumRaw
        stratumReason         = $stratumReason
        source                = $sourceRaw
        referenceId           = $refIdRaw
        lastSyncTime          = $lastSyncVal
        lastSyncReason        = $lastSyncReason
        lastSyncError         = $lastErrRaw
        pollInterval          = if ($map.ContainsKey('Poll Interval')) { $map['Poll Interval'] } else { $null }
        timeSinceLastGoodSync = if ($map.ContainsKey('Time since Last Good Sync Time')) { $map['Time since Last Good Sync Time'] } else { $null }
    }
}

function Parse-W32TmSource {
    <# Parses w32tm /query /source output, distinguishing access denied from real sources. #>
    param([string[]]$Lines)
    $clean = Remove-FixtureCommentLines -Lines $Lines
    $nonEmpty = @($clean | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' })
    if ($nonEmpty.Count -eq 0) {
        return [ordered]@{ value = $null; reason = 'no output from w32tm /query /source' }
    }
    $first = $nonEmpty[0]
    if ($first -match 'Access is denied|0x80070005') {
        return [ordered]@{ value = $null; reason = 'access denied without elevation (0x80070005)' }
    }
    if ($first -match '^The following error occurred:\s*(.+)$') {
        return [ordered]@{ value = $null; reason = $Matches[1].Trim() }
    }
    return [ordered]@{ value = $first; reason = '' }
}

function Parse-W32TmPeers {
    <# Parses w32tm /query /peers lines into peer summary entries. #>
    param([string[]]$Lines)
    $clean = Remove-FixtureCommentLines -Lines $Lines
    $peers = New-Object System.Collections.Generic.List[object]
    $current = $null
    foreach ($ln in $clean) {
        $t = $ln.Trim()
        if ([string]::IsNullOrWhiteSpace($t)) { continue }
        if ($t -match '^#Peers:') { continue }
        $idx = $t.IndexOf(':')
        if ($idx -le 0) { continue }
        $k = $t.Substring(0, $idx).Trim()
        $v = $t.Substring($idx + 1).Trim()
        if ($k -eq 'Peer') {
            if ($null -ne $current) { $peers.Add($current) }
            $spec = Parse-NtpServerSpec -Spec $v
            $current = [ordered]@{
                peer          = $v
                host          = $spec.host
                flagsHex      = $spec.flagsHex
                state         = $null
                timeRemaining = $null
                stratum       = $null
            }
        } elseif ($null -ne $current) {
            if ($k -eq 'State') { $current['state'] = $v }
            elseif ($k -eq 'Time Remaining') { $current['timeRemaining'] = $v }
            elseif ($k -eq 'Stratum') { $current['stratum'] = $v }
        }
    }
    if ($null -ne $current) { $peers.Add($current) }
    return $peers.ToArray()
}

function Build-W32TimeReadings {
    <# Builds M/S readings and summary metadata from injected Windows time outputs. #>
    param(
        [Parameter(Mandatory = $true)][bool]$OnWindows,
        [string]$ServiceStatus = '',
        [string]$ServiceStartType = '',
        [string]$RegistryType = '',
        [string]$RegistryNtpServer = '',
        [string[]]$StatusLines = @(),
        [string[]]$SourceLines = @(),
        [string[]]$PeersLines = @(),
        $ObservedAtUtc = $null
    )
    $obs = if ($null -ne $ObservedAtUtc) { ([DateTime]$ObservedAtUtc).ToUniversalTime() } else { [DateTime]::UtcNow }
    $readings = New-Object System.Collections.Generic.List[object]

    if (-not $OnWindows) {
        $keys = @(
            @{ key = 'w32time service'; prov = 'M'; src = 'service:w32time' },
            @{ key = 'configured peer'; prov = 'S'; src = 'registry:W32Time\Parameters' },
            @{ key = 'w32tm source';    prov = 'S'; src = 'w32tm:/query/source' },
            @{ key = 'active source';   prov = 'S'; src = 'w32tm:/query/status' },
            @{ key = 'stratum';         prov = 'S'; src = 'w32tm:/query/status' },
            @{ key = 'leap indicator';  prov = 'S'; src = 'w32tm:/query/status' },
            @{ key = 'last sync';       prov = 'S'; src = 'w32tm:/query/status' }
        )
        foreach ($item in $keys) {
            $readings.Add((New-TangoReading `
                -Key $item.key `
                -Value $null `
                -Provenance $item.prov `
                -Source $item.src `
                -ObservedAtUtc $obs `
                -Reason 'windows only'))
        }
        return [ordered]@{
            readings       = $readings.ToArray()
            isWindows      = $false
            serviceRunning = $null
            configuredHost = $null
            isSynced       = $false
            activeSource   = $null
            stratum        = $null
            leapCode       = $null
        }
    }

    $svcRunning = ($ServiceStatus -eq 'Running')
    if (-not [string]::IsNullOrWhiteSpace($ServiceStatus)) {
        $svcText = if ($ServiceStartType) { "$ServiceStatus ($ServiceStartType)" } else { $ServiceStatus }
        $readings.Add((New-TangoReading `
            -Key 'w32time service' `
            -Value $svcText `
            -Provenance 'M' `
            -Source 'service:w32time' `
            -ObservedAtUtc $obs `
            -ValiditySeconds 30))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'w32time service' `
            -Value $null `
            -Provenance 'M' `
            -Source 'service:w32time' `
            -ObservedAtUtc $obs `
            -Reason 'w32time service not found'))
    }

    $peerSpec = Parse-NtpServerSpec -Spec $RegistryNtpServer
    if ($null -ne $peerSpec.host) {
        $flagLabel = if ($peerSpec.flagNames.Count -gt 0) {
            $peerSpec.flagsHex + ' ' + ($peerSpec.flagNames -join ', ')
        } elseif ($peerSpec.flagsHex) {
            $peerSpec.flagsHex
        } else {
            ''
        }
        $peerDisplay = if ($flagLabel) { "$($peerSpec.host) ($flagLabel)" } else { $peerSpec.host }
        $regNote = if ($RegistryType) { "type $RegistryType" } else { '' }
        $readings.Add((New-TangoReading `
            -Key 'configured peer' `
            -Value $peerDisplay `
            -Provenance 'S' `
            -Source 'registry:W32Time\Parameters' `
            -ObservedAtUtc $obs `
            -Note $regNote))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'configured peer' `
            -Value $null `
            -Provenance 'S' `
            -Source 'registry:W32Time\Parameters' `
            -ObservedAtUtc $obs `
            -Reason 'NtpServer unset in registry'))
    }

    $srcParsed = Parse-W32TmSource -Lines $SourceLines
    if ($null -ne $srcParsed.value) {
        $readings.Add((New-TangoReading `
            -Key 'w32tm source' `
            -Value $srcParsed.value `
            -Provenance 'S' `
            -Source 'w32tm:/query/source' `
            -ObservedAtUtc $obs `
            -ValiditySeconds 30))
    } else {
        $readings.Add((New-TangoReading `
            -Key 'w32tm source' `
            -Value $null `
            -Provenance 'S' `
            -Source 'w32tm:/query/source' `
            -ObservedAtUtc $obs `
            -Reason $srcParsed.reason))
    }

    $status = Parse-W32TmStatus -Lines $StatusLines
    if ($status.error) {
        foreach ($k in @('active source', 'stratum', 'leap indicator', 'last sync')) {
            $readings.Add((New-TangoReading `
                -Key $k `
                -Value $null `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -Reason $status.error))
        }
    } else {
        if ($status.source) {
            $readings.Add((New-TangoReading `
                -Key 'active source' `
                -Value $status.source `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -ValiditySeconds 30))
        } else {
            $readings.Add((New-TangoReading `
                -Key 'active source' `
                -Value $null `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -Reason 'missing from w32tm status'))
        }

        if ($null -ne $status.stratum) {
            $readings.Add((New-TangoReading `
                -Key 'stratum' `
                -Value ([int64]$status.stratum) `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -ValiditySeconds 30))
        } else {
            $readings.Add((New-TangoReading `
                -Key 'stratum' `
                -Value $null `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -Reason $status.stratumReason))
        }

        if ($status.leapRaw) {
            $readings.Add((New-TangoReading `
                -Key 'leap indicator' `
                -Value $status.leapRaw `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -ValiditySeconds 30))
        } else {
            $readings.Add((New-TangoReading `
                -Key 'leap indicator' `
                -Value $null `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -Reason 'missing from w32tm status'))
        }

        if ($status.lastSyncTime) {
            $syncNote = if ($status.timeSinceLastGoodSync) { "since sync $($status.timeSinceLastGoodSync)" } else { '' }
            $readings.Add((New-TangoReading `
                -Key 'last sync' `
                -Value $status.lastSyncTime `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -Note $syncNote))
        } else {
            $readings.Add((New-TangoReading `
                -Key 'last sync' `
                -Value $null `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs `
                -Reason $status.lastSyncReason))
        }

        if ($status.lastSyncError -and ($status.lastSyncError -notmatch '^0\s')) {
            $readings.Add((New-TangoReading `
                -Key 'last sync error' `
                -Value $status.lastSyncError `
                -Provenance 'S' `
                -Source 'w32tm:/query/status' `
                -ObservedAtUtc $obs))
        }
    }

    $peers = @(Parse-W32TmPeers -Lines $PeersLines)
    if ($peers.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$peers[0].peer)) {
        $p0 = $peers[0]
        $pVal = if ($p0.state) { "$($p0.peer) ($($p0.state))" } else { "$($p0.peer)" }
        $pNote = if ($p0.timeRemaining) { "remaining $($p0.timeRemaining)" } else { '' }
        $readings.Add((New-TangoReading `
            -Key 'peer state' `
            -Value $pVal `
            -Provenance 'S' `
            -Source 'w32tm:/query/peers' `
            -ObservedAtUtc $obs `
            -ValiditySeconds 30 `
            -Note $pNote))
    }

    $isSynced = ($null -ne $status.leapCode -and $status.leapCode -ne 3 -and $null -ne $status.stratum)
    return [ordered]@{
        readings       = $readings.ToArray()
        isWindows      = $true
        serviceRunning = $svcRunning
        configuredHost = $peerSpec.host
        isSynced       = $isSynced
        activeSource   = $status.source
        stratum        = $status.stratum
        leapCode       = $status.leapCode
    }
}

function Get-W32TimeReadings {
    <# Collects read-only w32time state on Windows, or prints -- ("windows only") elsewhere. #>
    param($IsWindowsOverride = $null)
    $isWin = if ($null -ne $IsWindowsOverride) { [bool]$IsWindowsOverride } else { Test-TangoIsWindows }
    $nowUtc = [DateTime]::UtcNow

    if (-not $isWin) {
        return Build-W32TimeReadings -OnWindows $false -ObservedAtUtc $nowUtc
    }

    $svcStatus = ''
    $svcStart = ''
    try {
        $svc = Get-Service -Name 'w32time' -ErrorAction Stop
        $svcStatus = [string]$svc.Status
        $svcStart = [string]$svc.StartType
    } catch {
        $svcStatus = ''
    }

    $regType = ''
    $regServer = ''
    try {
        $props = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters' -ErrorAction Stop
        if ($null -ne $props.Type) { $regType = [string]$props.Type }
        if ($null -ne $props.NtpServer) { $regServer = [string]$props.NtpServer }
    } catch {
        $regServer = ''
    }

    $statusOut = @()
    try { $statusOut = @(& w32tm /query /status /verbose 2>&1 | ForEach-Object { [string]$_ }) } catch { $statusOut = @("The following error occurred: $($_.Exception.Message)") }

    $sourceOut = @()
    try { $sourceOut = @(& w32tm /query /source 2>&1 | ForEach-Object { [string]$_ }) } catch { $sourceOut = @("The following error occurred: $($_.Exception.Message)") }

    $peersOut = @()
    try { $peersOut = @(& w32tm /query /peers 2>&1 | ForEach-Object { [string]$_ }) } catch { $peersOut = @() }

    return Build-W32TimeReadings `
        -OnWindows $true `
        -ServiceStatus $svcStatus `
        -ServiceStartType $svcStart `
        -RegistryType $regType `
        -RegistryNtpServer $regServer `
        -StatusLines $statusOut `
        -SourceLines $sourceOut `
        -PeersLines $peersOut `
        -ObservedAtUtc $nowUtc
}
