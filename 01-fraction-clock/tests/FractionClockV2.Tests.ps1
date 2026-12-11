# 01-fraction-clock/tests/FractionClockV2.Tests.ps1
# Strictly offline tests for 01-fraction-clock v2 screens, ruler maths, v2 JSON schema, and -Detail compat.
# Never reads live system clock, live OS state, or the internet. Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'fraction-clock.ps1')

Reset-TestSuite

function New-V2TestProbe {
    param(
        [string]$HostName = 'time.nist.gov',
        [string]$IpAddress = '132.163.96.3',
        [string]$Status = 'ok',
        [string]$Reason = '',
        [int]$Stratum = 1,
        [string]$RefId = 'NIST',
        [double]$OffsetMs = 360.0,
        [double]$DelayMs = 38.0,
        [double]$UncToUtcMs = 20.0,
        [DateTime]$ObservedAtUtc = (Parse-DiaryUtcTime '2026-12-11T19:19:19Z')
    )
    $res = [ordered]@{
        host             = $HostName
        ip               = $IpAddress
        port             = 123
        status           = $Status
        reason           = $Reason
        leapCode         = if ($Status -eq 'ok') { 0 } else { $null }
        leapText         = if ($Status -eq 'ok') { '0 (no warning)' } else { $null }
        stratum          = if ($Status -eq 'ok') { $Stratum } else { $null }
        refId            = if ($Status -eq 'ok') { $RefId } else { $null }
        refIdKind        = if ($Status -eq 'ok') { 'primary-ascii' } else { $null }
        isKod            = $false
        kissCode         = $null
        precision        = -20
        rootDelayMs      = 0.24
        rootDispersionMs = 0.49
        offsetMs         = $OffsetMs
        delayMs          = $DelayMs
        delayQuantumMs   = 0.001
        uncToServerMs    = $DelayMs / 2.0
        uncToUtcMs       = $UncToUtcMs
        observedAtUtc    = $ObservedAtUtc
        readings         = @()
    }
    $res.readings = Build-SntpProbeReadings -ProbeResult $res
    return $res
}

