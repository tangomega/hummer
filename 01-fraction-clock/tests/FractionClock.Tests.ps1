# 01-fraction-clock/tests/FractionClock.Tests.ps1
# Strictly offline tests for 01-fraction-clock/fraction-clock.ps1 using sanitized fixtures and loopback FakeSntpServer.ps1.
# Never reads live system clock, live OS state, or the internet. Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'fraction-clock.ps1')
. (Join-Path $PSScriptRoot 'FakeSntpServer.ps1')

Reset-TestSuite

function New-FractionClockFakeProbe {
    param(
        [string]$HostName = 'time.nist.gov',
        [string]$IpAddress = '132.163.96.3',
        [int]$Port = 123,
        [string]$Status = 'ok',
        [string]$Reason = '',
        [int]$Stratum = 1,
        [string]$RefId = 'NIST',
        [double]$OffsetMs = 351.226,
        [double]$DelayMs = 37.920,
        [double]$UncToServerMs = 18.960,
        [double]$UncToUtcMs = 19.570,
        [double]$RootDelayMs = 0.240,
        [double]$RootDispersionMs = 0.490,
        [DateTime]$ObservedAtUtc = (Parse-DiaryUtcTime '2026-12-11T19:19:19Z')
    )
    $res = [ordered]@{
        host             = $HostName
        ip               = $IpAddress
        port             = $Port
        status           = $Status
        reason           = $Reason
        leapCode         = if ($Status -eq 'ok') { 0 } else { $null }
        leapText         = if ($Status -eq 'ok') { '0 (no warning)' } else { $null }
        stratum          = if ($Status -eq 'ok') { $Stratum } else { $null }
        refId            = if ($Status -eq 'ok') { $RefId } else { $null }
        refIdKind        = if ($Status -eq 'ok') { 'primary-ascii' } else { $null }
        isKod            = ($Status -eq 'kod')
        kissCode         = if ($Status -eq 'kod') { 'RATE' } else { $null }
        precision        = -20
        rootDelayMs      = $RootDelayMs
        rootDispersionMs = $RootDispersionMs
        offsetMs         = $OffsetMs
        delayMs          = $DelayMs
        delayQuantumMs   = 0.001
        uncToServerMs    = $UncToServerMs
        uncToUtcMs       = $UncToUtcMs
        observedAtUtc    = $ObservedAtUtc
        readings         = @()
    }
    $res.readings = Build-SntpProbeReadings -ProbeResult $res
    return $res
}

function New-FractionClockFixtureBundle {
    param(
        [bool]$SyncedW32 = $false,
        [bool]$EmptyDiary = $false,
        [bool]$OnWindows = $true,
        [bool]$ServiceRunning = $true,
        [DateTime]$NowUtc = (Parse-DiaryUtcTime '2026-12-11T19:19:19Z')
    )
    $boot = $NowUtc.AddHours(-3)
    $tz = [TimeZoneInfo]::CreateCustomTimeZone('TestCST', [TimeSpan]::FromHours(-6), 'TestCST', 'TestCST')
    $syncReason = if ($SyncedW32) { 'whole-second display' } else { 'no recent sync' }

    $hostClk = Build-HostClockReadings `
        -NowUtc $NowUtc `
        -TimeZone $tz `
        -OnWindows $OnWindows `
        -TickIncrement100Ns 156250 `
        -TickAdjustment100Ns 156250 `
        -TickAdjustmentDisabled $true `
        -StopwatchFrequencyHz 10000000 `
        -StopwatchIsHighResolution $true `
        -LastBootUtc $boot `
        -ProcUptimeText '10800.00 20000.00' `
        -SyncUncertaintyReason $syncReason

    if (-not $OnWindows) {
        $w32 = Build-W32TimeReadings -OnWindows $false -ObservedAtUtc $NowUtc
        $diary = Build-SyncDiaryReadings -NowUtc $NowUtc -OnWindows $false
    } else {
        $svcStatus = if ($ServiceRunning) { 'Running' } else { 'Stopped' }
        if ($SyncedW32) {
            $statusLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-status-synced.txt')
            $sourceLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-source-ok.txt')
            $peersLines = @()
        } else {
            $statusLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-status-cmos.txt')
            $sourceLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-source-denied.txt')
            $peersLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-peers-pending.txt')
        }
        $w32 = Build-W32TimeReadings `
            -OnWindows $true `
            -ServiceStatus $svcStatus `
            -ServiceStartType 'Automatic' `
            -RegistryType 'NTP' `
            -RegistryNtpServer 'time.windows.com,0x9' `
            -StatusLines $statusLines `
            -SourceLines $sourceLines `
            -PeersLines $peersLines `
            -ObservedAtUtc $NowUtc

        if ($EmptyDiary) {
            $diary = Build-SyncDiaryReadings -Events @() -NowUtc $NowUtc -OnWindows $true
        } else {
            $diaryJson = Get-Content -LiteralPath (Join-Path $fixDir 'sync-diary-90d.json') -Raw | ConvertFrom-Json
            $diary = Build-SyncDiaryReadings -Events $diaryJson.events -NowUtc $NowUtc -OnWindows $true
        }
    }

    return [ordered]@{
        hostClk = $hostClk
        w32     = $w32
        diary   = $diary
        nowUtc  = $NowUtc
    }
}

