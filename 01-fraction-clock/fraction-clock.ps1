<#
Script: 01-fraction-clock/fraction-clock.ps1
What it does:
  Main entry point for chapter 1 instrument ("how does my laptop know what time it is").
  Default v2 mode runs the 100-column paced screens (Home, How We Know, Opinions Taken Off,
  The Ladder, Fix-it); -Detail preserves the full v1 evidence readout.
Inputs:
  CLI switches: -Plain, -Json, -Width [int columns], -Offline, -Strict, -Detail, -NoAnim,
  -Screen ('', 'home', 'know', 'descent', 'ladder', 'deep', 'all'), -Rung [rung id], -Version, -Serve [-Port 8642] (phone page on the same Wi-Fi).
Outputs:
  24-bit ANSI screens, -Plain text screens, or canonical -Json report; exits 0 (ok),
  1 (warn), 2 (usage), 3 (fail or warn under -Strict), or 4 (unhandled crash).
Units:
  Offsets and uncertainties in seconds (s) or milliseconds (ms); widths in columns.
Compatibility:
  Strictly read-only and 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

param(
    [switch]$Plain,
    [switch]$Json,
    [int]$Width = 0,
    [switch]$Offline,
    [switch]$Strict,
    [switch]$Detail,
    [switch]$NoAnim,
    [ValidateSet('', 'home', 'know', 'descent', 'ladder', 'deep', 'all')][string]$Screen = '',
    [string]$Rung = '',
    [switch]$Version,
    # Phone page: serve fraction clock to a phone on the same Wi-Fi (01-fraction-clock/PhonePage.ps1).
    [switch]$Serve,
    [int]$Port = 8642
)

$Script:FractionClockDir = $PSScriptRoot
$Script:FractionClockRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Script:FractionClockSharedDir = Join-Path $Script:FractionClockRepoRoot 'shared'

# RFC 5905 32-bit NTP short format has a 16-bit fractional part -> 1/65536 s = 1000/65536 ms (~15.26 us).
$Script:FractionClockCliNtpQuantumMs = 1000.0 / 65536.0
# Microsoft Active Directory Kerberos default MaxClockSkew is 5 minutes (300 s); warn early above 60 s.
# Source: Microsoft Learn - Maximum tolerance for computer clock synchronization (research/windows-time.md).
$Script:FractionClockKerberosFailSec = 300.0
$Script:FractionClockKerberosWarnSec = 60.0

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockSharedDir 'TangoShell.ps1')
}
if (-not (Get-Command New-TangoScreen -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockSharedDir 'TangoScreen.ps1')
}
if (-not (Get-Command Get-HostClockReadings -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'HostClock.ps1')
}
if (-not (Get-Command Get-W32TimeReadings -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'W32Time.ps1')
}
if (-not (Get-Command Get-SyncDiaryReadings -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'SyncDiary.ps1')
}
if (-not (Get-Command Get-SntpReadings -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'SntpClient.ps1')
}
if (-not (Get-Command Build-FractionClockV2Data -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'FractionClockScreens.ps1')
}
if (-not (Get-Command Save-FractionClockReceipt -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'Receipt.ps1')
}
if (-not (Get-Command Start-PhonePageServer -ErrorAction SilentlyContinue)) {
    . (Join-Path $Script:FractionClockDir 'PhonePage.ps1')
}

function Get-FractionClockReadingByKey {
    <#
    What it does:
      Returns the first reading matching Key from a Readings collection.
    Inputs:
      Readings [array or null] - collection of TangoReading hashtables.
      Key [string] - exact reading key to locate.
    Outputs:
      Matching reading hashtable, or $null when absent.
    Units:
      None.
    #>
    param(
        $Readings,
        [Parameter(Mandatory = $true)][string]$Key
    )

    if ($null -eq $Readings) {
        return $null
    }
    foreach ($readingItem in $Readings) {
        if ($readingItem.key -eq $Key) {
            return $readingItem
        }
    }
    return $null
}

function Get-FractionClockProbeUtcUncMs {
    <#
    What it does:
      Computes the positive UTC uncertainty floor in milliseconds for one SNTP probe.
    Inputs:
      Probe [hashtable] - SNTP probe record with uncToUtcMs and optional delayQuantumMs (ms).
    Outputs:
      [double] positive uncertainty to UTC in milliseconds (ms).
    Units:
      Milliseconds (ms).
    #>
    param([Parameter(Mandatory = $true)]$Probe)

    if ($null -ne $Probe.delayQuantumMs -and [double]$Probe.delayQuantumMs -gt 0.0) {
        $delayQuantumMs = [double]$Probe.delayQuantumMs
    } else {
        $delayQuantumMs = $Script:FractionClockCliNtpQuantumMs
    }

    # Never report a bound finer than half the round-trip delay quantum or one NTP short tick.
    $quantumFloorMs = [Math]::Max($delayQuantumMs / 2.0, $Script:FractionClockCliNtpQuantumMs)
    return [Math]::Max([double]$Probe.uncToUtcMs, $quantumFloorMs)
}

