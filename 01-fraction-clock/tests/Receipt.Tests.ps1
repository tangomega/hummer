<#
Script: 01-fraction-clock/tests/Receipt.Tests.ps1
What it does:
  Offline unit and integration tests for 01-fraction-clock/Receipt.ps1 and the 's'
  save-receipt key in shared/TangoScreen.ps1. Verifies strict 7-bit ASCII output,
  single-instant consistency across header/answer/chain/descent/ladder, privacy
  scrubbing of user and computer names, OS-specific receipt directories, non-clobbering
  disk writes, offline degradation, and 'receipt saved: <path>' footer feedback.
Inputs:
  Sanitized offline fixtures in 01-fraction-clock/tests/fixtures/ and temporary folders.
  Never queries live OS state, live clock, or the network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Offsets and uncertainties in ms or s; byte values in 0..127 (7-bit ASCII).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixturesDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'fraction-clock.ps1')

Reset-TestSuite

function New-ReceiptTestV2Data {
    <#
    What it does:
      Builds a deterministic offline v2 report at 2026-12-11T20:40:07.140Z (online true
      instant 2026-12-11T20:40:07.50Z with +360 ms offset, +/- 20 ms) from sanitized fixtures.
    Inputs:
      Offline [switch] - build offline report with zero SNTP answers.
    Outputs:
      Canonical v2 report hashtable from Build-FractionClockV2Data.
    Units:
      Offsets and uncertainties in ms or s.
    #>
    param([switch]$Offline)

    $laptopInstant = New-Object DateTime(2026, 12, 11, 20, 40, 7, 140, [DateTimeKind]::Utc)
    $bootInstant = $laptopInstant.AddHours(-3)
    $customTz = [TimeZoneInfo]::CreateCustomTimeZone('TestCST', [TimeSpan]::FromHours(-6), 'TestCST', 'TestCST')

    $hostResult = Build-HostClockReadings `
        -NowUtc $laptopInstant `
        -TimeZone $customTz `
        -OnWindows $true `
        -TickIncrement100Ns 156250 `
        -TickAdjustment100Ns 156250 `
        -TickAdjustmentDisabled $true `
        -StopwatchFrequencyHz 10000000 `
        -StopwatchIsHighResolution $true `
        -LastBootUtc $bootInstant `
        -SyncUncertaintyReason 'whole-second display'

    $statusLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-status-synced.txt')
    $sourceLines = Get-Content -LiteralPath (Join-Path $fixturesDir 'w32tm-source-ok.txt')
    $w32Result = Build-W32TimeReadings `
        -OnWindows $true `
        -ServiceStatus 'Running' `
        -ServiceStartType 'Automatic' `
        -RegistryType 'NTP' `
        -RegistryNtpServer 'time.windows.com,0x9' `
        -StatusLines $statusLines `
        -SourceLines $sourceLines `
        -PeersLines @() `
        -ObservedAtUtc $laptopInstant

    $diaryResult = Build-SyncDiaryReadings -Events @() -NowUtc $laptopInstant -OnWindows $true

    if ($Offline) {
        $sntpResult = Build-FractionClockOfflineSntpResult -NowUtc $laptopInstant
        return Build-FractionClockV2Data `
            -HostClockResult $hostResult `
            -W32TimeResult $w32Result `
            -SyncDiaryResult $diaryResult `
            -SntpResult $sntpResult `
            -Offline `
            -GeneratedAtUtc $laptopInstant
    }

    $probeObserved = $laptopInstant.AddSeconds(-2)
    $nistProbe = [ordered]@{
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
        offsetMs         = 360.0
        delayMs          = 38.0
        delayQuantumMs   = 0.001
        uncToServerMs    = 19.0
        uncToUtcMs       = 20.0
        observedAtUtc    = $probeObserved
        readings         = @()
    }
    $nistProbe.readings = Build-SntpProbeReadings -ProbeResult $nistProbe

    $chainReadings = Build-SntpChainReadings -StartHost 'time.nist.gov' -Hops @($nistProbe) -StopReason 'stratum 1 primary reference (NIST); top of ntp chain' -ObservedAtUtc $probeObserved
    $sntpResult = [ordered]@{
        servers     = @('time.nist.gov')
        probes      = @($nistProbe)
        chains      = @(
            [ordered]@{
                startHost     = 'time.nist.gov'
                hops          = @($nistProbe)
                stopReason    = 'stratum 1 primary reference (NIST); top of ntp chain'
                reachedTop    = $true
                observedAtUtc = $probeObserved
                readings      = $chainReadings
            }
        )
        queriesUsed = 1
        maxQueries  = 6
    }

    return Build-FractionClockV2Data `
        -HostClockResult $hostResult `
        -W32TimeResult $w32Result `
        -SyncDiaryResult $diaryResult `
        -SntpResult $sntpResult `
        -GeneratedAtUtc $laptopInstant
}

