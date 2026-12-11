# 01-fraction-clock/tests/SntpClient.Tests.ps1
# Strictly offline tests for SntpClient.ps1 using pure fixtures and loopback FakeSntpServer.ps1.
# Never queries live DNS or external NTP servers. Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'SntpClient.ps1')
. (Join-Path $PSScriptRoot 'FakeSntpServer.ps1')

Reset-TestSuite

function Get-SntpReadingByKey {
    param($Readings, [string]$Key)
    return ($Readings | Where-Object { $_.key -eq $Key } | Select-Object -First 1)
}

Test-Case 'NTP timestamp and 16.16 short round-trip + request byte 0x23' {
    $t1 = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.250Z', [DateTimeKind]::Utc)
    $req = New-SntpRequestPacket -TransmitUtc $t1
    Assert-Equal 48 $req.Length
    Assert-Equal 0x23 ([int]$req[0])

    $dec = ConvertFrom-NtpTimestampBytes -Bytes $req -Offset 40
    Assert-False $dec.isZero
    $diffMs = [Math]::Abs(($dec.utc - $t1).TotalMilliseconds)
    Assert-True ($diffMs -lt 0.001) "timestamp diff $diffMs ms"

    $sBytes = ConvertTo-NtpShortBytes -Seconds 0.015625 -Unsigned
    $sVal = ConvertFrom-NtpShortUnsigned -Bytes $sBytes -Offset 0
    Assert-True ([Math]::Abs($sVal - 0.015625) -lt 0.0001)

    $negBytes = ConvertTo-NtpShortBytes -Seconds -0.00390625
    $negVal = ConvertFrom-NtpShortSigned -Bytes $negBytes -Offset 0
    Assert-True ([Math]::Abs($negVal + 0.00390625) -lt 0.0001)
}

Test-Case 'Pure offset, delay, and two uncertainty bounds match RFC 5905 math and precision rule' {
    $t1 = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.000Z', [DateTimeKind]::Utc)
    $t4 = $t1.AddMilliseconds(24.0)
    $t2 = $t1.AddMilliseconds(108.0)
    $t3 = $t1.AddMilliseconds(112.0)

    $req = New-SntpRequestPacket -TransmitUtc $t1
    $resp = New-Object byte[] 48
    $resp[0] = 0x24
    $resp[1] = 2
    $resp[2] = 6
    $resp[3] = 236
    [Array]::Copy((ConvertTo-NtpShortBytes -Seconds 0.008), 0, $resp, 4, 4)
    [Array]::Copy((ConvertTo-NtpShortBytes -Seconds 0.012 -Unsigned), 0, $resp, 8, 4)
    $resp[12] = 198; $resp[13] = 51; $resp[14] = 100; $resp[15] = 1
    [Array]::Copy($req, 40, $resp, 24, 8)
    [Array]::Copy((ConvertTo-NtpTimestampBytes -UtcTime $t2), 0, $resp, 32, 8)
    [Array]::Copy((ConvertTo-NtpTimestampBytes -UtcTime $t3), 0, $resp, 40, 8)

    $orig = New-Object byte[] 8
    [Array]::Copy($req, 40, $orig, 0, 8)

    $parsed = Parse-SntpResponsePacket -Bytes $resp -ExpectedOriginBytes $orig -T1Utc $t1 -T4Utc $t4 -StopwatchFrequencyHz 10000000
    Assert-Equal 'ok' $parsed.status
    Assert-True ([Math]::Abs($parsed.delayMs - 20.0) -lt 0.01)
    Assert-True ([Math]::Abs($parsed.offsetMs - 98.0) -lt 0.01)
    Assert-True ([Math]::Abs($parsed.uncToServerMs - 10.0) -lt 0.01)
    Assert-True ([Math]::Abs($parsed.uncToUtcMs - 26.0) -lt 0.01)

    $pm = [string][char]0x00B1
    $readings = Build-SntpProbeReadings -ProbeResult ([ordered]@{
        host = 'test.ntp'; ip = '198.51.100.2'; port = 123
        status = $parsed.status; reason = $parsed.reason
        leapCode = $parsed.leapCode; leapText = $parsed.leapText
        stratum = $parsed.stratum; refId = $parsed.refId; refIdKind = $parsed.refIdKind
        isKod = $parsed.isKod; kissCode = $parsed.kissCode; precision = $parsed.precision
        rootDelayMs = $parsed.rootDelayMs; rootDispersionMs = $parsed.rootDispersionMs
        offsetMs = $parsed.offsetMs; delayMs = $parsed.delayMs; delayQuantumMs = $parsed.delayQuantumMs
        uncToServerMs = $parsed.uncToServerMs; uncToUtcMs = $parsed.uncToUtcMs
        observedAtUtc = $t4
    })

    $offR = Get-SntpReadingByKey $readings 'offset'
    Assert-Equal 'M' $offR.provenance
    Assert-Equal 'ms' $offR.unit
    $offText = (Format-TangoReadingText -Reading $offR -NowUtc $t4).text
    Assert-Match $offText ('^98 ' + [regex]::Escape($pm) + '26 ms')

    $toSrvR = Get-SntpReadingByKey $readings ($pm + ' to server')
    Assert-Equal 'C' $toSrvR.provenance
    Assert-Equal '10' $toSrvR.value

    $toUtcR = Get-SntpReadingByKey $readings ($pm + ' to UTC')
    Assert-Equal 'C' $toUtcR.provenance
    Assert-Equal '26' $toUtcR.value

    foreach ($sKey in @('stratum', 'refid', 'root delay', 'root dispersion', 'leap indicator')) {
        Assert-Equal 'S' (Get-SntpReadingByKey $readings $sKey).provenance
    }
}