Test-Case 'Report section order is ANSWER first, evidence sections middle, CHECKS last' {
    $b = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $true
    $pWin = New-FractionClockFakeProbe -HostName 'time.windows.com' -IpAddress '168.61.215.74' -Stratum 4 -RefId '86.77.84.80' -OffsetMs 393.82 -UncToUtcMs 29.12 -ObservedAtUtc $b.nowUtc
    $pNist = New-FractionClockFakeProbe -HostName 'time.nist.gov' -IpAddress '132.163.96.3' -Stratum 1 -RefId 'NIST' -OffsetMs 351.226 -UncToUtcMs 19.570 -ObservedAtUtc $b.nowUtc
    $chain = [ordered]@{
        startHost     = 'time.nist.gov'
        hops          = @($pNist)
        stopReason    = 'stratum 1 primary reference (NIST); top of ntp chain'
        reachedTop    = $true
        observedAtUtc = $b.nowUtc
        readings      = (Build-SntpChainReadings -StartHost 'time.nist.gov' -Hops @($pNist) -StopReason 'stratum 1 primary reference (NIST); top of ntp chain' -ObservedAtUtc $b.nowUtc)
    }
    $sntp = [ordered]@{
        servers     = @('time.windows.com', 'time.nist.gov')
        probes      = @($pWin, $pNist)
        chains      = @($chain)
        queriesUsed = 2
        maxQueries  = 6
    }

    $rep = Build-FractionClockReport -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    $ids = @($rep.sections | ForEach-Object { $_.id })
    Assert-Equal 'answer' $ids[0]
    Assert-Equal 'host-clock' $ids[1]
    Assert-Equal 'w32time' $ids[2]
    Assert-Equal 'sync-diary' $ids[3]
    Assert-Equal 'sntp-time-windows-com' $ids[4]
    Assert-Equal 'sntp-time-nist-gov' $ids[5]
    Assert-Equal 'chain-1' $ids[6]

    $rendered = Render-TangoReport -Report $rep -Width 80 -Plain -NowUtc $b.nowUtc
    $joined = $rendered -join "`n"
    $idxAns = $joined.IndexOf('ANSWER')
    $idxHost = $joined.IndexOf('HOST CLOCK')
    $idxChk = $joined.IndexOf('CHECKS')
    Assert-True ($idxAns -lt $idxHost -and $idxHost -lt $idxChk) 'rendered order ANSWER < HOST CLOCK < CHECKS'
}

Test-Case 'Headline answer obeys +- precision rule and slow/fast/off sign' {
    $pm = [string][char]0x00B1
    $b = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $true

    $pSlow = New-FractionClockFakeProbe -OffsetMs 351.226 -UncToUtcMs 19.570 -ObservedAtUtc $b.nowUtc
    $ansSlow = Format-FractionClockAnswerReading -PrimaryProbe $pSlow -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -Offline $false -NowUtc $b.nowUtc
    Assert-Equal "this laptop is 0.35 s slow $pm 0.02 s, last synced -- (never in 90 days), source Local CMOS Clock" $ansSlow.value
    Assert-Equal 'C' $ansSlow.provenance

    $pFast = New-FractionClockFakeProbe -OffsetMs -1420.0 -UncToUtcMs 200.0 -ObservedAtUtc $b.nowUtc
    $ansFast = Format-FractionClockAnswerReading -PrimaryProbe $pFast -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -Offline $false -NowUtc $b.nowUtc
    Assert-Match $ansFast.value ("1\.4 s fast " + [regex]::Escape($pm) + " 0\.2 s")

    $pZero = New-FractionClockFakeProbe -OffsetMs 3.0 -UncToUtcMs 20.0 -ObservedAtUtc $b.nowUtc
    $ansZero = Format-FractionClockAnswerReading -PrimaryProbe $pZero -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -Offline $false -NowUtc $b.nowUtc
    Assert-Match $ansZero.value ("0\.00 s off " + [regex]::Escape($pm) + " 0\.02 s")
}

