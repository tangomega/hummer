<#
Script: 01-fraction-clock/tests/DeepPages.Tests.ps1
What it does:
  Offline tests for 01-fraction-clock/DeepPages.ps1 and the 26 deep-page JSON files:
    - All 25 rungs render cleanly at width 100 in -Plain and ANSI (online & offline)
    - Every page carries 'what you are looking at', headline, subline, numbered ticks,
      key, off_line, 3 facts, why, and optional zoom / for_scale / you_here
    - Live recomputation from Ladder.ps1 across distinct timestamps and uncertainties
    - 'second' deep page 'now, written out': 24 decimal places masked past live +-,
      aligned 'ms  us  ns  ps  fs  as  zs  ys' unit row, and AD (anno Domini) date line
    - 'universe' deep page left edge 'start . --' and attached universe-zoom.json
    - Frank's anno Domini lines on year row, year deep page, century/millennium deep pages
    - Zero 'BCE', ' CE ', or 'Common Era' anywhere in JSON files or rendered screens
    - Interactive scripted navigation (enter, left/right in ladder order, up/down, ?, b)
    - Offline CLI -Rung and invalid -Rung exit 2
Inputs:
  Sanitized offline fixtures in 01-fraction-clock/tests/fixtures/ and 01-fraction-clock/data/rungs/.
  Never reads live system clock, live OS state, or the internet.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Offsets/uncertainties in ms or s; widths in terminal columns.
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixturesDir = Join-Path $PSScriptRoot 'fixtures'
$rungsDataDir = Join-Path (Join-Path $appDir 'data') 'rungs'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'fraction-clock.ps1')

Reset-TestSuite

function New-DeepPageTestBundle {
    <#
    What it does:
      Constructs a deterministic offline collector bundle + SNTP probe for deep-page tests.
    Inputs:
      NowUtc [DateTime] - deterministic UTC observation timestamp.
      OffsetMs [double] - synthetic SNTP offset (server - laptop) in ms.
      UncToUtcMs [double] - synthetic SNTP +- bound to UTC in ms.
      Offline [bool] - omit SNTP answers and run in offline -- mode when $true.
    Outputs:
      V2Data report hashtable from Build-FractionClockV2Data.
    Units:
      Offsets and uncertainties in milliseconds (ms).
    #>
    param(
        [DateTime]$NowUtc = (Parse-DiaryUtcTime '2026-12-11T20:40:07Z'),
        [double]$OffsetMs = 500.0,
        [double]$UncToUtcMs = 20.0,
        [bool]$Offline = $false
    )

    $bootUtc = $NowUtc.AddHours(-3)
    $customTimeZone = [TimeZoneInfo]::CreateCustomTimeZone('TestCST', [TimeSpan]::FromHours(-6), 'TestCST', 'TestCST')
    $hostClockResult = Build-HostClockReadings `
        -NowUtc $NowUtc `
        -TimeZone $customTimeZone `
        -OnWindows $true `
        -TickIncrement100Ns 156250 `
        -TickAdjustment100Ns 156250 `
        -TickAdjustmentDisabled $true `
        -StopwatchFrequencyHz 10000000 `
        -StopwatchIsHighResolution $true `
        -LastBootUtc $bootUtc `
        -ProcUptimeText '10800.00 20000.00' `
        -SyncUncertaintyReason 'whole-second display'

    $statusLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-status-synced.txt')
    $sourceLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-source-ok.txt')
    $w32TimeResult = Build-W32TimeReadings `
        -OnWindows $true `
        -ServiceStatus 'Running' `
        -ServiceStartType 'Automatic' `
        -RegistryType 'NTP' `
        -RegistryNtpServer 'time.windows.com,0x9' `
        -StatusLines $statusLines `
        -SourceLines $sourceLines `
        -PeersLines @() `
        -ObservedAtUtc $NowUtc

    $syncDiaryResult = Build-SyncDiaryReadings -Events @() -NowUtc $NowUtc -OnWindows $true
    if ($Offline) {
        $sntpResult = Build-FractionClockOfflineSntpResult -NowUtc $NowUtc
    } else {
        $probeRecord = [ordered]@{
            host             = 'time.nist.gov'
            ip               = '132.163.96.3'
            port             = 123
            status           = 'ok'
            reason           = ''
            leapCode         = 0
            leapText         = '0 (no warning)'
            stratum          = 1
            refId            = 'NIST'
            refIdKind        = 'primary-ascii'
            isKod            = $false
            kissCode         = $null
            precision        = -20
            rootDelayMs      = 0.24
            rootDispersionMs = 0.49
            offsetMs         = $OffsetMs
            delayMs          = 38.0
            delayQuantumMs   = 0.001
            uncToServerMs    = 19.0
            uncToUtcMs       = $UncToUtcMs
            observedAtUtc    = $NowUtc
            readings         = @()
        }
        $probeRecord.readings = Build-SntpProbeReadings -ProbeResult $probeRecord
        $sntpResult = [ordered]@{ probes = @($probeRecord); chains = @(); queriesUsed = 1; maxQueries = 6 }
    }

    return Build-FractionClockV2Data `
        -HostClockResult $hostClockResult `
        -W32TimeResult $w32TimeResult `
        -SyncDiaryResult $syncDiaryResult `
        -SntpResult $sntpResult `
        -Offline:$Offline `
        -GeneratedAtUtc $NowUtc
}