Test-Case 'Packet parser rejects short packets, wrong mode, origin mismatch, and zero T3' {
    $t1 = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00Z', [DateTimeKind]::Utc)
    $t4 = $t1.AddMilliseconds(5)
    $orig = New-Object byte[] 8
    $orig[0] = 0xAA

    $short = Parse-SntpResponsePacket -Bytes (New-Object byte[] 12) -ExpectedOriginBytes $orig -T1Utc $t1 -T4Utc $t4
    Assert-Equal 'invalid' $short.status
    Assert-Match $short.reason 'shorter than 48'

    $badMode = New-Object byte[] 48
    $badMode[0] = 0x23
    $badMode[1] = 2
    [Array]::Copy($orig, 0, $badMode, 24, 8)
    $rMode = Parse-SntpResponsePacket -Bytes $badMode -ExpectedOriginBytes $orig -T1Utc $t1 -T4Utc $t4
    Assert-Equal 'invalid' $rMode.status
    Assert-Match $rMode.reason 'unexpected ntp mode'

    $badOrig = New-Object byte[] 48
    $badOrig[0] = 0x24
    $badOrig[1] = 2
    $rOrig = Parse-SntpResponsePacket -Bytes $badOrig -ExpectedOriginBytes $orig -T1Utc $t1 -T4Utc $t4
    Assert-Equal 'invalid' $rOrig.status
    Assert-Match $rOrig.reason 'origin timestamp mismatch'

    $zeroT3 = New-Object byte[] 48
    $zeroT3[0] = 0x24
    $zeroT3[1] = 2
    [Array]::Copy($orig, 0, $zeroT3, 24, 8)
    $rZero = Parse-SntpResponsePacket -Bytes $zeroT3 -ExpectedOriginBytes $orig -T1Utc $t1 -T4Utc $t4
    Assert-Equal 'invalid' $rZero.status
    Assert-Match $rZero.reason 'timestamp is zero'
}