Test-Case 'Headline last synced handles w32tm synced, diary fallback, empty 90d, and Linux' {
    $p = New-FractionClockFakeProbe -OffsetMs 12.0 -UncToUtcMs 15.0

    $bSync = New-FractionClockFixtureBundle -SyncedW32 $true -EmptyDiary $false
    $aSync = Format-FractionClockAnswerReading -PrimaryProbe $p -W32TimeResult $bSync.w32 -SyncDiaryResult $bSync.diary -Offline $false -NowUtc $bSync.nowUtc
    Assert-Match $aSync.value 'last synced 12/11/2026 12:15:00 PM, source time\.windows\.com,0x9'

    $bDiary = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $false
    $aDiary = Format-FractionClockAnswerReading -PrimaryProbe $p -W32TimeResult $bDiary.w32 -SyncDiaryResult $bDiary.diary -Offline $false -NowUtc $bDiary.nowUtc
    Assert-Match $aDiary.value 'last sync -- \(w32tm: unspecified; diary: event 35 at 2026-12-10T22:53:05Z\), source Local CMOS Clock'

    $bLin = New-FractionClockFixtureBundle -OnWindows $false
    $aLin = Format-FractionClockAnswerReading -PrimaryProbe $p -W32TimeResult $bLin.w32 -SyncDiaryResult $bLin.diary -Offline $false -NowUtc $bLin.nowUtc
    Assert-Match $aLin.value 'last synced -- \(windows only\), source -- \(windows only\)'
}

Test-Case 'Answer shows both sources when w32tm (unspecified) and the diary disagree' {
    $b = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $false
    $p = New-FractionClockFakeProbe -OffsetMs 351.226 -UncToUtcMs 19.570 -ObservedAtUtc $b.nowUtc
    $w32Last = $b.w32.readings | Where-Object { $_.key -eq 'last sync' }
    Assert-Equal $null $w32Last.value
    Assert-Equal 'unspecified' $w32Last.reason
    $ans = Format-FractionClockAnswerReading -PrimaryProbe $p -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -Offline $false -NowUtc $b.nowUtc
    Assert-Match $ans.value 'last sync -- \(w32tm: unspecified; diary: event 35 at \d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z\)'
    Assert-True ($ans.value -notmatch 'last synced') 'must not claim a plain sync when sources disagree'
    Assert-True ($ans.value -notmatch '15:46:14') 'id 37 time-data event must not be shown as a sync'
    $dataR = $b.diary.readings | Where-Object { $_.key -eq 'last time-data event' }
    Assert-Equal '2026-12-11T15:46:14Z' $dataR.value
}