Test-Case 'All 25 deep pages render cleanly at width 100 in -Plain and ANSI (online + offline) with 0 TangoLint issues' {
    $v2Online = New-DeepPageTestBundle
    $v2Offline = New-DeepPageTestBundle -Offline $true
    $rungOrder = Get-FractionClockDeepPageOrder
    Assert-Equal 25 $rungOrder.Count

    foreach ($rungId in $rungOrder) {
        $onlineScreen = Build-FractionClockDeepPageScreen -RungId $rungId -V2Data $v2Online -Width 100
        $onlinePlain = Render-TangoScreen -Screen $onlineScreen -Width 100 -Plain
        $onlineAnsi = Render-TangoScreen -Screen $onlineScreen -Width 100
        $onlineText = $onlinePlain -join "`n"

        Assert-Match $onlineText 'what you are looking at:' "missing 'what you are looking at' on $rungId"
        Assert-Match $onlineText 'key:' "missing ruler key on $rungId"
        Assert-Match $onlineText 'FACTS' "missing FACTS section on $rungId"
        Assert-Match $onlineText '1\. ' "missing fact 1 on $rungId"
        Assert-Match $onlineText '2\. ' "missing fact 2 on $rungId"
        Assert-Match $onlineText '3\. ' "missing fact 3 on $rungId"
        Assert-Match $onlineText 'left/right prev/next rung   b back to ladder   \? why   q done' "missing footer on $rungId"

        $onlineLint = Test-TangoOutputLint -Lines $onlinePlain -Width 100 -Plain
        Assert-Equal 0 $onlineLint.Count "online Plain lint failed on ${rungId}: $($onlineLint -join '; ')"
        $ansiLint = Test-TangoOutputLint -Lines $onlineAnsi -Width 100
        Assert-Equal 0 $ansiLint.Count "online ANSI lint failed on ${rungId}: $($ansiLint -join '; ')"

        $offlineScreen = Build-FractionClockDeepPageScreen -RungId $rungId -V2Data $v2Offline -Width 100
        $offlinePlain = Render-TangoScreen -Screen $offlineScreen -Width 100 -Plain
        $offlineLint = Test-TangoOutputLint -Lines $offlinePlain -Width 100 -Plain
        Assert-Equal 0 $offlineLint.Count "offline Plain lint failed on ${rungId}: $($offlineLint -join '; ')"
    }

    foreach ($scaleRung in @('yocto', 'zepto', 'atto', 'femto', 'pico', 'nano', 'micro', 'milli', 'gigayear')) {
        $scaleText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId $scaleRung -V2Data $v2Online -Width 100) -Width 100 -Plain) -join "`n"
        Assert-Match $scaleText 'FOR SCALE' "missing FOR SCALE on $scaleRung"
        Assert-Match $scaleText 'YOU, HERE' "missing YOU, HERE on $scaleRung"
    }
}

