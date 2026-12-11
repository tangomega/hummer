# 01-fraction-clock/fraction-clock.ps1
# Single chapter 1 instrument ("how does my laptop know what time it is").
# Default v2 mode runs the 100-column paced screens (Home, How We Know, Fix-it);
# -Detail preserves the full v1 evidence readout. Strictly read-only and 7-bit ASCII.
# Works on Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).

param(
    [switch]$Plain,
    [switch]$Json,
    [int]$Width = 0,
    [switch]$Offline,
    [switch]$Strict,
    [switch]$Detail,
    [switch]$NoAnim,
    [ValidateSet('', 'home', 'know', 'all')][string]$Screen = '',
    [switch]$Version
)

$Script:FractionClockDir = $PSScriptRoot
$Script:FractionClockRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Script:FractionClockSharedDir = Join-Path $Script:FractionClockRepoRoot 'shared'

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

function Get-FractionClockReadingByKey {
    <# Returns the first reading matching Key, or $null when absent. #>
    param(
        $Readings,
        [Parameter(Mandatory = $true)][string]$Key
    )
    if ($null -eq $Readings) { return $null }
    foreach ($r in $Readings) {
        if ($r.key -eq $Key) { return $r }
    }
    return $null
}

function Get-FractionClockProbeUtcUncMs {
    <# Returns the positive UTC uncertainty floor in ms matching Build-SntpProbeReadings. #>
    param([Parameter(Mandatory = $true)]$Probe)
    $shortQuantumMs = 1000.0 / 65536.0
    $delayQuant = if ($null -ne $Probe.delayQuantumMs -and [double]$Probe.delayQuantumMs -gt 0.0) {
        [double]$Probe.delayQuantumMs
    } else {
        $shortQuantumMs
    }
    return [Math]::Max([double]$Probe.uncToUtcMs, [Math]::Max($delayQuant / 2.0, $shortQuantumMs))
}

function Select-FractionClockPrimarySntpProbe {
    <# Picks the answering SNTP probe with smallest +- to UTC (ties broken by lowest stratum, then order). #>
    param($Probes)
    if ($null -eq $Probes) { return $null }
    $best = $null
    $bestUnc = [double]::PositiveInfinity
    $bestStratum = [int]::MaxValue
    foreach ($p in $Probes) {
        if ($null -eq $p -or $p.status -ne 'ok') { continue }
        $u = Get-FractionClockProbeUtcUncMs -Probe $p
        $st = if ($null -ne $p.stratum) { [int]$p.stratum } else { [int]::MaxValue }
        if ($null -eq $best -or ($u -lt $bestUnc) -or ($u -eq $bestUnc -and $st -lt $bestStratum)) {
            $best = $p
            $bestUnc = $u
            $bestStratum = $st
        }
    }
    return $best
}

function Build-FractionClockOfflineSntpResult {
    <# Builds an offline SNTP result with zero network calls and -- ("offline") readings. #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$NowUtc,
        [string[]]$Servers = $null,
        [int]$MaxQueries = 6
    )
    $obs = $NowUtc.ToUniversalTime()
    $targets = if ($null -ne $Servers -and $Servers.Count -gt 0) { @($Servers) } else { Get-SntpDefaultServers }
    $probes = New-Object System.Collections.Generic.List[object]
    foreach ($srv in $targets) {
        if ([string]::IsNullOrWhiteSpace($srv)) { continue }
        $probes.Add((New-SntpSkippedResult -HostName $srv -Status 'offline' -Reason 'offline' -ObservedAtUtc $obs))
    }
    $chainReadings = Build-SntpChainReadings -StartHost 'offline' -Hops @() -StopReason 'offline' -ObservedAtUtc $obs
    $offlineChain = [ordered]@{
        startHost     = 'offline'
        hops          = @()
        stopReason    = 'offline'
        reachedTop    = $false
        observedAtUtc = $obs
        readings      = $chainReadings
    }
    return [ordered]@{
        servers     = $targets
        probes      = $probes.ToArray()
        chains      = @($offlineChain)
        queriesUsed = 0
        maxQueries  = $MaxQueries
        offline     = $true
    }
}