Test-Case 'Test-SntpPublicIpv4 classifies private, loopback, CGNAT, doc, multicast, and public IPs' {
    $priv10 = (@('10', '1', '2', '3') -join '.')
    $priv172 = (@('172', '16', '5', '4') -join '.')
    $priv192 = (@('192', '168', '1', '1') -join '.')
    Assert-False (Test-SntpPublicIpv4 $priv10).isPublic
    Assert-False (Test-SntpPublicIpv4 $priv172).isPublic
    Assert-False (Test-SntpPublicIpv4 $priv192).isPublic
    Assert-False (Test-SntpPublicIpv4 '127.0.0.1').isPublic
    Assert-False (Test-SntpPublicIpv4 '100.64.0.1').isPublic
    Assert-False (Test-SntpPublicIpv4 '169.254.1.1').isPublic
    Assert-False (Test-SntpPublicIpv4 '192.0.2.1').isPublic
    Assert-False (Test-SntpPublicIpv4 '224.0.0.1').isPublic
    Assert-True (Test-SntpPublicIpv4 '132.163.96.1').isPublic
    Assert-True (Test-SntpPublicIpv4 '20.101.57.9').isPublic
}

Test-Case 'FakeSntpServer Normal mode answers once with expected offset, uncertainties, stratum, refid, leap' {
    $fixedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.000Z', [DateTimeKind]::Utc)
    $clk = { $fixedUtc }.GetNewClosure()
    $srv = Start-FakeSntpServer -Mode 'Normal' -Stratum 2 -RefId '198.51.100.9' -OffsetSeconds 0.120 -RootDelaySeconds 0.006 -RootDispersionSeconds 0.004 -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    try {
        $pm = [string][char]0x00B1
        $budget = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $res = Invoke-SntpProbe -HostName '127.0.0.1' -Port $srv.Port -TimeoutMs 1000 -Budget $budget
        Assert-Equal 'ok' $res.status
        Assert-Equal 2 $res.stratum
        Assert-Equal '198.51.100.9' $res.refId
        Assert-Equal 1 $srv.State.RequestCount
        Assert-True ([Math]::Abs($res.offsetMs - 120.0) -lt 0.1) "offset=$($res.offsetMs)"
        Assert-True ([Math]::Abs($res.delayMs - 20.0) -lt 0.1) "delay=$($res.delayMs)"
        Assert-NotEqual $null (Get-SntpReadingByKey $res.readings ($pm + ' to server')).value
        Assert-NotEqual $null (Get-SntpReadingByKey $res.readings ($pm + ' to UTC')).value
    } finally {
        Stop-FakeSntpServer -Server $srv
    }
}

Test-Case 'FakeSntpServer KodRate, Timeout, and Leap3 modes degrade cleanly to -- with reasons' {
    $fixedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.000Z', [DateTimeKind]::Utc)
    $clk = { $fixedUtc }.GetNewClosure()
    $kodSrv = Start-FakeSntpServer -Mode 'KodRate' -KissCode 'RATE' -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    $tmoSrv = Start-FakeSntpServer -Mode 'Timeout'
    $leapSrv = Start-FakeSntpServer -Mode 'Leap3' -Stratum 16 -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    try {
        $pm = [string][char]0x00B1

        $bKod = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $rKod = Invoke-SntpProbe -HostName '127.0.0.1' -Port $kodSrv.Port -TimeoutMs 1000 -Budget $bKod
        Assert-Equal 'kod' $rKod.status
        Assert-Equal 'RATE' $rKod.kissCode
        Assert-Equal $null (Get-SntpReadingByKey $rKod.readings 'offset').value
        Assert-Match (Get-SntpReadingByKey $rKod.readings 'offset').reason 'kiss-o-death \(RATE\)'
        Assert-Equal 'RATE' (Get-SntpReadingByKey $rKod.readings 'refid').value
        Assert-Equal 1 $kodSrv.State.RequestCount

        $bTmo = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $rTmo = Invoke-SntpProbe -HostName '127.0.0.1' -Port $tmoSrv.Port -TimeoutMs 300 -Budget $bTmo
        Assert-Equal 'timeout' $rTmo.status
        Assert-Equal $null (Get-SntpReadingByKey $rTmo.readings 'offset').value
        Assert-Match (Get-SntpReadingByKey $rTmo.readings 'offset').reason 'timeout'
        Assert-Equal 1 $tmoSrv.State.RequestCount

        $bLeap = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $rLeap = Invoke-SntpProbe -HostName '127.0.0.1' -Port $leapSrv.Port -TimeoutMs 1000 -Budget $bLeap
        Assert-Equal 'unsynchronized' $rLeap.status
        Assert-Equal $null (Get-SntpReadingByKey $rLeap.readings ($pm + ' to UTC')).value
        Assert-Match (Get-SntpReadingByKey $rLeap.readings 'offset').reason 'leap indicator 3'
        Assert-Match (Get-SntpReadingByKey $rLeap.readings 'leap indicator').value '^3 '
        Assert-Equal 1 $leapSrv.State.RequestCount
    } finally {
        Stop-FakeSntpServer -Server $kodSrv
        Stop-FakeSntpServer -Server $tmoSrv
        Stop-FakeSntpServer -Server $leapSrv
    }
}