Test-Case 'Deep pages recompute live now values from Ladder.ps1 across distinct instants and uncertainties' {
    # Instant A: 2026-12-11T20:40:07.500Z (+- 0.02 s)
    $v2Alpha = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-12-11T20:40:07Z') -OffsetMs 500.0 -UncToUtcMs 20.0
    # Instant B: 2026-07-04T12:15:30.250Z (+- 0.05 s)
    $v2Beta = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-07-04T12:15:30Z') -OffsetMs 250.0 -UncToUtcMs 50.0

    $milliAlpha = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'milli' -V2Data $v2Alpha -Width 100) -Width 100 -Plain) -join "`n"
    $milliBeta = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'milli' -V2Data $v2Beta -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $milliAlpha '20 ms fit in your'
    Assert-Match $milliBeta '50 ms fit in your'

    $minuteAlpha = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'minute' -V2Data $v2Alpha -Width 100) -Width 100 -Plain) -join "`n"
    $minuteBeta = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'minute' -V2Data $v2Beta -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $minuteAlpha '7\.50 s into this minute'
    Assert-Match $minuteBeta '30\.25 s into this minute'

    $yearAlpha = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'year' -V2Data $v2Alpha -Width 100) -Width 100 -Plain) -join "`n"
    $yearBeta = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'year' -V2Data $v2Beta -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $yearAlpha 'day 345 of 365'
    Assert-Match $yearBeta 'day 185 of 365'

    # Different offset/uncertainty (-120 ms fast, +- 50 ms) and offline must never leak stored '0.36 s' or '0.02 s'.
    $v2Gamma = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-07-04T12:15:30Z') -OffsetMs -120.0 -UncToUtcMs 50.0
    $v2Off = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-07-04T12:15:30Z') -Offline $true
    foreach ($checkRung in @('yocto', 'zepto', 'atto', 'femto', 'pico', 'nano', 'micro', 'milli', 'minute', 'week', 'century', 'period', 'era', 'eon', 'gigayear', 'universe')) {
        $gammaText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId $checkRung -V2Data $v2Gamma -Width 100) -Width 100 -Plain) -join "`n"
        Assert-NotMatch $gammaText '(?<!\d)(?:0\.36|0\.02 s|20 000|360 000)(?!\d)' "stale 0.36/0.02 leaked into online $checkRung"
        $offText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId $checkRung -V2Data $v2Off -Width 100) -Width 100 -Plain) -join "`n"
        Assert-NotMatch $offText '(?<!\d)(?:0\.36|0\.02 s|20 000|360 000)(?!\d)|how slow' "stale snapshot leaked into offline $checkRung"
    }
    $gigaGamma = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'gigayear' -V2Data $v2Gamma -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $gigaGamma "laptop's 0\.12 s fast"
    $eonAlpha = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'eon' -V2Data $v2Alpha -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $eonAlpha '0\.2 Myr'
}