Test-Case 'Kerberos check thresholds (< 60 OK, > 60 WARN, >= 300 FAIL, no server --) and exit codes' {
    $bSynced = New-FractionClockFixtureBundle -SyncedW32 $true -EmptyDiary $true
    $bCmos = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $true

    $pOk = New-FractionClockFakeProbe -OffsetMs 5000.0 -UncToUtcMs 20.0 -ObservedAtUtc $bSynced.nowUtc
    $sOk = [ordered]@{ probes = @($pOk); chains = @(); queriesUsed = 1; maxQueries = 6 }
    $rOk = Build-FractionClockReport -HostClockResult $bSynced.hostClk -W32TimeResult $bSynced.w32 -SyncDiaryResult $bSynced.diary -SntpResult $sOk -GeneratedAtUtc $bSynced.nowUtc
    $kOk = $rOk.checks | Where-Object { $_.key -eq 'work login (Kerberos)' }
    Assert-Equal 'OK' $kOk.status
    Assert-Equal 0 $rOk.exitCode

    $pWarn = New-FractionClockFakeProbe -OffsetMs 60500.0 -UncToUtcMs 100.0 -ObservedAtUtc $bSynced.nowUtc
    $sWarn = [ordered]@{ probes = @($pWarn); chains = @(); queriesUsed = 1; maxQueries = 6 }
    $rWarn = Build-FractionClockReport -HostClockResult $bSynced.hostClk -W32TimeResult $bSynced.w32 -SyncDiaryResult $bSynced.diary -SntpResult $sWarn -GeneratedAtUtc $bSynced.nowUtc
    $kWarn = $rWarn.checks | Where-Object { $_.key -eq 'work login (Kerberos)' }
    Assert-Equal 'WARN' $kWarn.status
    Assert-Equal 1 $rWarn.exitCode

    $rWarnStrict = Build-FractionClockReport -HostClockResult $bSynced.hostClk -W32TimeResult $bSynced.w32 -SyncDiaryResult $bSynced.diary -SntpResult $sWarn -Strict -GeneratedAtUtc $bSynced.nowUtc
    Assert-Equal 3 $rWarnStrict.exitCode

    $pNearFail = New-FractionClockFakeProbe -OffsetMs 299400.0 -UncToUtcMs 100.0 -ObservedAtUtc $bSynced.nowUtc
    $kNearFail = Build-FractionClockKerberosCheck -PrimaryProbe $pNearFail -Offline $false -NowUtc $bSynced.nowUtc
    Assert-Equal 'WARN' $kNearFail.status

    $pFail = New-FractionClockFakeProbe -OffsetMs -299950.0 -UncToUtcMs 100.0 -ObservedAtUtc $bSynced.nowUtc
    $sFail = [ordered]@{ probes = @($pFail); chains = @(); queriesUsed = 1; maxQueries = 6 }
    $rFail = Build-FractionClockReport -HostClockResult $bSynced.hostClk -W32TimeResult $bSynced.w32 -SyncDiaryResult $bSynced.diary -SntpResult $sFail -GeneratedAtUtc $bSynced.nowUtc
    $kFail = $rFail.checks | Where-Object { $_.key -eq 'work login (Kerberos)' }
    Assert-Equal 'FAIL' $kFail.status
    Assert-Equal 3 $rFail.exitCode

    $pTimeout = New-FractionClockFakeProbe -Status 'timeout' -Reason 'timeout after 2000 ms' -ObservedAtUtc $bCmos.nowUtc
    $sNoAns = [ordered]@{ probes = @($pTimeout); chains = @(); queriesUsed = 1; maxQueries = 6 }
    $rNoAns = Build-FractionClockReport -HostClockResult $bCmos.hostClk -W32TimeResult $bCmos.w32 -SyncDiaryResult $bCmos.diary -SntpResult $sNoAns -GeneratedAtUtc $bCmos.nowUtc
    $kNoAns = $rNoAns.checks | Where-Object { $_.key -eq 'work login (Kerberos)' }
    Assert-Equal 'WARN' $kNoAns.status
    Assert-Equal '-- (no server answered)' $kNoAns.detail
    Assert-Equal 3 $rNoAns.exitCode
}

Test-Case '-Offline mode emits 0 queries, -- offline in SNTP/chain/checks, and exit 1' {
    $b = New-FractionClockFixtureBundle -SyncedW32 $true -EmptyDiary $true
    $sOff = Build-FractionClockOfflineSntpResult -NowUtc $b.nowUtc
    Assert-Equal 0 $sOff.queriesUsed
    Assert-Equal 3 $sOff.probes.Count

    $rep = Build-FractionClockReport -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sOff -Offline -GeneratedAtUtc $b.nowUtc
    Assert-Equal 1 $rep.exitCode

    $kKerb = $rep.checks | Where-Object { $_.key -eq 'work login (Kerberos)' }
    $kReach = $rep.checks | Where-Object { $_.key -eq 'sntp reachability' }
    Assert-Equal 'WARN' $kKerb.status
    Assert-Equal '-- (offline)' $kKerb.detail
    Assert-Equal 'WARN' $kReach.status
    Assert-Equal '-- (offline)' $kReach.detail

    $sntpSec = $rep.sections | Where-Object { $_.id -eq 'sntp-time-nist-gov' }
    foreach ($rd in $sntpSec.readings) {
        Assert-Equal $null $rd.value
        Assert-Equal 'offline' $rd.reason
    }
    $chainSec = $rep.sections | Where-Object { $_.id -eq 'chain' }
    Assert-Equal 'offline' $chainSec.readings[0].reason
}