function Format-FractionClockAnswerReading {
    <# Builds the single computed one-line ANSWER reading from the best SNTP, W32Time, and SyncDiary evidence. #>
    param(
        $PrimaryProbe,
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult,
        [bool]$Offline,
        [Parameter(Mandatory = $true)][DateTime]$NowUtc
    )
    $obs = $NowUtc.ToUniversalTime()
    $pm = [string][char]0x00B1
    $inv = [System.Globalization.CultureInfo]::InvariantCulture

    $note = ''
    if ($null -ne $PrimaryProbe) {
        $offsetSec = [double]$PrimaryProbe.offsetMs / 1000.0
        $uncSec = (Get-FractionClockProbeUtcUncMs -Probe $PrimaryProbe) / 1000.0
        $absStr = Format-TangoPrecisionValue -Value ([Math]::Abs($offsetSec)) -Uncertainty $uncSec
        $uncStr = Format-TangoPrecisionValue -Value $uncSec -Uncertainty $uncSec
        $roundedAbs = 0.0
        [void][double]::TryParse($absStr, [System.Globalization.NumberStyles]::Float, $inv, [ref]$roundedAbs)
        if ($roundedAbs -eq 0.0) {
            $offsetPart = "$absStr s off $pm $uncStr s"
        } elseif ($offsetSec -gt 0.0) {
            $offsetPart = "$absStr s slow $pm $uncStr s"
        } else {
            $offsetPart = "$absStr s fast $pm $uncStr s"
        }
        $note = "via $($PrimaryProbe.host)"
    } else {
        $offsetPart = if ($Offline) { '-- (offline)' } else { '-- (no server answered)' }
    }

    $w32LastSync = Get-FractionClockReadingByKey -Readings $W32TimeResult.readings -Key 'last sync'
    $diaryLastSync = Get-FractionClockReadingByKey -Readings $SyncDiaryResult.readings -Key 'last sync event'
    if ($null -ne $w32LastSync -and $null -ne $w32LastSync.value) {
        $lastSyncPart = "last synced $($w32LastSync.value)"
    } elseif ($null -ne $diaryLastSync -and $null -ne $diaryLastSync.value -and [bool]$W32TimeResult.isWindows) {
        # w32tm has no last sync but the diary does: two sources disagree, show both
        $w32Why = if ($null -ne $w32LastSync -and -not [string]::IsNullOrWhiteSpace([string]$w32LastSync.reason)) { [string]$w32LastSync.reason } else { 'unknown' }
        $evId = if ($null -ne $SyncDiaryResult.lastSyncEventId) { [string]$SyncDiaryResult.lastSyncEventId } else { '?' }
        $lastSyncPart = "last sync -- (w32tm: $w32Why; diary: event $evId at $($diaryLastSync.value))"
    } elseif (-not [bool]$W32TimeResult.isWindows) {
        $lastSyncPart = 'last synced -- (windows only)'
    } elseif ($null -ne $diaryLastSync -and -not [string]::IsNullOrWhiteSpace([string]$diaryLastSync.reason) -and ([string]$diaryLastSync.reason -notmatch '^no sync event in last')) {
        $lastSyncPart = "last synced -- ($($diaryLastSync.reason))"
    } else {
        $lastSyncPart = 'last synced -- (never in 90 days)'
    }

    $activeSrc = Get-FractionClockReadingByKey -Readings $W32TimeResult.readings -Key 'active source'
    if ($null -ne $activeSrc -and $null -ne $activeSrc.value) {
        $sourcePart = "source $($activeSrc.value)"
    } else {
        $srcReason = if ($null -ne $activeSrc -and -not [string]::IsNullOrWhiteSpace([string]$activeSrc.reason)) { [string]$activeSrc.reason } else { 'unknown' }
        $sourcePart = "source -- ($srcReason)"
    }

    return New-TangoReading `
        -Key 'answer' `
        -Value "this laptop is $offsetPart, $lastSyncPart, $sourcePart" `
        -Provenance 'C' `
        -Inputs @('sntp_offset', 'sntp_unc_to_utc', 'last_sync', 'active_source') `
        -Source '01-fraction-clock/fraction-clock.ps1' `
        -ObservedAtUtc $obs `
        -ValiditySeconds 10 `
        -Note $note
}