Test-Case 'Build-FractionClockReceiptLines emits strict 7-bit ASCII with version, single instant, answer, chain, 7 descent rows, and 25 ladder rows' {
    $v2Data = New-ReceiptTestV2Data
    $receiptLines = Build-FractionClockReceiptLines -V2Data $v2Data -ComputerName 'SYNTH-HOST' -UserName 'synthuser'
    $joinedReceipt = $receiptLines -join "`n"

    # Every single character in the receipt must be strict 7-bit ASCII (<= 127).
    $nonAsciiCount = 0
    for ($charIndex = 0; $charIndex -lt $joinedReceipt.Length; $charIndex++) {
        if ([int][char]$joinedReceipt[$charIndex] -gt 127) {
            $nonAsciiCount++
        }
    }
    Assert-Equal 0 $nonAsciiCount 'receipt must contain only 7-bit ASCII bytes'

    # Header with version and the single corrected UTC instant.
    $expectedVersion = Get-FractionClockVersion
    Assert-Match $joinedReceipt ([regex]::Escape("version ..... $expectedVersion"))
    Assert-Match $joinedReceipt 'instant ..... 2026-12-11T20:40:07\.50Z \+/- 0\.02 s'

    # Home answer and source chain.
    Assert-Match $joinedReceipt '-- HOME ANSWER --'
    Assert-Match $joinedReceipt 'your laptop is 0\.36 s slow \+/- 0\.02 s'
    Assert-Match $joinedReceipt '-- SOURCE CHAIN --'
    Assert-Match $joinedReceipt 'this laptop \. local clock \. M'
    Assert-Match $joinedReceipt '-> time\.nist\.gov \(stratum 1, rtt 38 ms, \+/- 20 ms\)'
    Assert-Match $joinedReceipt '-> UTC\(NIST\)'
    Assert-Match $joinedReceipt '-> UTC \.'

    # All 7 descent stair rows at the same instant.
    Assert-Match $joinedReceipt '-- OPINIONS TAKEN OFF --'
    foreach ($stairLabel in @('wall', 'world', 'day count', 'atoms', 'astronomers', 'sun-free', 'caesium')) {
        Assert-Match $joinedReceipt ("(?m)^" + [regex]::Escape($stairLabel) + '\s+')
    }
    Assert-Match $joinedReceipt '2026-12-11T20:40:44\.50 TAI'
    Assert-Match $joinedReceipt 'JD 2461386\.3611979'

    # Ladder positions (shorter, anchor, longer, handover, and cosmos).
    Assert-Match $joinedReceipt '-- THE LADDER --'
    foreach ($rungName in @('yoctosecond', 'millisecond', 'second', 'minute', 'hour', 'day', 'week', 'month', 'year', 'decade', 'century', 'millennium', 'age', 'epoch', 'period', 'era', 'eon', 'gigayear', 'universe')) {
        Assert-Match $joinedReceipt ("(?m)^" + [regex]::Escape($rungName) + '\s+')
    }
    Assert-Match $joinedReceipt '-- from here up, '
}