function Select-FractionClockPrimarySntpProbe {
    <#
    What it does:
      Selects the answering SNTP probe with smallest +- bound to UTC (ties broken by lowest stratum).
    Inputs:
      Probes [array or null] - SNTP probe records.
    Outputs:
      Best answering probe hashtable, or $null if none answered with status 'ok'.
    Units:
      Uncertainties in milliseconds (ms); stratum dimensionless (1..15).
    #>
    param($Probes)

    if ($null -eq $Probes) {
        return $null
    }
    $bestProbe = $null
    $bestUncMs = [double]::PositiveInfinity
    $bestStratum = [int]::MaxValue

    foreach ($candidateProbe in $Probes) {
        if ($null -eq $candidateProbe -or $candidateProbe.status -ne 'ok') {
            continue
        }
        $candidateUncMs = Get-FractionClockProbeUtcUncMs -Probe $candidateProbe
        if ($null -ne $candidateProbe.stratum) {
            $candidateStratum = [int]$candidateProbe.stratum
        } else {
            $candidateStratum = [int]::MaxValue
        }

        if ($null -eq $bestProbe -or ($candidateUncMs -lt $bestUncMs) -or ($candidateUncMs -eq $bestUncMs -and $candidateStratum -lt $bestStratum)) {
            $bestProbe = $candidateProbe
            $bestUncMs = $candidateUncMs
            $bestStratum = $candidateStratum
        }
    }
    return $bestProbe
}

function Build-FractionClockOfflineSntpResult {
    <#
    What it does:
      Synthesizes an offline SNTP result with zero network queries and -- ('offline') readings.
    Inputs:
      NowUtc [DateTime] - observation timestamp.
      Servers [string[] or null] - optional server list (defaults to Get-SntpDefaultServers).
      MaxQueries [int] - query budget limit recorded in the report.
    Outputs:
      Ordered SNTP result hashtable matching Get-SntpReadings schema.
    Units:
      Query counts (integers).
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$NowUtc,
        [string[]]$Servers = $null,
        [int]$MaxQueries = 6
    )

    $observationUtc = $NowUtc.ToUniversalTime()
    if ($null -ne $Servers -and $Servers.Count -gt 0) {
        $targetServers = @($Servers)
    } else {
        $targetServers = Get-SntpDefaultServers
    }

    $probesList = New-Object System.Collections.Generic.List[object]
    foreach ($serverHost in $targetServers) {
        if ([string]::IsNullOrWhiteSpace($serverHost)) {
            continue
        }
        $probesList.Add((New-SntpSkippedResult -HostName $serverHost -Status 'offline' -Reason 'offline' -ObservedAtUtc $observationUtc))
    }

    $chainReadings = Build-SntpChainReadings -StartHost 'offline' -Hops @() -StopReason 'offline' -ObservedAtUtc $observationUtc
    $offlineChain = [ordered]@{
        startHost     = 'offline'
        hops          = @()
        stopReason    = 'offline'
        reachedTop    = $false
        observedAtUtc = $observationUtc
        readings      = $chainReadings
    }

    return [ordered]@{
        servers     = $targetServers
        probes      = $probesList.ToArray()
        chains      = @($offlineChain)
        queriesUsed = 0
        maxQueries  = $MaxQueries
        offline     = $true
    }
}