function Build-FractionClockKerberosCheck {
    <# Evaluates |offset| + +- to UTC against Microsoft MaxClockSkew (300 s) and 60 s warn margin. #>
    param(
        $PrimaryProbe,
        [bool]$Offline,
        [Parameter(Mandatory = $true)][DateTime]$NowUtc
    )
    $obs = $NowUtc.ToUniversalTime()
    if ($null -eq $PrimaryProbe) {
        $detail = if ($Offline) { '-- (offline)' } else { '-- (no server answered)' }
        return New-TangoCheck `
            -Key 'work login (Kerberos)' `
            -Status 'WARN' `
            -Detail $detail `
            -Provenance 'C' `
            -Source 'sntp:utc-bound' `
            -ObservedAtUtc $obs
    }

    $uncMs = Get-FractionClockProbeUtcUncMs -Probe $PrimaryProbe
    $uncSec = $uncMs / 1000.0
    $boundSec = ([Math]::Abs([double]$PrimaryProbe.offsetMs) + $uncMs) / 1000.0
    $boundStr = Format-TangoPrecisionValue -Value $boundSec -Uncertainty $uncSec

    if ($boundSec -ge 300.0) {
        $status = 'FAIL'
        $detail = "$boundStr s >= 300 s (MaxClockSkew)"
    } elseif ($boundSec -gt 60.0) {
        $status = 'WARN'
        $detail = "$boundStr s (> 60 s, < 300 s)"
    } else {
        $status = 'OK'
        $detail = "$boundStr s < 300 s (MaxClockSkew)"
    }

    return New-TangoCheck `
        -Key 'work login (Kerberos)' `
        -Status $status `
        -Detail $detail `
        -Provenance 'C' `
        -Source "sntp:$($PrimaryProbe.host) + kerberos:MaxClockSkew" `
        -ObservedAtUtc $obs
}