Test-Case 'Receipt scrubs computer name, user name, user paths, emails, and omits laptop active source detail' {
    $v2Data = New-ReceiptTestV2Data
    # Inject identifying host/user strings to prove the sanitizer removes all of them.
    $v2Data.howWeKnow.hops[0].detail = 'dc01.corp.local (MY-LAPTOP-99)'
    $v2Data.home.syncLine = 'set by alice at C:\Users\alice\log on MY-LAPTOP-99 (alice@example.org)'

    $receiptLines = Build-FractionClockReceiptLines -V2Data $v2Data -ComputerName 'MY-LAPTOP-99' -UserName 'alice'
    $joinedReceipt = $receiptLines -join "`n"

    Assert-NotMatch $joinedReceipt 'MY-LAPTOP-99'
    Assert-NotMatch $joinedReceipt 'dc01\.corp\.local'
    Assert-NotMatch $joinedReceipt '\balice\b'
    Assert-NotMatch $joinedReceipt 'alice@example\.org'
    Assert-Match $joinedReceipt '<host>'
    Assert-Match $joinedReceipt '<user>'
    Assert-Match $joinedReceipt '<email>'
}

Test-Case 'Get-FractionClockReceiptDirectory resolves Documents/fraction-clock on Windows and ~/fraction-clock on Linux' {
    $winDir = Get-FractionClockReceiptDirectory -OnWindows $true -DocumentsPath 'C:/FakeDocs'
    # Path.Combine so the expected value also builds on Linux, where Join-Path rejects the C: drive.
    Assert-Equal ([System.IO.Path]::Combine('C:/FakeDocs', 'fraction-clock')) $winDir

    $linuxDir = Get-FractionClockReceiptDirectory -OnWindows $false -HomePath '/home/pi'
    Assert-Equal (Join-Path '/home/pi' 'fraction-clock') $linuxDir
}

Test-Case 'Save-FractionClockReceipt writes ASCII receipt-<utc>.txt, avoids overwrite, and reports footer message' {
    $v2Data = New-ReceiptTestV2Data
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("hummer-receipt-test-" + [Guid]::NewGuid().ToString('N'))
    try {
        $firstSave = Save-FractionClockReceipt -V2Data $v2Data -Directory $tempRoot -ComputerName 'SYNTH-HOST' -UserName 'synthuser'
        Assert-Equal 'receipt-20261211T204007Z.txt' $firstSave.fileName
        Assert-True (Test-Path -LiteralPath $firstSave.path)
        Assert-Equal "receipt saved: $($firstSave.path)" $firstSave.message

        # Verify raw bytes on disk are strictly 7-bit ASCII (<= 127).
        $diskBytes = [System.IO.File]::ReadAllBytes($firstSave.path)
        $badBytes = 0
        foreach ($byteVal in $diskBytes) {
            if ($byteVal -gt 127) {
                $badBytes++
            }
        }
        Assert-Equal 0 $badBytes 'saved file on disk must be strictly 7-bit ASCII'

        # Saving again at the same UTC second keeps both files without overwriting.
        $secondSave = Save-FractionClockReceipt -V2Data $v2Data -Directory $tempRoot -ComputerName 'SYNTH-HOST' -UserName 'synthuser'
        Assert-Equal 'receipt-20261211T204007Z-2.txt' $secondSave.fileName
        Assert-True (Test-Path -LiteralPath $secondSave.path)
        Assert-NotEqual $firstSave.path $secondSave.path
    } finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force
        }
    }
}