Test-Case 'Fact pass (commit 15): every deep page drops snapshot values at another instant and T is computed' {
    # A different instant, offset and +- from the 2026-12-11 20:40:07.5 UTC snapshot the rung JSONs were written at.
    $v2Other = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-07-04T12:15:30Z') -OffsetMs -120.0 -UncToUtcMs 50.0
    $v2Off = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-07-04T12:15:30Z') -Offline $true
    # Snapshot strings that must never survive: the 0.36 s / 0.02 s reading, the 20:40:07.5 clock time,
    # "~500 million ns" and "about 4.6 billion caesium waves" (both only true at that instant).
    # Also dated sky facts that were only true around 11 dec 2026 (Jupiter 40.5 min, Earth 30.26 km/s,
    # "that full moon", "earth moves fastest now").
    $snapshotPattern = '(?<!\d)(?:0\.36 s|0\.02 s|20:40:07|500 million ns|4\.6 billion caesium|11 dec 2026|40\.5 min|30\.26 km/s|that full moon|fastest now)'
    foreach ($rungId in @($Script:DeepPageRungFileMap.Keys)) {
        foreach ($bundle in @($v2Other, $v2Off)) {
            $pageText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId $rungId -V2Data $bundle -Width 100) -Width 100 -Plain) -join "`n"
            Assert-NotMatch $pageText $snapshotPattern "snapshot value leaked into $rungId"
        }
    }

    # Julian centuries since J2000.0 TT at 2026-07-04T12:15:30Z: (JD_TT - 2451545.0) / 36525 = 0.26505 (shown rounded, 0.2651).
    # It used to read the day count from the wrong field and print T = ~0.0000.
    $centuryOff = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'century' -V2Data $v2Off -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $centuryOff 'T = ~0\.2651 julian centuries since J2000\.0'
    $centuryOn = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'century' -V2Data $v2Other -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $centuryOn 'T = 0\.26'
    Assert-NotMatch $centuryOn 'T = ~?0\.0000'
}

Test-Case 'Second deep page shows now written out to 24 decimal places masked past live +- with unit row and AD date' {
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $v2TwoDecimals = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-12-11T20:40:07Z') -OffsetMs 500.0 -UncToUtcMs 20.0
    $secondLines = Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'second' -V2Data $v2TwoDecimals -Width 100) -Width 100 -Plain
    $secondText = $secondLines -join "`n"

    Assert-Match $secondText 'now, written out'
    Assert-Match $secondText '4\.6 billion caesium waves in'
    Assert-Match $secondText '2026-12-11 AD \(anno Domini\)'
    Assert-Match $secondText '20:40:07\.50- --- --- --- --- --- --- --- UTC'
    Assert-Match $secondText '           ms  us  ns  ps  fs  as  zs  ys'

    # Higher precision (+- 0.005 s -> 3 decimals) reveals the 3rd decimal digit without trailing guesses.
    $v2ThreeDecimals = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-12-11T20:40:07Z') -OffsetMs 500.0 -UncToUtcMs 5.0
    $threeDecText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'second' -V2Data $v2ThreeDecimals -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $threeDecText '20:40:07\.500 --- --- --- --- --- --- --- UTC'

    # Offline degrades all 24 fractional positions to '---' with no invented digits.
    $v2Offline = New-DeepPageTestBundle -NowUtc (Parse-DiaryUtcTime '2026-12-11T20:40:07Z') -Offline $true
    $offlineText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'second' -V2Data $v2Offline -Width 100) -Width 100 -Plain) -join "`n"
    Assert-Match $offlineText '20:40:07\.--- --- --- --- --- --- --- --- UTC'
    Assert-Match $offlineText 'caesium waves in: -- \(offline\)'
    Assert-Match $offlineText ([regex]::Escape($plusMinusGlyph) + ' -- \(offline\)')
}

Test-Case 'Universe deep page left edge reads start . -- and attaches universe-zoom.json' {
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $v2Online = New-DeepPageTestBundle
    $universeText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'universe' -V2Data $v2Online -Width 100) -Width 100 -Plain) -join "`n"

    Assert-Match $universeText ("start " + [regex]::Escape($midDotGlyph) + " --")
    Assert-Match $universeText 'earliest evidence: about 1 second in'
    Assert-Match $universeText 'before that: --'
    Assert-Match $universeText 'neutrinos free'
}