function Format-FractionClockAnswerReading {
    <#
    What it does:
      Builds the computed one-line v1 ANSWER TangoReading from SNTP, w32time, and event-log evidence.
    Inputs:
      PrimaryProbe [hashtable or null] - best answering SNTP probe.
      W32TimeResult [hashtable] - w32time collector output.
      SyncDiaryResult [hashtable] - 90-day event-log collector output.
      Offline [bool] - whether -Offline was requested.
      NowUtc [DateTime] - reference timestamp.
    Outputs:
      TangoReading hashtable keyed as 'answer' with provenance 'C'.
    Units:
      Offsets and uncertainties in seconds (s).
    #>
    param(
        $PrimaryProbe,
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult,
        [bool]$Offline,
        [Parameter(Mandatory = $true)][DateTime]$NowUtc
    )

    $observationUtc = $NowUtc.ToUniversalTime()
    $plusMinusGlyph = [string][char]0x00B1
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture

    $sourceNote = ''
    if ($null -ne $PrimaryProbe) {
        $offsetSec = [double]$PrimaryProbe.offsetMs / 1000.0
        $uncertaintySec = (Get-FractionClockProbeUtcUncMs -Probe $PrimaryProbe) / 1000.0
        $absOffsetText = Format-TangoPrecisionValue -Value ([Math]::Abs($offsetSec)) -Uncertainty $uncertaintySec
        $uncertaintyText = Format-TangoPrecisionValue -Value $uncertaintySec -Uncertainty $uncertaintySec

        $roundedAbsOffset = 0.0
        [void][double]::TryParse($absOffsetText, [System.Globalization.NumberStyles]::Float, $invariantCulture, [ref]$roundedAbsOffset)
        if ($roundedAbsOffset -eq 0.0) {
            $offsetClause = "$absOffsetText s off $plusMinusGlyph $uncertaintyText s"
        } elseif ($offsetSec -gt 0.0) {
            $offsetClause = "$absOffsetText s slow $plusMinusGlyph $uncertaintyText s"
        } else {
            $offsetClause = "$absOffsetText s fast $plusMinusGlyph $uncertaintyText s"
        }
        $sourceNote = "via $($PrimaryProbe.host)"
    } else {
        if ($Offline) {
            $offsetClause = '-- (offline)'
        } else {
            $offsetClause = '-- (no server answered)'
        }
    }

    $w32LastSync = Get-FractionClockReadingByKey -Readings $W32TimeResult.readings -Key 'last sync'
    $diaryLastSync = Get-FractionClockReadingByKey -Readings $SyncDiaryResult.readings -Key 'last sync event'

    if ($null -ne $w32LastSync -and $null -ne $w32LastSync.value) {
        $lastSyncClause = "last synced $($w32LastSync.value)"
    } elseif ($null -ne $diaryLastSync -and $null -ne $diaryLastSync.value -and [bool]$W32TimeResult.isWindows) {
        # w32tm has no last sync while the event diary recorded event 35: report both honestly.
        if ($null -ne $w32LastSync -and -not [string]::IsNullOrWhiteSpace([string]$w32LastSync.reason)) {
            $w32Reason = [string]$w32LastSync.reason
        } else {
            $w32Reason = 'unknown'
        }
        if ($null -ne $SyncDiaryResult.lastSyncEventId) {
            $eventIdText = [string]$SyncDiaryResult.lastSyncEventId
        } else {
            $eventIdText = '?'
        }
        $lastSyncClause = "last sync -- (w32tm: $w32Reason; diary: event $eventIdText at $($diaryLastSync.value))"
    } elseif (-not [bool]$W32TimeResult.isWindows) {
        $lastSyncClause = 'last synced -- (windows only)'
    } elseif ($null -ne $diaryLastSync -and -not [string]::IsNullOrWhiteSpace([string]$diaryLastSync.reason) -and ([string]$diaryLastSync.reason -notmatch '^no sync event in last')) {
        $lastSyncClause = "last synced -- ($($diaryLastSync.reason))"
    } else {
        $lastSyncClause = 'last synced -- (never in 90 days)'
    }

    $activeSourceReading = Get-FractionClockReadingByKey -Readings $W32TimeResult.readings -Key 'active source'
    if ($null -ne $activeSourceReading -and $null -ne $activeSourceReading.value) {
        $sourceClause = "source $($activeSourceReading.value)"
    } else {
        if ($null -ne $activeSourceReading -and -not [string]::IsNullOrWhiteSpace([string]$activeSourceReading.reason)) {
            $sourceReason = [string]$activeSourceReading.reason
        } else {
            $sourceReason = 'unknown'
        }
        $sourceClause = "source -- ($sourceReason)"
    }

    return New-TangoReading `
        -Key 'answer' `
        -Value "this laptop is $offsetClause, $lastSyncClause, $sourceClause" `
        -Provenance 'C' `
        -Inputs @('sntp_offset', 'sntp_unc_to_utc', 'last_sync', 'active_source') `
        -Source '01-fraction-clock/fraction-clock.ps1' `
        -ObservedAtUtc $observationUtc `
        -ValiditySeconds 10 `
        -Note $sourceNote
}

function Build-FractionClockKerberosCheck {
    <#
    What it does:
      Evaluates worst-case clock skew (|offset| + +- to UTC) against Kerberos MaxClockSkew (300 s)
      and a 60 s early warning threshold.
    Inputs:
      PrimaryProbe [hashtable or null] - best answering SNTP probe.
      Offline [bool] - whether -Offline was requested.
      NowUtc [DateTime] - check timestamp.
    Outputs:
      TangoCheck hashtable ('OK', 'WARN', or 'FAIL').
    Units:
      Skew bound and thresholds in seconds (s); input probe offset/uncertainty in ms.
    #>
    param(
        $PrimaryProbe,
        [bool]$Offline,
        [Parameter(Mandatory = $true)][DateTime]$NowUtc
    )

    $observationUtc = $NowUtc.ToUniversalTime()
    if ($null -eq $PrimaryProbe) {
        if ($Offline) {
            $detailText = '-- (offline)'
        } else {
            $detailText = '-- (no server answered)'
        }
        return New-TangoCheck `
            -Key 'work login (Kerberos)' `
            -Status 'WARN' `
            -Detail $detailText `
            -Provenance 'C' `
            -Source 'sntp:utc-bound' `
            -ObservedAtUtc $observationUtc
    }

    $probeUncMs = Get-FractionClockProbeUtcUncMs -Probe $PrimaryProbe
    $uncertaintySec = $probeUncMs / 1000.0
    # Combine measured offset magnitude and uncertainty bound conservatively before testing thresholds.
    $worstCaseSkewSec = ([Math]::Abs([double]$PrimaryProbe.offsetMs) + $probeUncMs) / 1000.0
    $boundText = Format-TangoPrecisionValue -Value $worstCaseSkewSec -Uncertainty $uncertaintySec

    if ($worstCaseSkewSec -ge $Script:FractionClockKerberosFailSec) {
        $checkStatus = 'FAIL'
        $detailText = "$boundText s >= 300 s (MaxClockSkew)"
    } elseif ($worstCaseSkewSec -gt $Script:FractionClockKerberosWarnSec) {
        $checkStatus = 'WARN'
        $detailText = "$boundText s (> 60 s, < 300 s)"
    } else {
        $checkStatus = 'OK'
        $detailText = "$boundText s < 300 s (MaxClockSkew)"
    }

    return New-TangoCheck `
        -Key 'work login (Kerberos)' `
        -Status $checkStatus `
        -Detail $detailText `
        -Provenance 'C' `
        -Source "sntp:$($PrimaryProbe.host) + kerberos:MaxClockSkew" `
        -ObservedAtUtc $observationUtc
}