Test-Case 'Offline receipt degrades cleanly to -- (offline) with whole seconds and zero invented decimals' {
    $offlineData = New-ReceiptTestV2Data -Offline
    $receiptLines = Build-FractionClockReceiptLines -V2Data $offlineData -ComputerName 'SYNTH-HOST' -UserName 'synthuser'
    $joinedReceipt = $receiptLines -join "`n"

    Assert-Match $joinedReceipt 'instant ..... 2026-12-11T20:40:07Z \+/- -- \(offline\)'
    Assert-Match $joinedReceipt 'your laptop is -- \(offline\)'
    Assert-Match $joinedReceipt 'JD 2461386 \+/- --'
}

Test-Case 'Key s saves receipt from any screen and shows receipt saved: <path> in footer' {
    Assert-Equal 'save' (Resolve-TangoScreenAction -Key 's')
    Assert-Equal 'save' (Resolve-TangoScreenAction -Key 'S')

    $v2Data = New-ReceiptTestV2Data
    $homeScreen = Build-FractionClockHomeScreen -V2Data $v2Data
    $knowScreen = Build-FractionClockHowWeKnowScreen -V2Data $v2Data -Width 100
    $descentScreen = Build-FractionClockDescentScreen -V2Data $v2Data -Width 100
    $ladderScreen = Build-FractionClockLadderScreen -V2Data $v2Data -Width 100
    $fixScreen = Build-FractionClockFixScreen -V2Data $v2Data

    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("fc-rcpt-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    $savedPaths = New-Object System.Collections.Generic.List[string]
    try {
        $saveCallback = {
            param($activeScreen)
            $savedRecord = Save-FractionClockReceipt -V2Data $v2Data -Directory $tempRoot -ActiveScreen $activeScreen -ComputerName 'SYNTH-HOST' -UserName 'synthuser'
            $savedPaths.Add($savedRecord.path)
            return $savedRecord
        }

        $emittedLines = New-Object System.Collections.Generic.List[string]
        # Press 's' on Home, How We Know, Ladder deep page (second), and Ladder Shorter sub-view, then quit.
        $sessionResult = Invoke-TangoScreenSession `
            -Screens @($homeScreen, $knowScreen, $descentScreen, $ladderScreen) `
            -FixScreen $fixScreen `
            -Width 100 `
            -PaceMs 0 `
            -NoAnim `
            -ScriptedKeys @('s', 'enter', 's', 'enter', 'enter', 'enter', 's', 'b', 'down', 's', 'q') `
            -OutWriter { param($lineText) $emittedLines.Add($lineText) } `
            -OnSave $saveCallback

        Assert-Equal 4 $savedPaths.Count 'expected 4 saved receipts across home, how-we-know, deep page, and ladder shorter'
        foreach ($savedFilePath in $savedPaths) {
            Assert-True (Test-Path -LiteralPath $savedFilePath) "missing saved receipt at $savedFilePath"
        }
        $deepReceiptContent = [System.IO.File]::ReadAllText($savedPaths[2], [System.Text.Encoding]::ASCII)
        Assert-Match $deepReceiptContent 'deep page \.\.\. second'

        $plainLines = @($emittedLines | ForEach-Object { Remove-TangoAnsi $_ })
        $joinedPlain = $plainLines -join "`n"
        $unwrappedPlain = $plainLines -join ''
        Assert-Match $joinedPlain 's receipt'
        Assert-Match $joinedPlain 'receipt saved:'
        Assert-Match $unwrappedPlain 'receipt-20261211T204007Z\.txt'
        Assert-Match $unwrappedPlain 'receipt-20261211T204007Z-2\.txt'
        Assert-Match $unwrappedPlain 'receipt-20261211T204007Z-3\.txt'
        Assert-Match $unwrappedPlain 'receipt-20261211T204007Z-4\.txt'

        $lintViolations = Test-TangoOutputLint -Lines $emittedLines.ToArray() -Width 100
        Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')
    } finally {
        if (Test-Path -LiteralPath $tempRoot) {
            Remove-Item -LiteralPath $tempRoot -Recurse -Force
        }
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