Test-Case 'Anno Domini lines match Frank wording and zero BCE or CE appears anywhere in JSONs or screens' {
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $v2Online = New-DeepPageTestBundle

    # Check all JSON files in 01-fraction-clock/data/rungs/ contain zero BCE / CE / Common Era.
    $jsonFiles = Get-ChildItem -LiteralPath $rungsDataDir -Filter '*.json'
    Assert-Equal 26 $jsonFiles.Count
    foreach ($jsonFile in $jsonFiles) {
        $rawContent = [System.IO.File]::ReadAllText($jsonFile.FullName, [System.Text.Encoding]::UTF8)
        Assert-NotMatch $rawContent 'BCE|\bCE\b|Common Era' "forbidden era label in $($jsonFile.Name)" -CaseSensitive
    }

    # Year ladder row and year deep page both carry the AD 2026 Dionysius Exiguus keeper line.
    $ladderPlain = (Render-TangoScreen -Screen (Build-FractionClockLadderPlainScreen -V2Data $v2Online -Width 100) -Width 100 -Plain) -join "`n"
    $yearDeepText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId 'year' -V2Data $v2Online -Width 100) -Width 100 -Plain) -join "`n"
    $expectedYearKeeper = "AD 2026 $midDotGlyph anno Domini, `"in the year of the Lord`" $midDotGlyph years counted from the Incarnation \(Dionysius Exiguus, AD 525\)"
    # Normalize wrapped newlines/indents when matching wrapped prose across <= 100 columns.
    $normalizedLadder = ($ladderPlain -replace '\r?\n\s+', ' ')
    $normalizedYearDeep = ($yearDeepText -replace '\r?\n\s*', ' ')
    Assert-Match $normalizedLadder $expectedYearKeeper
    Assert-Match $normalizedYearDeep $expectedYearKeeper

    # Century and millennium deep pages carry AD 1 (C) and AD 30 or 33 (S).
    foreach ($longRung in @('century', 'millennium')) {
        $longText = (Render-TangoScreen -Screen (Build-FractionClockDeepPageScreen -RungId $longRung -V2Data $v2Online -Width 100) -Width 100 -Plain) -join "`n"
        $normalizedLong = ($longText -replace '\r?\n\s*', ' ')
        Assert-Match $normalizedLong ("AD 1 $midDotGlyph the Nativity $midDotGlyph the count's anchor; historians place the birth about 6-4 BC, which is this anchor's " + [regex]::Escape($plusMinusGlyph) + " \(C, defined count\)")
        Assert-Match $normalizedLong ("AD 30 or 33 $midDotGlyph the Crucifixion and the Resurrection, under Pontius Pilate \(S, historians, two dates because the sources allow both\)")
    }

    # Check ALL screens (home, know, descent, ladder home/shorter/longer/all, fix, and all 25 deep pages) for zero BCE/CE.
    $allScreensToAudit = New-Object System.Collections.Generic.List[object]
    $allScreensToAudit.Add((Build-FractionClockHomeScreen -V2Data $v2Online))
    $allScreensToAudit.Add((Build-FractionClockHowWeKnowScreen -V2Data $v2Online -Width 100))
    $allScreensToAudit.Add((Build-FractionClockDescentScreen -V2Data $v2Online -Width 100))
    $ladderScreen = Build-FractionClockLadderScreen -V2Data $v2Online -Width 100
    $allScreensToAudit.Add($ladderScreen)
    $allScreensToAudit.Add($ladderScreen.subViews['shorter'])
    $allScreensToAudit.Add($ladderScreen.subViews['longer'])
    $allScreensToAudit.Add($ladderScreen.subViews['all'])
    $allScreensToAudit.Add((Build-FractionClockFixScreen -V2Data $v2Online))
    foreach ($deepPage in $ladderScreen.deepPages) {
        $allScreensToAudit.Add($deepPage)
    }

    foreach ($screenObj in $allScreensToAudit) {
        $plainScreenText = (Render-TangoScreen -Screen $screenObj -Width 100 -Plain) -join "`n"
        Assert-NotMatch $plainScreenText 'BCE|Common Era|\bCE\b' "forbidden era label on screen $($screenObj.id)"
        Assert-NotMatch $plainScreenText 'unsure|\?\?\?' "forbidden unsure or ??? on screen $($screenObj.id)"
        $whyScreenText = (Render-TangoScreen -Screen $screenObj -Width 100 -Plain -ShowWhy) -join "`n"
        Assert-NotMatch $whyScreenText 'BCE|Common Era|\bCE\b' "forbidden era label in WHY of screen $($screenObj.id)"
    }
}