function New-V2TestBundle {
    param(
        [bool]$SyncedW32 = $false,
        [bool]$EmptyDiary = $false,
        [bool]$OnWindows = $true,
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
            -ServiceStatus 'Running' `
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

    return [ordered]@{ hostClk = $hostClk; w32 = $w32; diary = $diary; nowUtc = $NowUtc }
}

Test-Case 'Ruler maths scales 1-2-5, places slow left / fast right, handles zero collision and offline --' {
    Assert-Equal 0.5 (Select-FractionClockRulerHalfSpan -OffsetSec 0.36 -UncertaintySec 0.02)
    Assert-Equal 0.05 (Select-FractionClockRulerHalfSpan -OffsetSec 0.005 -UncertaintySec 0.01)
    Assert-Equal 2000.0 (Select-FractionClockRulerHalfSpan -OffsetSec 1000.0 -UncertaintySec 1.0)

    $rSlow = Build-FractionClockRuler -OffsetSec 0.36 -UncertaintySec 0.02 -RulerWidth 51
    Assert-True $rSlow.hasReading
    Assert-Equal 25 $rSlow.centerCol
    Assert-Equal 7 $rSlow.laptopCol
    Assert-Equal 6 $rSlow.barStartCol
    Assert-Equal 8 $rSlow.barEndCol
    Assert-Equal 3 $rSlow.lines.Count

    $rFast = Build-FractionClockRuler -OffsetSec -0.25 -UncertaintySec 0.02 -RulerWidth 51
    Assert-Equal 0.5 $rFast.halfSpanSec
    Assert-True ($rFast.laptopCol -gt $rFast.centerCol) 'fast clock sits right of true time'

    $rZero = Build-FractionClockRuler -OffsetSec 0.0 -UncertaintySec 0.01 -RulerWidth 51
    Assert-Equal 25 $rZero.laptopCol
    Assert-Equal 4 $rZero.lines.Count 'colliding you and true time labels split cleanly to two lines'

    $rOff = Build-FractionClockRuler -OffsetSec $null -UncertaintySec $null -RulerWidth 51 -OfflineReason 'offline'
    Assert-False $rOff.hasReading
    Assert-Equal $null $rOff.laptopCol
    $offTxt = ($rOff.lines | ForEach-Object { Format-TangoScreenLine -Line $_ -Width 100 }) -join "`n"
    Assert-Match $offTxt '-- \(offline\)'
    Assert-NotMatch $offTxt '\byou\b'
}

Test-Case 'Home screen -Plain renders answer, ruler, sync line, footer and passes width 100 TangoLint' {
    $pm = $Script:TangoScreenGlyph.PlusMinus
    $b = New-V2TestBundle -SyncedW32 $false -EmptyDiary $false
    $p = New-V2TestProbe -OffsetMs 360.0 -UncToUtcMs 20.0 -DelayMs 38.0 -ObservedAtUtc $b.nowUtc
    $sntp = [ordered]@{ probes = @($p); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2 = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    $homeScr = Build-FractionClockHomeScreen -V2Data $v2
    $lines = Render-TangoScreen -Screen $homeScr -Width 100 -Plain
    $joined = $lines -join "`n"

    Assert-Match $joined 'what you are looking at:'
    Assert-Match $joined ("your laptop is 0\.36 s slow " + [regex]::Escape($pm) + " 0\.02 s  M")
    Assert-Match $joined 'you'
    Assert-Match $joined 'true time'
    Assert-Match $joined 'set 2026-12-10T22:53:05Z \(diary id 35; w32tm unspecified\) - running on its own crystal since'
    Assert-Match $joined 'enter how we know   f fix it   \? why   q done'

    $lint = Test-TangoOutputLint -Lines $lines -Width 100 -Plain
    Assert-Equal 0 $lint.Count ($lint -join '; ')
}

Test-Case 'How We Know screen -Plain renders full clock chain and checks cleanly' {
    $pm = $Script:TangoScreenGlyph.PlusMinus
    $b = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $p = New-V2TestProbe -HostName 'time.nist.gov' -Stratum 1 -RefId 'NIST' -OffsetMs 360.0 -DelayMs 37.92 -UncToUtcMs 20.0 -ObservedAtUtc $b.nowUtc
    $sntp = [ordered]@{ probes = @($p); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2 = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    $knowScr = Build-FractionClockHowWeKnowScreen -V2Data $v2 -Width 100
    $lines = Render-TangoScreen -Screen $knowScr -Width 100 -Plain
    $joined = $lines -join "`n"

    Assert-Match $joined 'this laptop'
    Assert-Match $joined ("time\.nist\.gov \(stratum 1, rtt 38 ms, " + [regex]::Escape($pm) + " 20 ms\)")
    Assert-Match $joined 'UTC\(NIST\)'
    Assert-Match $joined 'about 450 clocks in about 80 labs, computed near Paris a month later'
    Assert-Match $joined 'work login \(Kerberos\)'
    Assert-Match $joined 'w32time sync'
    Assert-Match $joined '\[ OK \]'

    $pFrac = New-V2TestProbe -HostName 'time.nist.gov' -Stratum 1 -RefId 'NIST' -OffsetMs 120.0 -DelayMs 38.4110 -UncToUtcMs 20.0 -ObservedAtUtc $b.nowUtc
    $v2Frac = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult ([ordered]@{ probes = @($pFrac); chains = @(); queriesUsed = 1; maxQueries = 6 }) -GeneratedAtUtc $b.nowUtc
    $knowFrac = (Render-TangoScreen -Screen (Build-FractionClockHowWeKnowScreen -V2Data $v2Frac -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $knowFrac ("time\.nist\.gov \(stratum 1, rtt 38 ms, " + [regex]::Escape($pm) + " 20 ms\)")

    $lint = Test-TangoOutputLint -Lines $lines -Width 100 -Plain
    Assert-Equal 0 $lint.Count ($lint -join '; ')
}

Test-Case 'Stratum > 1 chain stopping early degrades primary reference to -- instead of claiming UTC(NIST)' {
    $b = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $p2 = New-V2TestProbe -HostName 'pool.ntp.org' -Stratum 2 -RefId '10.0.0.1' -OffsetMs 350.0 -DelayMs 30.0 -UncToUtcMs 45.0 -ObservedAtUtc $b.nowUtc
    $ch = [ordered]@{
        startHost     = 'pool.ntp.org'
        hops          = @($p2)
        stopReason    = 'upstream refid 10.0.0.1 is private; hidden upstream'
        reachedTop    = $false
        observedAtUtc = $b.nowUtc
    }
    $sntp = [ordered]@{ probes = @($p2); chains = @($ch); queriesUsed = 1; maxQueries = 6 }
    $v2 = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    $knowScr = Build-FractionClockHowWeKnowScreen -V2Data $v2 -Width 100
    $joined = (Render-TangoScreen -Screen $knowScr -Width 100 -Plain) -join "`n"

    Assert-NotMatch $joined 'UTC\(NIST\)'
    Assert-Match $joined 'primary reference'
    Assert-Match $joined '-- \(upstream refid 10\.0\.0\.1 is private; hidden upstream\)'
    $refReading = ($v2.sections | Where-Object { $_.id -eq 'how-we-know' }).readings | Where-Object { $_.key -eq 'reference' }
    Assert-Equal $null $refReading.value
    Assert-Match $refReading.reason 'private'
}

Test-Case 'Fix-it screen explains w32tm /resync needs admin and never modifies state' {
    $b = New-V2TestBundle -SyncedW32 $false -EmptyDiary $true
    $sOff = Build-FractionClockOfflineSntpResult -NowUtc $b.nowUtc
    $v2 = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sOff -Offline -GeneratedAtUtc $b.nowUtc
    $fixScr = Build-FractionClockFixScreen -V2Data $v2
    $lines = Render-TangoScreen -Screen $fixScr -Width 100 -Plain
    $joined = $lines -join "`n"

    Assert-Match $joined 'read-only'
    Assert-Match $joined 'w32tm /resync requires an administrator terminal'
    Assert-Match $joined 'ask before running'
    $lint = Test-TangoOutputLint -Lines $lines -Width 100 -Plain
    Assert-Equal 0 $lint.Count ($lint -join '; ')
}

Test-Case 'v2 -Json schema passes TangoLint, contains home/howWeKnow/ruler, and round-trips' {
    $b = New-V2TestBundle -SyncedW32 $false -EmptyDiary $false
    $p = New-V2TestProbe -OffsetMs 360.0 -UncToUtcMs 20.0 -ObservedAtUtc $b.nowUtc
    $sntp = [ordered]@{ probes = @($p); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2 = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    $lint = Test-TangoOutputLint -Report $v2
    Assert-Equal 0 $lint.Count ($lint -join '; ')

    $jsonText = ConvertTo-Json -InputObject $v2 -Depth 10
    $rt = $jsonText | ConvertFrom-Json
    Assert-Equal '01-fraction-clock' $rt.instrument
    Assert-Equal 'fraction clock' $rt.app
    Assert-Equal 2 ([int]$rt.schemaVersion)
    Assert-Equal 'hummer-warn-1' $rt.exitRule
    Assert-Equal 1 ([int]$rt.exitCode)
    Assert-Equal 'slow' $rt.home.direction
    Assert-Equal 'time.nist.gov' $rt.home.primaryHost
    Assert-Equal 51 ([int]$rt.home.ruler.width)
    Assert-Equal 4 ($rt.howWeKnow.hops.Count)
    Assert-Equal 2 ($rt.checks.Count)
}

Test-Case 'CLI offline -Plain renders v2 screens and -Detail preserves v1 full readout' {
    $isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psExe = if ($currentExe -match '(?i)pwsh|powershell') { $currentExe } elseif ($isUnix) { 'pwsh' } else { 'powershell.exe' }
    $appScript = Join-Path $appDir 'fraction-clock.ps1'

    $runCli = {
        param([string[]]$Extra)
        $argList = if ($isUnix) { @('-NoProfile', '-File', $appScript) + $Extra } else { @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScript) + $Extra }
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
        return [ordered]@{ out = $outTxt; code = $code }
    }

    $v2Res = & $runCli @('-Offline', '-Plain')
    Assert-True (@(1, 3) -contains $v2Res.code) "offline exit code should be 1 or 3, got $($v2Res.code)"
    Assert-Match $v2Res.out 'what you are looking at:'
    Assert-Match $v2Res.out 'about 450 clocks in about 80 labs'

    $v1Res = & $runCli @('-Offline', '-Plain', '-Detail', '-Width', '80')
    Assert-Equal $v2Res.code $v1Res.code
    Assert-Match $v1Res.out 'HOST CLOCK'
    Assert-Match $v1Res.out 'SYNC DIARY \(90D\)'
}

Test-Case 'VERSION file matches screen headers, -Json, -Detail, and -Version switch' {
    $expectedVer = [System.IO.File]::ReadAllText((Join-Path $appDir 'VERSION'), [System.Text.Encoding]::ASCII).Trim()
    Assert-Equal '2.0.0-dev' $expectedVer
    Assert-Equal $expectedVer (Get-FractionClockVersion)

    $b = New-V2TestBundle -SyncedW32 $true -EmptyDiary $true
    $p = New-V2TestProbe -OffsetMs 100.0 -UncToUtcMs 20.0 -ObservedAtUtc $b.nowUtc
    $sntp = [ordered]@{ probes = @($p); chains = @(); queriesUsed = 1; maxQueries = 6 }

    $v2 = Build-FractionClockV2Data -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    Assert-Equal $expectedVer $v2.version
    $v2Rt = (ConvertTo-Json -InputObject $v2 -Depth 10) | ConvertFrom-Json
    Assert-Equal $expectedVer $v2Rt.version

    $mark = 't' + [char]0x25B8
    $homeLines = Render-TangoScreen -Screen (Build-FractionClockHomeScreen -V2Data $v2) -Width 100 -Plain
    $knowLines = Render-TangoScreen -Screen (Build-FractionClockHowWeKnowScreen -V2Data $v2 -Width 100) -Width 100 -Plain
    Assert-True ($homeLines[0].StartsWith("$mark fraction clock $expectedVer")) "home header missing version: $($homeLines[0])"
    Assert-True ($knowLines[0].StartsWith("$mark fraction clock $expectedVer")) "know header missing version: $($knowLines[0])"

    $v1 = Build-FractionClockReport -HostClockResult $b.hostClk -W32TimeResult $b.w32 -SyncDiaryResult $b.diary -SntpResult $sntp -GeneratedAtUtc $b.nowUtc
    Assert-Equal $expectedVer $v1.version
    $v1Lines = Render-TangoReport -Report $v1 -Width 80 -Plain -NowUtc $b.nowUtc
    Assert-Equal "$mark 01-FRACTION-CLOCK $expectedVer" $v1Lines[0]

    $isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psExe = if ($currentExe -match '(?i)pwsh|powershell') { $currentExe } elseif ($isUnix) { 'pwsh' } else { 'powershell.exe' }
    $appScript = Join-Path $appDir 'fraction-clock.ps1'
    $argList = if ($isUnix) { @('-NoProfile', '-File', $appScript, '-Version') } else { @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScript, '-Version') }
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
    $outTxt = $proc.StandardOutput.ReadToEnd().Trim()
    $proc.WaitForExit()
    $code = $proc.ExitCode
    $proc.Dispose()

    Assert-Equal 0 $code
    Assert-Equal $expectedVer $outTxt
}

Test-Case 'Logo drop never appears in -Plain, returns instantly with -NoAnim, and finishes within 1.5 s paced' {
    $tri = [string][char]0x25B8
    $midDot = [string][char]0x00B7

    $plainFrames = New-Object System.Collections.Generic.List[string]
    $resPlain = Show-FractionClockLogoDrop -Version '2.0.0-dev' -Plain -ForceRender -FrameWriter { param($f) $plainFrames.Add($f) }
    Assert-False $resPlain.shown
    Assert-Equal 0 $plainFrames.Count

    $fastFrames = New-Object System.Collections.Generic.List[string]
    $resFast = Show-FractionClockLogoDrop -Version '2.0.0-dev' -NoAnim -ForceRender -FrameWriter { param($f) $fastFrames.Add($f) }
    Assert-True $resFast.shown
    Assert-True ($resFast.elapsedMs -lt 250) "expected instant -NoAnim logo drop (<250 ms), got $($resFast.elapsedMs) ms"
    Assert-Equal 6 $fastFrames.Count
    Assert-Equal 't' $fastFrames[0]
    Assert-Equal ('t' + $tri) $fastFrames[1]
    Assert-Equal ('t' + $tri + 's') $fastFrames[2]
    Assert-Equal ('t' + $tri + 's (tick)') $fastFrames[3]
    Assert-Equal ('t' + $tri + 's') $fastFrames[4]
    Assert-Equal ("tangoSHELL $midDot fraction clock 2.0.0-dev") $fastFrames[5]

    $pacedFrames = New-Object System.Collections.Generic.List[string]
    $resPaced = Show-FractionClockLogoDrop -Version '2.0.0-dev' -ForceRender -FrameWriter { param($f) $pacedFrames.Add($f) }
    Assert-True $resPaced.shown
    Assert-True ($resPaced.elapsedMs -ge 800 -and $resPaced.elapsedMs -lt 1500) "expected paced logo drop in 800..1499 ms, got $($resPaced.elapsedMs) ms"
    Assert-Equal 6 $pacedFrames.Count

    # CLI -Offline -Plain never includes the logo drop
    $isUnix = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $psExe = if ($currentExe -match '(?i)pwsh|powershell') { $currentExe } elseif ($isUnix) { 'pwsh' } else { 'powershell.exe' }
    $appScript = Join-Path $appDir 'fraction-clock.ps1'
    $argList = if ($isUnix) { @('-NoProfile', '-File', $appScript, '-Offline', '-Plain') } else { @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScript, '-Offline', '-Plain') }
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
    $cliPlain = $proc.StandardOutput.ReadToEnd()
    $proc.WaitForExit()
    $proc.Dispose()
    Assert-NotMatch $cliPlain 'tangoSHELL'
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