function Build-FractionClockReport {
    <# Assembles the unified chapter 1 report (ANSWER first, evidence sections, then CHECKS). #>
    param(
        [Parameter(Mandatory = $true)]$HostClockResult,
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult,
        [Parameter(Mandatory = $true)]$SntpResult,
        [switch]$Offline,
        [switch]$Strict,
        $GeneratedAtUtc = $null
    )
    $obs = if ($null -ne $GeneratedAtUtc) {
        ([DateTime]$GeneratedAtUtc).ToUniversalTime()
    } elseif ($null -ne $HostClockResult.utcNow) {
        ([DateTime]$HostClockResult.utcNow).ToUniversalTime()
    } else {
        [DateTime]::UtcNow
    }

    $primaryProbe = if ($Offline) { $null } else { Select-FractionClockPrimarySntpProbe -Probes $SntpResult.probes }
    $answerReading = Format-FractionClockAnswerReading `
        -PrimaryProbe $primaryProbe `
        -W32TimeResult $W32TimeResult `
        -SyncDiaryResult $SyncDiaryResult `
        -Offline ([bool]$Offline) `
        -NowUtc $obs

    $sections = New-Object System.Collections.Generic.List[object]
    $sections.Add((New-TangoSection -Id 'answer' -Label 'ANSWER' -Readings @($answerReading)))
    $sections.Add((New-TangoSection -Id 'host-clock' -Label 'HOST CLOCK' -Readings $HostClockResult.readings))
    $sections.Add((New-TangoSection -Id 'w32time' -Label 'W32TIME' -Readings $W32TimeResult.readings))
    $sections.Add((New-TangoSection -Id 'sync-diary' -Label 'SYNC DIARY (90D)' -Readings $SyncDiaryResult.readings))

    $okCount = 0
    $kodCount = 0
    $totalProbes = 0
    if ($null -ne $SntpResult.probes) {
        foreach ($p in $SntpResult.probes) {
            $totalProbes++
            if ($p.status -eq 'ok') { $okCount++ }
            elseif ($p.status -eq 'kod') { $kodCount++ }
            $secLabel = 'SNTP ' + ([string]$p.host).ToUpperInvariant()
            $secId = 'sntp-' + (([string]$p.host).ToLowerInvariant() -replace '[^a-z0-9]+', '-')
            $sections.Add((New-TangoSection -Id $secId -Label $secLabel -Readings $p.readings))
        }
    }

    $ci = 0
    if ($null -ne $SntpResult.chains) {
        foreach ($ch in $SntpResult.chains) {
            $ci++
            if ($Offline -or [string]$ch.startHost -eq 'offline') {
                $sections.Add((New-TangoSection -Id 'chain' -Label 'CHAIN' -Readings $ch.readings))
            } else {
                $chLabel = 'CHAIN ' + ([string]$ch.startHost).ToUpperInvariant()
                $chId = "chain-$ci"
                $sections.Add((New-TangoSection -Id $chId -Label $chLabel -Readings $ch.readings))
            }
        }
    }

    $checks = New-Object System.Collections.Generic.List[object]
    $checks.Add((Build-FractionClockKerberosCheck -PrimaryProbe $primaryProbe -Offline ([bool]$Offline) -NowUtc $obs))

    if (-not [bool]$W32TimeResult.isWindows) {
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail '-- (windows only)' -Provenance 'S' -Source 'w32time' -ObservedAtUtc $obs))
    } elseif ($W32TimeResult.serviceRunning -eq $false) {
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'FAIL' -Detail 'w32time service not running' -Provenance 'M' -Source 'service:w32time' -ObservedAtUtc $obs))
    } elseif ([bool]$W32TimeResult.isSynced) {
        $srcLabel = if ($W32TimeResult.activeSource) { [string]$W32TimeResult.activeSource } else { 'synchronized' }
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'OK' -Detail "synced ($srcLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $obs))
    } else {
        $srcLabel = if ($W32TimeResult.activeSource) { [string]$W32TimeResult.activeSource } else { 'unsynchronized' }
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail "not synced ($srcLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $obs))
    }

    if ($Offline) {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'WARN' -Detail '-- (offline)' -Provenance 'S' -Source 'sntp:offline' -ObservedAtUtc $obs))
    } elseif ($okCount -gt 0) {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'OK' -Detail "$okCount of $totalProbes answered" -Provenance 'M' -Source 'sntp:udp/123' -ObservedAtUtc $obs))
    } elseif ($kodCount -gt 0) {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'WARN' -Detail 'rate limited (kiss-o-death)' -Provenance 'S' -Source 'sntp:udp/123' -ObservedAtUtc $obs))
    } else {
        $checks.Add((New-TangoCheck -Key 'sntp reachability' -Status 'FAIL' -Detail "0 of $totalProbes answered" -Provenance 'M' -Source 'sntp:udp/123' -ObservedAtUtc $obs))
    }

    $budgetStatus = if ([int]$SntpResult.queriesUsed -le [int]$SntpResult.maxQueries) { 'OK' } else { 'FAIL' }
    $checks.Add((New-TangoCheck -Key 'query budget' -Status $budgetStatus -Detail "$($SntpResult.queriesUsed) of $($SntpResult.maxQueries) used" -Provenance 'C' -Source 'sntp:budget' -ObservedAtUtc $obs))

    $rep = New-TangoReport `
        -Instrument '01-fraction-clock' `
        -Sections $sections.ToArray() `
        -Checks $checks.ToArray() `
        -Strict:$Strict `
        -GeneratedAtUtc $obs
    $rep['app'] = 'fraction clock'
    $rep['version'] = (Get-FractionClockVersion)
    return $rep
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($Version) {
        Set-TangoConsoleUtf8
        Write-Output (Get-FractionClockVersion)
        exit 0
    }
    $exitCode = 0
    if ($Detail) {
        Invoke-TangoMain -Instrument '01-fraction-clock' -Json:$Json -Plain:$Plain -Width $Width -ExitCode ([ref]$exitCode) -Body {
            if ($Width -lt 0) {
                throw (New-TangoUsageException -Why "Width ($Width) must be >= 0." -Try 'omit -Width or pass a positive integer')
            }
            $w32 = Get-W32TimeReadings
            $syncReason = if ($w32.isSynced) { 'whole-second display' } else { 'no recent sync' }
            $hostClk = Get-HostClockReadings -SyncUncertaintyReason $syncReason
            $diary = Get-SyncDiaryReadings
            $sntp = if ($Offline) {
                Build-FractionClockOfflineSntpResult -NowUtc ([DateTime]::UtcNow)
            } else {
                Get-SntpReadings
            }
            return Build-FractionClockReport `
                -HostClockResult $hostClk `
                -W32TimeResult $w32 `
                -SyncDiaryResult $diary `
                -SntpResult $sntp `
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
        $effWidth = if ($Width -gt 0) { $Width } else { $Script:TangoScreenWidth }

        $w32 = Get-W32TimeReadings
        $syncReason = if ($w32.isSynced) { 'whole-second display' } else { 'no recent sync' }
        $hostClk = Get-HostClockReadings -SyncUncertaintyReason $syncReason
        $diary = Get-SyncDiaryReadings

        if ($Offline -or $Json -or $Plain -or $NoAnim -or ($Screen -eq 'know')) {
            $sntp = if ($Offline) {
                Build-FractionClockOfflineSntpResult -NowUtc ([DateTime]::UtcNow)
            } else {
                Get-SntpReadings
            }
            $v2 = Build-FractionClockV2Data `
                -HostClockResult $hostClk `
                -W32TimeResult $w32 `
                -SyncDiaryResult $diary `
                -SntpResult $sntp `
                -Offline:$Offline `
                -Strict:$Strict `
                -GeneratedAtUtc ([DateTime]::UtcNow)

            if ($Json) {
                Write-Output (ConvertTo-Json -InputObject $v2 -Depth 10)
            } elseif ($Plain) {
                $targetScreen = if ([string]::IsNullOrEmpty($Screen)) { 'all' } else { $Screen }
                $homeScreen = Build-FractionClockHomeScreen -V2Data $v2
                $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2 -Width $effWidth
                if ($targetScreen -eq 'home') {
                    foreach ($l in (Render-TangoScreen -Screen $homeScreen -Width $effWidth -Plain)) { Write-Output $l }
                } elseif ($targetScreen -eq 'know') {
                    foreach ($l in (Render-TangoScreen -Screen $knowScreen -Width $effWidth -Plain)) { Write-Output $l }
                } else {
                    foreach ($l in (Render-TangoScreen -Screen $homeScreen -Width $effWidth -Plain)) { Write-Output $l }
                    Write-Output ''
                    foreach ($l in (Render-TangoScreen -Screen $knowScreen -Width $effWidth -Plain)) { Write-Output $l }
                }
            } else {
                $null = Show-FractionClockLogoDrop -Version (Get-FractionClockVersion) -Width $effWidth -NoAnim:$NoAnim
                $homeScreen = Build-FractionClockHomeScreen -V2Data $v2
                $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2 -Width $effWidth
                $fixScreen = Build-FractionClockFixScreen -V2Data $v2
                $screens = if ($Screen -eq 'know') { @($knowScreen) } else { @($homeScreen, $knowScreen) }
                $null = Invoke-TangoScreenSession -Screens $screens -FixScreen $fixScreen -Width $effWidth -NoAnim:$NoAnim
            }
            $exitCode = [int]$v2.exitCode
        } else {
            $isInteractiveOut = $false
            try { $isInteractiveOut = -not [Console]::IsOutputRedirected } catch { $isInteractiveOut = $false }

            $bgPs = $null
            $bgAsync = $null
            if ($isInteractiveOut) {
                try {
                    $bgPs = [powershell]::Create()
                    $tangoPath = Join-Path $Script:FractionClockSharedDir 'TangoShell.ps1'
                    $sntpPath = Join-Path $Script:FractionClockDir 'SntpClient.ps1'
                    [void]$bgPs.AddScript('param($tangoFile, $sntpFile) . $tangoFile; . $sntpFile; Get-SntpReadings').AddArgument($tangoPath).AddArgument($sntpPath)
                    $bgAsync = $bgPs.BeginInvoke()
                } catch {
                    if ($null -ne $bgPs) { try { $bgPs.Dispose() } catch {} }
                    $bgPs = $null
                    $bgAsync = $null
                }
                $null = Show-FractionClockLogoDrop -Version (Get-FractionClockVersion) -Width $effWidth -NoAnim:$NoAnim
            }

            $placeholderSntp = Build-FractionClockOfflineSntpResult -NowUtc ([DateTime]::UtcNow)
            $placeholderV2 = Build-FractionClockV2Data `
                -HostClockResult $hostClk `
                -W32TimeResult $w32 `
                -SyncDiaryResult $diary `
                -SntpResult $placeholderSntp `
                -Offline:$false `
                -Strict:$Strict `
                -GeneratedAtUtc ([DateTime]::UtcNow)

            $state = @{
                sntp       = $null
                v2         = $null
                homeScreen = $null
                knowScreen = $null
                bgPs       = $bgPs
                bgAsync    = $bgAsync
            }

            $resolveV2 = {
                if ($null -eq $state.v2) {
                    if ($null -ne $state.bgPs -and $null -ne $state.bgAsync) {
                        try {
                            $bgRes = $state.bgPs.EndInvoke($state.bgAsync)
                            if ($null -ne $bgRes -and $bgRes.Count -gt 0) {
                                $state.sntp = $bgRes[0]
                            }
                        } catch {
                            $state.sntp = $null
                        } finally {
                            try { $state.bgPs.Dispose() } catch {}
                            $state.bgPs = $null
                            $state.bgAsync = $null
                        }
                    }
                    if ($null -eq $state.sntp) {
                        $state.sntp = Get-SntpReadings
                    }
                    $state.v2 = Build-FractionClockV2Data `
                        -HostClockResult $hostClk `
                        -W32TimeResult $w32 `
                        -SyncDiaryResult $diary `
                        -SntpResult $state.sntp `
                        -Offline:$false `
                        -Strict:$Strict `
                        -GeneratedAtUtc ([DateTime]::UtcNow)
                    $builtHome = Build-FractionClockHomeScreen -V2Data $state.v2
                    $builtKnow = Build-FractionClockHowWeKnowScreen -V2Data $state.v2 -Width $effWidth
                    if ($null -ne $state.homeScreen) {
                        $state.homeScreen['whatYouAreLookingAt'] = $builtHome.whatYouAreLookingAt
                        $state.homeScreen['whyItems'] = $builtHome.whyItems
                    }
                    if ($null -ne $state.knowScreen) {
                        $state.knowScreen['whyItems'] = $builtKnow.whyItems
                    }
                }
            }

            $homeResolver = {
                & $resolveV2
                return Build-FractionClockHomeBodyLines -V2Data $state.v2
            }
            $knowResolver = {
                & $resolveV2
                return Build-FractionClockHowWeKnowBodyLines -V2Data $state.v2 -Width $effWidth
            }

            $homeScreen = Build-FractionClockHomeScreen -V2Data $placeholderV2 -AnswerResolver $homeResolver -PendingServer 'time.nist.gov'
            $homeScreen['whatYouAreLookingAt'] = 'your laptop clock compared with an atomic time server over the network'
            $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $placeholderV2 -Width $effWidth -BodyResolver $knowResolver
            $fixScreen = Build-FractionClockFixScreen -V2Data $placeholderV2
            $state.homeScreen = $homeScreen
            $state.knowScreen = $knowScreen

            try {
                $null = Invoke-TangoScreenSession -Screens @($homeScreen, $knowScreen) -FixScreen $fixScreen -Width $effWidth
                if ($null -eq $state.v2) {
                    & $resolveV2
                }
            } finally {
                if ($null -ne $state.bgPs) {
                    try { $state.bgPs.Dispose() } catch {}
                    $state.bgPs = $null
                    $state.bgAsync = $null
                }
            }
            $exitCode = [int]$state.v2.exitCode
        }
    } catch {
        $ex = $_.Exception
        if ($null -ne $ex.Data -and $ex.Data.Contains('TangoExitCode') -and [int]$ex.Data['TangoExitCode'] -eq 2) {
            $tryHint = if ($ex.Data.Contains('TangoTry')) { [string]$ex.Data['TangoTry'] } else { 'check flags and re-run' }
            $errRec = New-TangoError -Word 'usage' -Why $ex.Message -Try $tryHint
            $errReport = New-TangoReport -Instrument '01-fraction-clock' -Errors @($errRec) -ExitCode 2
            Write-TangoOutput -Report $errReport -Json:$Json -Plain:$Plain -Width $Width
            $exitCode = 2
        } else {
            $whyMsg = if ([string]::IsNullOrWhiteSpace($ex.Message)) { 'unhandled runtime exception' } else { ($ex.Message -replace '\r?\n', ' ') }
            if ($Json) {
                $crashObj = [ordered]@{
                    instrument     = '01-fraction-clock'
                    app            = 'fraction clock'
                    schemaVersion  = 2
                    generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                    exitRule       = 'hummer-warn-1'
                    exitCode       = 4
                    crashed        = $true
                    why            = $whyMsg
                }
                Write-Output (ConvertTo-Json -InputObject $crashObj -Depth 6)
            } else {
                $w = Get-TangoWidth -Width $Width
                $color = Test-TangoColorEnabled -Plain:$Plain
                Write-Output (Format-TangoExitLine -ExitCode 4 -ColorEnabled:$color)
                foreach ($line in (Format-TangoLedgerLine -Key 'why' -Value $whyMsg -Width $w -ValueInk 'bone' -ColorEnabled:$color)) {
                    Write-Output $line
                }
            }
            $exitCode = 4
        }
    }
    exit $exitCode
}