Test-Case 'Chain climb follows public hops to stratum 1 GPS and stops on private or silent upstreams' {
    $fixedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.000Z', [DateTimeKind]::Utc)
    $clk = { $fixedUtc }.GetNewClosure()
    $s1 = Start-FakeSntpServer -Mode 'Normal' -Stratum 1 -RefId 'GPS' -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    $s2 = Start-FakeSntpServer -Mode 'Normal' -Stratum 2 -RefId '203.0.113.11' -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    $s3 = Start-FakeSntpServer -Mode 'Normal' -Stratum 3 -RefId '203.0.113.10' -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    $privRef = (@('10', '20', '30', '40') -join '.')
    $sPriv = Start-FakeSntpServer -Mode 'Normal' -Stratum 2 -RefId $privRef -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    $sDead = Start-FakeSntpServer -Mode 'Timeout'
    $sChildOfDead = Start-FakeSntpServer -Mode 'Normal' -Stratum 2 -RefId '203.0.113.55' -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    try {
        $map = @{
            '203.0.113.10' = @{ host = '127.0.0.1'; port = $s2.Port }
            '203.0.113.11' = @{ host = '127.0.0.1'; port = $s1.Port }
            '203.0.113.55' = @{ host = '127.0.0.1'; port = $sDead.Port }
        }
        $resolver = { param($ip) if ($map.ContainsKey($ip)) { return $map[$ip] }; return $null }

        $b1 = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $pStart = Invoke-SntpProbe -HostName '127.0.0.1' -Port $s3.Port -TimeoutMs 1000 -Budget $b1
        $chain1 = Invoke-SntpChainClimb -StartProbe $pStart -Budget $b1 -TimeoutMs 1000 -HopResolver $resolver
        Assert-True $chain1.reachedTop
        Assert-Equal 3 $chain1.hops.Count
        Assert-Equal 3 $b1.queriesUsed
        Assert-Match $chain1.stopReason 'stratum 1 primary reference \(GPS\)'

        $b2 = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $pPriv = Invoke-SntpProbe -HostName '127.0.0.1' -Port $sPriv.Port -TimeoutMs 1000 -Budget $b2
        $chain2 = Invoke-SntpChainClimb -StartProbe $pPriv -Budget $b2 -TimeoutMs 1000
        Assert-False $chain2.reachedTop
        Assert-Equal 1 $b2.queriesUsed
        Assert-Match $chain2.stopReason 'private or non-routable \(rfc1918\)'

        $b3 = New-SntpQueryBudget -MaxQueries 6 -RateState @{} -BlockedState @{} -ClockUtc $clk -ElapsedMsOverride 22.0
        $pDead = Invoke-SntpProbe -HostName '127.0.0.1' -Port $sChildOfDead.Port -TimeoutMs 300 -Budget $b3
        $chain3 = Invoke-SntpChainClimb -StartProbe $pDead -Budget $b3 -TimeoutMs 300 -HopResolver $resolver
        Assert-False $chain3.reachedTop
        Assert-Equal 2 $b3.queriesUsed
        Assert-Match $chain3.stopReason 'did not answer'
    } finally {
        Stop-FakeSntpServer -Server $s1
        Stop-FakeSntpServer -Server $s2
        Stop-FakeSntpServer -Server $s3
        Stop-FakeSntpServer -Server $sPriv
        Stop-FakeSntpServer -Server $sDead
        Stop-FakeSntpServer -Server $sChildOfDead
    }
}