Test-Case 'Loopback FakeSntpServer integrates cleanly with Build-FractionClockReport' {
    $fixedUtc = Parse-DiaryUtcTime '2026-12-11T19:00:00.000Z'
    $clk = { $fixedUtc }.GetNewClosure()
    $s1 = Start-FakeSntpServer -Mode 'Normal' -Stratum 1 -RefId 'NIST' -OffsetSeconds 0.350 -RootDelaySeconds 0.002 -RootDispersionSeconds 0.001 -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    try {
        $b = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $true -NowUtc $fixedUtc
        $budget = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $p1 = Invoke-SntpProbe -HostName '127.0.0.1' -Port $s1.Port -TimeoutMs 1000 -Budget $budget
        $chain = Invoke-SntpChainClimb -StartProbe $p1 -Budget $budget -TimeoutMs 1000
        $sntp = [ordered]@{
            servers     = @('127.0.0.1')
            probes      = @($p1)
            chains      = @($chain)
            queriesUsed = $budget.queriesUsed
            maxQueries  = $budget.maxQueries
        }
        $rep = Build-FractionClockReport -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $fixedUtc
        $ans = ($rep.sections | Where-Object { $_.id -eq 'answer' }).readings[0]
        $pm = [string][char]0x00B1
        Assert-Match $ans.value ("0\.35 s slow " + [regex]::Escape($pm) + " 0\.01 s")
        Assert-Equal 1 $rep.exitCode
    } finally {
        Stop-FakeSntpServer -Server $s1
    }
}

Test-Case 'Rendered outputs at width 48 and 80 pass TangoLint (-Plain and NO_COLOR) and JSON round-trips' {
    $b = New-FractionClockFixtureBundle -SyncedW32 $false -EmptyDiary $false
    $pWin = New-FractionClockFakeProbe -HostName 'time.windows.com' -IpAddress '168.61.215.74' -Stratum 4 -RefId '86.77.84.80' -OffsetMs 393.82 -UncToUtcMs 29.12 -ObservedAtUtc $b.nowUtc
    $pNist = New-FractionClockFakeProbe -HostName 'time.nist.gov' -IpAddress '132.163.96.3' -Stratum 1 -RefId 'NIST' -OffsetMs 351.226 -UncToUtcMs 19.570 -ObservedAtUtc $b.nowUtc
    $sntp = [ordered]@{
        servers     = @('time.windows.com', 'time.nist.gov')
        probes      = @($pWin, $pNist)
        chains      = @()
        queriesUsed = 2
        maxQueries  = 6
    }
    $rep = Build-FractionClockReport -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc

    foreach ($w in @(48, 80)) {
        $linesPlain = Render-TangoReport -Report $rep -Width $w -Plain -NowUtc $b.nowUtc
        $issuesPlain = Test-TangoOutputLint -Lines $linesPlain -Width $w -Plain -Report $rep
        Assert-Equal 0 $issuesPlain.Count ("plain width $w : " + ($issuesPlain -join '; '))
    }

    $prevNoColor = $env:NO_COLOR
    try {
        $env:NO_COLOR = '1'
        $linesNoColor = Render-TangoReport -Report $rep -Width 48 -NowUtc $b.nowUtc
        $issuesNc = Test-TangoOutputLint -Lines $linesNoColor -Width 48 -Report $rep
        Assert-Equal 0 $issuesNc.Count ("NO_COLOR width 48 : " + ($issuesNc -join '; '))
    } finally {
        $env:NO_COLOR = $prevNoColor
    }

    $jsonText = ConvertTo-Json -InputObject $rep -Depth 10
    $rt = $jsonText | ConvertFrom-Json
    Assert-Equal '01-fraction-clock' $rt.instrument
    Assert-Equal 'fraction clock' $rt.app
    Assert-Equal 'hummer-warn-1' $rt.exitRule
    Assert-Equal 1 ([int]$rt.exitCode)
}

Test-Case 'CLI subprocess rejects negative -Width with exit 2 usage' {
    $isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psExe = if ($currentExe -match '(?i)pwsh|powershell') { $currentExe } elseif ($isUnix) { 'pwsh' } else { 'powershell.exe' }
    $appScript = Join-Path $appDir 'fraction-clock.ps1'
    $argList = if ($isUnix) {
        @('-NoProfile', '-File', $appScript, '-Width', '-1', '-Plain')
    } else {
        @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScript, '-Width', '-1', '-Plain')
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    if ($psi.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
        foreach ($a in $argList) { [void]$psi.ArgumentList.Add($a) }
    } else {
        $psi.Arguments = ($argList -join ' ')
    }
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()
    $outTxt = $proc.StandardOutput.ReadToEnd()
    $proc.WaitForExit()
    $code = $proc.ExitCode
    $proc.Dispose()

    Assert-Equal 2 $code
    Assert-Match $outTxt 'usage'
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