function Build-FractionClockReport {
    <#
    What it does:
      Assembles the legacy v1 -Detail report (ANSWER first, evidence sections middle, CHECKS last).
    Inputs:
      HostClockResult, W32TimeResult, SyncDiaryResult, SntpResult [hashtables],
      Offline [switch], Strict [switch], GeneratedAtUtc [DateTime or null].
    Outputs:
      Canonical v1 TangoReport hashtable with app and version fields.
    Units:
      Offsets/uncertainties in s or ms; query budget in integer counts.
    #>
    param(
        [Parameter(Mandatory = $true)]$HostClockResult,
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult,
        [Parameter(Mandatory = $true)]$SntpResult,
        [switch]$Offline,
        [switch]$Strict,
        $GeneratedAtUtc = $null
    )

    if ($null -ne $GeneratedAtUtc) {
        $observationUtc = ([DateTime]$GeneratedAtUtc).ToUniversalTime()
    } elseif ($null -ne $HostClockResult.utcNow) {
        $observationUtc = ([DateTime]$HostClockResult.utcNow).ToUniversalTime()
    } else {
        $observationUtc = [DateTime]::UtcNow
    }

    if ($Offline) {
        $primaryProbe = $null
    } else {
        $primaryProbe = Select-FractionClockPrimarySntpProbe -Probes $SntpResult.probes
    }

    $answerReading = Format-FractionClockAnswerReading `
        -PrimaryProbe $primaryProbe `
        -W32TimeResult $W32TimeResult `
        -SyncDiaryResult $SyncDiaryResult `
        -Offline ([bool]$Offline) `
        -NowUtc $observationUtc

    $reportSections = New-Object System.Collections.Generic.List[object]
    $reportSections.Add((New-TangoSection -Id 'answer' -Label 'ANSWER' -Readings @($answerReading)))
    $reportSections.Add((New-TangoSection -Id 'host-clock' -Label 'HOST CLOCK' -Readings $HostClockResult.readings))
    $reportSections.Add((New-TangoSection -Id 'w32time' -Label 'W32TIME' -Readings $W32TimeResult.readings))
    $reportSections.Add((New-TangoSection -Id 'sync-diary' -Label 'SYNC DIARY (90D)' -Readings $SyncDiaryResult.readings))

    $okProbeCount = 0
    $kodProbeCount = 0
    $totalProbeCount = 0
    if ($null -ne $SntpResult.probes) {
        foreach ($probeRecord in $SntpResult.probes) {
            $totalProbeCount++
            if ($probeRecord.status -eq 'ok') {
                $okProbeCount++
            } elseif ($probeRecord.status -eq 'kod') {
                $kodProbeCount++
            }
            $sectionLabel = 'SNTP ' + ([string]$probeRecord.host).ToUpperInvariant()
            $sectionId = 'sntp-' + (([string]$probeRecord.host).ToLowerInvariant() -replace '[^a-z0-9]+', '-')
            $reportSections.Add((New-TangoSection -Id $sectionId -Label $sectionLabel -Readings $probeRecord.readings))
        }
    }

    $chainIndex = 0
    if ($null -ne $SntpResult.chains) {
        foreach ($chainRecord in $SntpResult.chains) {
            $chainIndex++
            if ($Offline -or [string]$chainRecord.startHost -eq 'offline') {
                $reportSections.Add((New-TangoSection -Id 'chain' -Label 'CHAIN' -Readings $chainRecord.readings))
            } else {
                $chainLabel = 'CHAIN ' + ([string]$chainRecord.startHost).ToUpperInvariant()
                $chainId = "chain-$chainIndex"
                $reportSections.Add((New-TangoSection -Id $chainId -Label $chainLabel -Readings $chainRecord.readings))
            }
        }
    }

    $checksList = New-Object System.Collections.Generic.List[object]
    $checksList.Add((Build-FractionClockKerberosCheck -PrimaryProbe $primaryProbe -Offline ([bool]$Offline) -NowUtc $observationUtc))

    if (-not [bool]$W32TimeResult.isWindows) {
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail '-- (windows only)' -Provenance 'S' -Source 'w32time' -ObservedAtUtc $observationUtc))
    } elseif ($W32TimeResult.serviceRunning -eq $false) {
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'FAIL' -Detail 'w32time service not running' -Provenance 'M' -Source 'service:w32time' -ObservedAtUtc $observationUtc))
    } elseif ([bool]$W32TimeResult.isSynced) {
        if ($W32TimeResult.activeSource) {
            $sourceLabel = [string]$W32TimeResult.activeSource
        } else {
            $sourceLabel = 'synchronized'
        }
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'OK' -Detail "synced ($sourceLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $observationUtc))
    } else {
        if ($W32TimeResult.activeSource) {
            $sourceLabel = [string]$W32TimeResult.activeSource
        } else {
            $sourceLabel = 'unsynchronized'
        }
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail "not synced ($sourceLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $observationUtc))
    }

    if ($Offline) {
        $checksList.Add((New-TangoCheck -Key 'sntp reachability' -Status 'WARN' -Detail '-- (offline)' -Provenance 'S' -Source 'sntp:offline' -ObservedAtUtc $observationUtc))
    } elseif ($okProbeCount -gt 0) {
        $checksList.Add((New-TangoCheck -Key 'sntp reachability' -Status 'OK' -Detail "$okProbeCount of $totalProbeCount answered" -Provenance 'M' -Source 'sntp:udp/123' -ObservedAtUtc $observationUtc))
    } elseif ($kodProbeCount -gt 0) {
        $checksList.Add((New-TangoCheck -Key 'sntp reachability' -Status 'WARN' -Detail 'rate limited (kiss-o-death)' -Provenance 'S' -Source 'sntp:udp/123' -ObservedAtUtc $observationUtc))
    } else {
        $checksList.Add((New-TangoCheck -Key 'sntp reachability' -Status 'FAIL' -Detail "0 of $totalProbeCount answered" -Provenance 'M' -Source 'sntp:udp/123' -ObservedAtUtc $observationUtc))
    }

    if ([int]$SntpResult.queriesUsed -le [int]$SntpResult.maxQueries) {
        $budgetStatus = 'OK'
    } else {
        $budgetStatus = 'FAIL'
    }
    $checksList.Add((New-TangoCheck -Key 'query budget' -Status $budgetStatus -Detail "$($SntpResult.queriesUsed) of $($SntpResult.maxQueries) used" -Provenance 'C' -Source 'sntp:budget' -ObservedAtUtc $observationUtc))

    $report = New-TangoReport `
        -Instrument '01-fraction-clock' `
        -Sections $reportSections.ToArray() `
        -Checks $checksList.ToArray() `
        -Strict:$Strict `
        -GeneratedAtUtc $observationUtc
    $report['app'] = 'fraction clock'
    $report['version'] = (Get-FractionClockVersion)
    return $report
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($Version) {
        Set-TangoConsoleUtf8
        Write-Output (Get-FractionClockVersion)
        exit 0
    }

    if ($Serve) {
        Set-TangoConsoleUtf8
        # Usage check first: a port outside 1..65535 is a usage error (exit 2), not a crash.
        if ($Port -lt 1 -or $Port -gt 65535) {
            Write-Output "$([char]0x2715) usage"
            Write-Output "why ..... port $Port is outside 1..65535"
            Write-Output 'try ..... omit -Port (8642) or pass a free port such as 8643'
            exit 2
        }
        try {
            Start-PhonePageServer -Port $Port -Offline:$Offline -Version (Get-FractionClockVersion)
            exit 0
        } catch [System.Net.Sockets.SocketException] {
            $nextPort = if ($Port -lt 65535) { $Port + 1 } else { 8642 }
            Write-Output "$([char]0x2715) unreachable"
            Write-Output "why ..... could not listen on port $Port ($($_.Exception.Message))"
            Write-Output "try ..... pass -Port $nextPort or stop the program using port $Port"
            exit 3
        } catch {
            Write-Output "$([char]0x2715) crash"
            Write-Output "why ..... $($_.Exception.Message)"
            Write-Output 'try ..... re-run with -Offline or check the port and network'
            exit 4
        }
    }

    $exitCode = 0
    if ($Detail) {
        Invoke-TangoMain -Instrument '01-fraction-clock' -Json:$Json -Plain:$Plain -Width $Width -ExitCode ([ref]$exitCode) -Body {
            if ($Width -lt 0) {
                throw (New-TangoUsageException -Why "Width ($Width) must be >= 0." -Try 'omit -Width or pass a positive integer')
            }
            $w32TimeResult = Get-W32TimeReadings
            if ($w32TimeResult.isSynced) {
                $syncReason = 'whole-second display'
            } else {
                $syncReason = 'no recent sync'
            }
            $hostClockResult = Get-HostClockReadings -SyncUncertaintyReason $syncReason
            $syncDiaryResult = Get-SyncDiaryReadings
            if ($Offline) {
                $sntpResult = Build-FractionClockOfflineSntpResult -NowUtc ([DateTime]::UtcNow)
            } else {
                $sntpResult = Get-SntpReadings
            }
            return Build-FractionClockReport `
                -HostClockResult $hostClockResult `
                -W32TimeResult $w32TimeResult `
                -SyncDiaryResult $syncDiaryResult `
                -SntpResult $sntpResult `
                -Offline:$Offline `
                -Strict:$Strict `
                -GeneratedAtUtc ([DateTime]::UtcNow)
        }
        exit $exitCode
    }

    Set-TangoConsoleUtf8
    try {
        if ($Width -lt 0) {
            throw (New-TangoUsageException -Why "Width ($Width) must be >= 0." -Try 'omit -Width or pass a positive integer')
        }
        $resolvedRungId = ''
        $renderAllDeepPlain = $false
        if (-not [string]::IsNullOrWhiteSpace($Rung)) {
            if ($Rung.Trim().ToLowerInvariant() -eq 'all') {
                $renderAllDeepPlain = $true
            } else {
                $resolvedRungId = Resolve-FractionClockRungId -RungName $Rung
                if ($null -eq $resolvedRungId) {
                    throw (New-TangoUsageException -Why "Unknown rung '$Rung'." -Try 'pass a valid rung name (e.g. second, minute, month, year, universe, or all)')
                }
            }
        } elseif ($Screen -eq 'deep') {
            $resolvedRungId = 'second'
        }
        if ($Width -gt 0) {
            $effectiveWidth = $Width
        } else {
            $effectiveWidth = $Script:TangoScreenWidth
        }

        $w32TimeResult = Get-W32TimeReadings
        if ($w32TimeResult.isSynced) {
            $syncReason = 'whole-second display'
        } else {
            $syncReason = 'no recent sync'
        }
        $hostClockResult = Get-HostClockReadings -SyncUncertaintyReason $syncReason
        $syncDiaryResult = Get-SyncDiaryReadings

        $hasExplicitStart = ($Screen -eq 'know') -or ($Screen -eq 'descent') -or ($Screen -eq 'ladder') -or ($Screen -eq 'deep') -or (-not [string]::IsNullOrWhiteSpace($Rung))
        if ($Offline -or $Json -or $Plain -or $NoAnim -or $hasExplicitStart) {
            if ($Offline) {
                $sntpResult = Build-FractionClockOfflineSntpResult -NowUtc ([DateTime]::UtcNow)
            } else {
                $sntpResult = Get-SntpReadings
            }
            $v2Report = Build-FractionClockV2Data `
                -HostClockResult $hostClockResult `
                -W32TimeResult $w32TimeResult `
                -SyncDiaryResult $syncDiaryResult `
                -SntpResult $sntpResult `
                -Offline:$Offline `
                -Strict:$Strict `
                -GeneratedAtUtc ([DateTime]::UtcNow)

            if ($Json) {
                Write-Output (ConvertTo-Json -InputObject $v2Report -Depth 10)
            } elseif ($Plain) {
                if ($renderAllDeepPlain) {
                    $allDeepPages = Build-FractionClockAllDeepPages -V2Data $v2Report -Width $effectiveWidth
                    for ($deepIdx = 0; $deepIdx -lt $allDeepPages.Count; $deepIdx++) {
                        if ($deepIdx -gt 0) {
                            Write-Output ''
                        }
                        foreach ($renderedLine in (Render-TangoScreen -Screen $allDeepPages[$deepIdx] -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                    }
                } elseif (-not [string]::IsNullOrEmpty($resolvedRungId)) {
                    $deepScreen = Build-FractionClockDeepPageScreen -RungId $resolvedRungId -V2Data $v2Report -Width $effectiveWidth
                    foreach ($renderedLine in (Render-TangoScreen -Screen $deepScreen -Width $effectiveWidth -Plain)) {
                        Write-Output $renderedLine
                    }
                } else {
                    if ([string]::IsNullOrEmpty($Screen)) {
                        $targetScreen = 'all'
                    } else {
                        $targetScreen = $Screen
                    }
                    $homeScreen = Build-FractionClockHomeScreen -V2Data $v2Report
                    $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width $effectiveWidth
                    $descentScreen = Build-FractionClockDescentScreen -V2Data $v2Report -Width $effectiveWidth
                    $ladderPlainScreen = Build-FractionClockLadderPlainScreen -V2Data $v2Report -Width $effectiveWidth

                    if ($targetScreen -eq 'home') {
                        foreach ($renderedLine in (Render-TangoScreen -Screen $homeScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                    } elseif ($targetScreen -eq 'know') {
                        foreach ($renderedLine in (Render-TangoScreen -Screen $knowScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                    } elseif ($targetScreen -eq 'descent') {
                        foreach ($renderedLine in (Render-TangoScreen -Screen $descentScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                    } elseif ($targetScreen -eq 'ladder') {
                        foreach ($renderedLine in (Render-TangoScreen -Screen $ladderPlainScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                    } else {
                        foreach ($renderedLine in (Render-TangoScreen -Screen $homeScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                        Write-Output ''
                        foreach ($renderedLine in (Render-TangoScreen -Screen $knowScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                        Write-Output ''
                        foreach ($renderedLine in (Render-TangoScreen -Screen $descentScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                        Write-Output ''
                        foreach ($renderedLine in (Render-TangoScreen -Screen $ladderPlainScreen -Width $effectiveWidth -Plain)) {
                            Write-Output $renderedLine
                        }
                    }
                }
            } else {
                $null = Show-FractionClockLogoDrop -Version (Get-FractionClockVersion) -Width $effectiveWidth -NoAnim:$NoAnim
                $homeScreen = Build-FractionClockHomeScreen -V2Data $v2Report
                $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Report -Width $effectiveWidth
                $descentScreen = Build-FractionClockDescentScreen -V2Data $v2Report -Width $effectiveWidth
                $ladderScreen = Build-FractionClockLadderScreen -V2Data $v2Report -Width $effectiveWidth
                $fixScreen = Build-FractionClockFixScreen -V2Data $v2Report

                $initialScreenIndex = 0
                $initialDeepPageIndex = -1
                if ($renderAllDeepPlain) {
                    $initialDeepPageIndex = 0
                } elseif (-not [string]::IsNullOrEmpty($resolvedRungId)) {
                    $deepOrder = Get-FractionClockDeepPageOrder
                    $initialDeepPageIndex = [Array]::IndexOf($deepOrder, $resolvedRungId)
                }

                if ($initialDeepPageIndex -ge 0) {
                    $screenStack = @($homeScreen, $knowScreen, $descentScreen, $ladderScreen)
                    $initialScreenIndex = 3
                } elseif ($Screen -eq 'know') {
                    $screenStack = @($knowScreen, $descentScreen, $ladderScreen)
                } elseif ($Screen -eq 'descent') {
                    $screenStack = @($descentScreen, $ladderScreen)
                } elseif ($Screen -eq 'ladder') {
                    $screenStack = @($ladderScreen)
                } else {
                    $screenStack = @($homeScreen, $knowScreen, $descentScreen, $ladderScreen)
                }
                $saveReceiptAction = {
                    param($activeScreen)
                    return Save-FractionClockReceipt -V2Data $v2Report -ActiveScreen $activeScreen
                }
                $null = Invoke-TangoScreenSession `
                    -Screens $screenStack `
                    -FixScreen $fixScreen `
                    -Width $effectiveWidth `
                    -NoAnim:$NoAnim `
                    -InitialScreenIndex $initialScreenIndex `
                    -InitialDeepPageIndex $initialDeepPageIndex `
                    -OnSave $saveReceiptAction
            }
            $exitCode = [int]$v2Report.exitCode
        } else {
            # Interactive live launch: overlap SNTP network queries in a background PowerShell runspace
            # with the 1-second t>s logo drop so Home paints promptly.
            $isInteractiveOut = $false
            try {
                $isInteractiveOut = -not [Console]::IsOutputRedirected
            } catch {
                $isInteractiveOut = $false
            }

            $backgroundPowerShell = $null
            $backgroundAsyncHandle = $null
            if ($isInteractiveOut) {
                try {
                    $backgroundPowerShell = [powershell]::Create()
                    $tangoScriptPath = Join-Path $Script:FractionClockSharedDir 'TangoShell.ps1'
                    $sntpScriptPath = Join-Path $Script:FractionClockDir 'SntpClient.ps1'
                    [void]$backgroundPowerShell.AddScript('param($tangoFile, $sntpFile) . $tangoFile; . $sntpFile; Get-SntpReadings').AddArgument($tangoScriptPath).AddArgument($sntpScriptPath)
                    $backgroundAsyncHandle = $backgroundPowerShell.BeginInvoke()
                } catch {
                    if ($null -ne $backgroundPowerShell) {
                        try { $backgroundPowerShell.Dispose() } catch {}
                    }
                    $backgroundPowerShell = $null
                    $backgroundAsyncHandle = $null
                }
                $null = Show-FractionClockLogoDrop -Version (Get-FractionClockVersion) -Width $effectiveWidth -NoAnim:$NoAnim
            }

            $placeholderSntp = Build-FractionClockOfflineSntpResult -NowUtc ([DateTime]::UtcNow)
            $placeholderV2 = Build-FractionClockV2Data `
                -HostClockResult $hostClockResult `
                -W32TimeResult $w32TimeResult `
                -SyncDiaryResult $syncDiaryResult `
                -SntpResult $placeholderSntp `
                -Offline:$false `
                -Strict:$Strict `
                -GeneratedAtUtc ([DateTime]::UtcNow)

            $sessionState = @{
                sntp          = $null
                v2            = $null
                homeScreen    = $null
                knowScreen    = $null
                descentScreen = $null
                ladderScreen  = $null
                bgPs          = $backgroundPowerShell
                bgAsync       = $backgroundAsyncHandle
            }

            $resolveLiveReport = {
                if ($null -eq $sessionState.v2) {
                    if ($null -ne $sessionState.bgPs -and $null -ne $sessionState.bgAsync) {
                        try {
                            $backgroundResults = $sessionState.bgPs.EndInvoke($sessionState.bgAsync)
                            if ($null -ne $backgroundResults -and $backgroundResults.Count -gt 0) {
                                $sessionState.sntp = $backgroundResults[0]
                            }
                        } catch {
                            $sessionState.sntp = $null
                        } finally {
                            try { $sessionState.bgPs.Dispose() } catch {}
                            $sessionState.bgPs = $null
                            $sessionState.bgAsync = $null
                        }
                    }
                    if ($null -eq $sessionState.sntp) {
                        $sessionState.sntp = Get-SntpReadings
                    }
                    $sessionState.v2 = Build-FractionClockV2Data `
                        -HostClockResult $hostClockResult `
                        -W32TimeResult $w32TimeResult `
                        -SyncDiaryResult $syncDiaryResult `
                        -SntpResult $sessionState.sntp `
                        -Offline:$false `
                        -Strict:$Strict `
                        -GeneratedAtUtc ([DateTime]::UtcNow)
                    $builtHome = Build-FractionClockHomeScreen -V2Data $sessionState.v2
                    $builtKnow = Build-FractionClockHowWeKnowScreen -V2Data $sessionState.v2 -Width $effectiveWidth
                    $builtDescent = Build-FractionClockDescentScreen -V2Data $sessionState.v2 -Width $effectiveWidth
                    $builtLadder = Build-FractionClockLadderScreen -V2Data $sessionState.v2 -Width $effectiveWidth

                    if ($null -ne $sessionState.homeScreen) {
                        $sessionState.homeScreen['whatYouAreLookingAt'] = $builtHome.whatYouAreLookingAt
                        $sessionState.homeScreen['whyItems'] = $builtHome.whyItems
                    }
                    if ($null -ne $sessionState.knowScreen) {
                        $sessionState.knowScreen['whyItems'] = $builtKnow.whyItems
                    }
                    if ($null -ne $sessionState.descentScreen) {
                        $sessionState.descentScreen['whyItems'] = $builtDescent.whyItems
                    }
                    if ($null -ne $sessionState.ladderScreen) {
                        $sessionState.ladderScreen['whyItems'] = $builtLadder.whyItems
                        $sessionState.ladderScreen['subViews'] = $builtLadder.subViews
                        $sessionState.ladderScreen['onTransition'] = $builtLadder.onTransition
                        $sessionState.ladderScreen['deepPages'] = $builtLadder.deepPages
                    }
                }
            }

            $homeBodyResolver = {
                & $resolveLiveReport
                return Build-FractionClockHomeBodyLines -V2Data $sessionState.v2
            }
            $knowBodyResolver = {
                & $resolveLiveReport
                return Build-FractionClockHowWeKnowBodyLines -V2Data $sessionState.v2 -Width $effectiveWidth
            }
            $descentBodyResolver = {
                & $resolveLiveReport
                return Build-FractionClockDescentBodyLines -V2Data $sessionState.v2 -Width $effectiveWidth
            }
            $ladderBodyResolver = {
                & $resolveLiveReport
                return Build-FractionClockLadderHomeBodyLines -V2Data $sessionState.v2 -Width $effectiveWidth
            }

            $homeScreen = Build-FractionClockHomeScreen -V2Data $placeholderV2 -AnswerResolver $homeBodyResolver -PendingServer 'time.nist.gov'
            $homeScreen['whatYouAreLookingAt'] = 'your laptop clock compared with an atomic time server over the network'
            $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $placeholderV2 -Width $effectiveWidth -BodyResolver $knowBodyResolver
            $descentScreen = Build-FractionClockDescentScreen -V2Data $placeholderV2 -Width $effectiveWidth -BodyResolver $descentBodyResolver
            $ladderScreen = Build-FractionClockLadderScreen -V2Data $placeholderV2 -Width $effectiveWidth -BodyResolver $ladderBodyResolver
            $fixScreen = Build-FractionClockFixScreen -V2Data $placeholderV2

            $sessionState.homeScreen = $homeScreen
            $sessionState.knowScreen = $knowScreen
            $sessionState.descentScreen = $descentScreen
            $sessionState.ladderScreen = $ladderScreen

            try {
                $saveLiveReceiptAction = {
                    param($activeScreen)
                    if ($null -eq $sessionState.v2) {
                        & $resolveLiveReport
                    }
                    return Save-FractionClockReceipt -V2Data $sessionState.v2 -ActiveScreen $activeScreen
                }
                $null = Invoke-TangoScreenSession `
                    -Screens @($homeScreen, $knowScreen, $descentScreen, $ladderScreen) `
                    -FixScreen $fixScreen `
                    -Width $effectiveWidth `
                    -OnSave $saveLiveReceiptAction
                if ($null -eq $sessionState.v2) {
                    & $resolveLiveReport
                }
            } finally {
                if ($null -ne $sessionState.bgPs) {
                    try { $sessionState.bgPs.Dispose() } catch {}
                    $sessionState.bgPs = $null
                    $sessionState.bgAsync = $null
                }
            }
            $exitCode = [int]$sessionState.v2.exitCode
        }
    } catch {
        $caughtException = $_.Exception
        if ($null -ne $caughtException.Data -and $caughtException.Data.Contains('TangoExitCode') -and [int]$caughtException.Data['TangoExitCode'] -eq 2) {
            if ($caughtException.Data.Contains('TangoTry')) {
                $tryHint = [string]$caughtException.Data['TangoTry']
            } else {
                $tryHint = 'check flags and re-run'
            }
            $usageErrorRecord = New-TangoError -Word 'usage' -Why $caughtException.Message -Try $tryHint
            $usageErrorReport = New-TangoReport -Instrument '01-fraction-clock' -Errors @($usageErrorRecord) -ExitCode 2
            Write-TangoOutput -Report $usageErrorReport -Json:$Json -Plain:$Plain -Width $Width
            $exitCode = 2
        } else {
            # Stated tangoSHELL bend: unhandled exceptions exit 4 with 'exit 4 . crashed' and 'why .....'.
            if ([string]::IsNullOrWhiteSpace($caughtException.Message)) {
                $crashMessage = 'unhandled runtime exception'
            } else {
                $crashMessage = ($caughtException.Message -replace '\r?\n', ' ')
            }
            if ($Json) {
                $crashObject = [ordered]@{
                    instrument     = '01-fraction-clock'
                    app            = 'fraction clock'
                    schemaVersion  = 2
                    generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                    exitRule       = 'hummer-warn-1'
                    exitCode       = 4
                    crashed        = $true
                    why            = $crashMessage
                }
                Write-Output (ConvertTo-Json -InputObject $crashObject -Depth 6)
            } else {
                $resolvedWidth = Get-TangoWidth -Width $Width
                $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
                Write-Output (Format-TangoExitLine -ExitCode 4 -ColorEnabled:$colorEnabled)
                foreach ($whyLine in (Format-TangoLedgerLine -Key 'why' -Value $crashMessage -Width $resolvedWidth -ValueInk 'bone' -ColorEnabled:$colorEnabled)) {
                    Write-Output $whyLine
                }
            }
            $exitCode = 4
        }
    }
    exit $exitCode
}