Test-Case 'Rate limit and budget enforce 1 query/server/run, 4s minimum, and 6-query ceiling' {
    $startUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00Z', [DateTimeKind]::Utc)
    $srv = Start-FakeSntpServer -Mode 'Normal' -Stratum 1 -RefId 'ATOM' -BaseUtc $startUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    try {
        $clockBox = @{ now = $startUtc }
        $clk = { $clockBox.now }.GetNewClosure()
        $rate = @{}
        $blk = @{}

        $bRun1 = New-SntpQueryBudget -MaxQueries 6 -RateState $rate -BlockedState $blk -ClockUtc $clk -ElapsedMsOverride 22.0
        $p1 = Invoke-SntpProbe -HostName '127.0.0.1' -Port $srv.Port -TimeoutMs 1000 -Budget $bRun1
        $pDup = Invoke-SntpProbe -HostName '127.0.0.1' -Port $srv.Port -TimeoutMs 1000 -Budget $bRun1
        Assert-Equal 'ok' $p1.status
        Assert-Equal 'skipped' $pDup.status
        Assert-Match $pDup.reason 'already queried this run'
        Assert-Equal 1 $srv.State.RequestCount

        $clockBox.now = $clockBox.now.AddSeconds(2.0)
        $bRun2 = New-SntpQueryBudget -MaxQueries 6 -RateState $rate -BlockedState $blk -ClockUtc $clk -ElapsedMsOverride 22.0
        $pTooSoon = Invoke-SntpProbe -HostName '127.0.0.1' -Port $srv.Port -TimeoutMs 1000 -Budget $bRun2
        Assert-Equal 'skipped' $pTooSoon.status
        Assert-Match $pTooSoon.reason '4-second minimum'
        Assert-Equal 1 $srv.State.RequestCount

        $clockBox.now = $clockBox.now.AddSeconds(2.5)
        $bRun3 = New-SntpQueryBudget -MaxQueries 6 -RateState $rate -BlockedState $blk -ClockUtc $clk -ElapsedMsOverride 22.0
        $pAllowed = Invoke-SntpProbe -HostName '127.0.0.1' -Port $srv.Port -TimeoutMs 1000 -Budget $bRun3
        Assert-Equal 'ok' $pAllowed.status
        Assert-Equal 2 $srv.State.RequestCount

        Assert-Throws { New-SntpQueryBudget -MaxQueries 7 } 'MaxQueries'
        Assert-Throws { New-SntpQueryBudget -MinIntervalSeconds 3 } 'MinIntervalSeconds'
    } finally {
        Stop-FakeSntpServer -Server $srv
    }
}

Test-Case 'Get-SntpReadings caps total queries at 6 even across 8 servers and climbs' {
    $fixedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.000Z', [DateTimeKind]::Utc)
    $clk = { $fixedUtc }.GetNewClosure()
    $srvs = @()
    for ($i = 0; $i -lt 8; $i++) {
        $srvs += Start-FakeSntpServer -Mode 'Normal' -Stratum 2 -RefId '203.0.113.99' -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    }
    try {
        $rate = @{}
        $blk = @{}
        $b = New-SntpQueryBudget -MaxQueries 6 -RateState $rate -BlockedState $blk -ClockUtc $clk -ElapsedMsOverride 22.0
        $results = @()
        foreach ($s in $srvs) {
            $results += Invoke-SntpProbe -HostName '127.0.0.1' -Port $s.Port -TimeoutMs 1000 -Budget $b
        }
        Assert-Equal 6 $b.queriesUsed
        Assert-Equal 'skipped' $results[6].status
        Assert-Equal 'skipped' $results[7].status
        Assert-Equal 0 $srvs[6].State.RequestCount
        Assert-Equal 0 $srvs[7].State.RequestCount
    } finally {
        foreach ($s in $srvs) { Stop-FakeSntpServer -Server $s }
    }
}