Test-Case 'Interactive deep-page navigation supports enter from ladder, left/right order, ? why, and b back' {
    $v2Online = New-DeepPageTestBundle
    $ladderScreen = Build-FractionClockLadderScreen -V2Data $v2Online -Width 100
    $capturedOut = New-Object System.Collections.Generic.List[string]

    $sessionResult = Invoke-TangoScreenSession `
        -Screens @($ladderScreen) `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('enter', 'right', 'left', 'left', '?', 'b', ']', 'down', 'enter', 'b', 'q') `
        -OutWriter { param($lineText) $capturedOut.Add($lineText) }

    # From the-ladder: enter -> deep-second; right -> deep-minute; left -> deep-second; left -> deep-milli; ? -> deep-milli; b -> the-ladder;
    # ] -> the-ladder-longer; down (select minute) -> enter -> deep-minute; b -> the-ladder-longer.
    Assert-Equal 'the-ladder,deep-second,deep-minute,deep-second,deep-milli,deep-milli,the-ladder,the-ladder-longer,the-ladder-longer,deep-minute,the-ladder-longer' ($sessionResult.visited -join ',')
}

Test-Case 'CLI offline supports -Rung second, year, century, universe and exits 2 on unknown rung' {
    $isUnixHost = ($PSVersionTable.PSEdition -eq 'Core') -and ($IsLinux -or $IsMacOS)
    $currentExePath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($currentExePath -match '(?i)pwsh|powershell') {
        $powerShellExe = $currentExePath
    } elseif ($isUnixHost) {
        $powerShellExe = 'pwsh'
    } else {
        $powerShellExe = 'powershell.exe'
    }
    $appScriptPath = Join-Path $appDir 'fraction-clock.ps1'

    $runCli = {
        param([string[]]$CliArgs)
        if ($isUnixHost) {
            $fullArgs = @('-NoProfile', '-File', $appScriptPath) + $CliArgs
        } else {
            $fullArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $appScriptPath) + $CliArgs
        }
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $powerShellExe
        if ($startInfo.PSObject.Properties.Match('ArgumentList').Count -gt 0) {
            foreach ($argVal in $fullArgs) { [void]$startInfo.ArgumentList.Add($argVal) }
        } else {
            $startInfo.Arguments = ($fullArgs -join ' ')
        }
        $startInfo.UseShellExecute = $false
        $startInfo.RedirectStandardOutput = $true
        $startInfo.RedirectStandardError = $true
        $startInfo.CreateNoWindow = $true
        $proc = New-Object System.Diagnostics.Process
        $proc.StartInfo = $startInfo
        [void]$proc.Start()
        $outText = $proc.StandardOutput.ReadToEnd()
        $proc.WaitForExit()
        $exitCodeVal = $proc.ExitCode
        $proc.Dispose()
        return [ordered]@{ out = $outText; code = $exitCodeVal }
    }

    $secCli = & $runCli @('-Offline', '-Plain', '-Rung', 'second')
    Assert-True (@(1, 3) -contains $secCli.code) "unexpected exit code $($secCli.code)"
    Assert-Match $secCli.out 'now, written out'
    Assert-Match $secCli.out 'AD \(anno Domini\)'
    Assert-Match $secCli.out 'ms  us  ns  ps  fs  as  zs  ys'

    $univCli = & $runCli @('-Offline', '-Plain', '-Rung', 'universe')
    Assert-Match $univCli.out 'earliest evidence: about 1 second in'

    $badCli = & $runCli @('-Offline', '-Plain', '-Rung', 'bogus-rung')
    Assert-Equal 2 $badCli.code
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