Test-Case 'Default servers and TangoLint output check at widths 48 and 80' {
    $defs = Get-SntpDefaultServers
    Assert-Equal 3 $defs.Count
    Assert-Equal 'time.windows.com' $defs[0]
    Assert-Equal 'pool.ntp.org' $defs[1]
    Assert-Equal 'time.nist.gov' $defs[2]

    $fixedUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00.000Z', [DateTimeKind]::Utc)
    $clk = { $fixedUtc }.GetNewClosure()
    $s1 = Start-FakeSntpServer -Mode 'Normal' -Stratum 1 -RefId 'NIST' -OffsetSeconds -0.045 -RootDelaySeconds 0.002 -RootDispersionSeconds 0.001 -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    $s2 = Start-FakeSntpServer -Mode 'Normal' -Stratum 2 -RefId '203.0.113.20' -OffsetSeconds -0.042 -RootDelaySeconds 0.008 -RootDispersionSeconds 0.005 -BaseUtc $fixedUtc -OneWayDelayMs 10.0 -ServerProcMs 2.0
    try {
        $rate = @{}
        $blk = @{}
        $b = New-SntpQueryBudget -MaxQueries 6 -RateState $rate -BlockedState $blk -ClockUtc $clk -ElapsedMsOverride 22.0
        $p1 = Invoke-SntpProbe -HostName '127.0.0.1' -Port $s2.Port -TimeoutMs 1000 -Budget $b
        $map = @{ '203.0.113.20' = @{ host = '127.0.0.1'; port = $s1.Port } }
        $chain = Invoke-SntpChainClimb -StartProbe $p1 -Budget $b -TimeoutMs 1000 -HopResolver { param($ip) $map[$ip] }.GetNewClosure()

        $sntpObj = [ordered]@{
            servers     = @('127.0.0.1')
            probes      = @($p1)
            chains      = @($chain)
            queriesUsed = $b.queriesUsed
            maxQueries  = $b.maxQueries
            budget      = $b
        }
        $rep = Build-SntpReport -SntpResult $sntpObj -GeneratedAtUtc $p1.observedAtUtc
        foreach ($w in @(48, 80)) {
            $lines = Render-TangoReport -Report $rep -Width $w -Plain -NowUtc $p1.observedAtUtc
            $issues = Test-TangoOutputLint -Lines $lines -Width $w -Plain -Report $rep
            Assert-Equal 0 $issues.Count ("lint width $w : " + ($issues -join '; '))
        }
    } finally {
        Stop-FakeSntpServer -Server $s1
        Stop-FakeSntpServer -Server $s2
    }
}

Test-Case 'Sanitized live SNTP capture fixture is labeled, privacy-clean, and lint-clean at width 48' {
    $fixPath = Join-Path (Join-Path $PSScriptRoot 'fixtures') 'sntp-live-capture.json'
    Assert-True (Test-Path -LiteralPath $fixPath) 'missing sntp-live-capture.json'
    $rawTxt = Get-Content -LiteralPath $fixPath -Raw -Encoding UTF8
    Assert-NotMatch $rawTxt '\b(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3})\b' 'private IP in sntp-live-capture.json'

    $fix = $rawTxt | ConvertFrom-Json
    Assert-Match ([string]$fix.source) 'captured from host'
    Assert-True ($null -ne $fix.capturedAtUtc) 'missing capturedAtUtc'
    Assert-True ([int]$fix.queriesUsed -le 6) "queriesUsed $($fix.queriesUsed) exceeded 6"

    $issues = Test-TangoOutputLint -Lines @($fix.renderedWidth48) -Width 48 -Plain -Report $fix.report
    Assert-Equal 0 $issues.Count ("live fixture lint : " + ($issues -join '; '))

    $joined = @($fix.renderedWidth48) -join "`n"
    Assert-NotMatch $joined 'round-trip delay \.+ 3\b' 'round-trip delay line truncated'
    Assert-Match $joined ([regex]::Escape(' ' + ([string][char]0x00B7) + ' S'))
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
