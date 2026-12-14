<#
Script: 02-since-breakfast/tests/PeerSource.Tests.ps1
What it does:
  Offline tests for sources/PeerSource.ps1: a peer's model gives readings labelled S with the peer
  named, its own bound, reason and observation time kept; only its own M readings are taken (its
  S and C readings, relays from other peers, replay rows and unknown quantities never are); one
  bad reading is rejected with its reason and the rest kept; a clock ahead gives no value with
  'peer clock ahead by N s'; no peer set gives '--' with the reason; a loopback fake peer answers
  a live read, and a closed port gives 'peer did not answer'. Pure tests use a fixed receive time.
Inputs:
  Hand-written model JSON; a loopback TCP port chosen by the system. No outside network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; seconds.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path (Join-Path $chapterDir 'sources') 'PeerSource.ps1')

Reset-TestSuite

$Script:PeerModelJson = @'
{
  "app": "since breakfast",
  "replay": { "rooms": [ { "room": "kitchen" } ] },
  "here": { "readings": [
    { "room": "laptop", "sensor": "zone0", "quantity": "chip", "celsius": 41.85, "uncertainty_c": null,
      "uncertainty_reason": "accuracy not documented", "reason": "", "step_c": 1.0, "label": "M",
      "source": "Windows counter", "kind": "live", "observed_utc": "2026-12-14T17:00:00.000Z", "note": "not room air" },
    { "room": "outside", "sensor": "nws:KXYZ", "quantity": "outside air", "celsius": null, "uncertainty_c": null,
      "uncertainty_reason": "", "reason": "location not set", "step_c": null, "label": "S",
      "source": "weather.gov", "kind": "live", "observed_utc": "2026-12-14T17:00:01.000Z", "note": "" },
    { "room": "kitchen", "sensor": "T1", "quantity": "air", "celsius": 20.0, "uncertainty_c": null,
      "uncertainty_reason": "accuracy not stated by source", "reason": "", "step_c": null, "label": "S",
      "source": "replay", "kind": "replay", "observed_utc": "", "recorded_local": "2016-01-12 11:30:00", "note": "" },
    { "room": "garage", "sensor": "x", "quantity": "mood", "celsius": 3.0, "uncertainty_c": 0.1,
      "uncertainty_reason": "", "reason": "", "step_c": null, "label": "M", "source": "x", "kind": "live",
      "observed_utc": "2026-12-14T17:00:00.000Z", "note": "" }
  ] }
}
'@

# The instant the fixture answers 'arrived here': 5 s after the chip reading was taken there.
$Script:PeerReceivedUtc = [DateTime]::SpecifyKind([DateTime]::ParseExact('2026-12-14 17:00:05', 'yyyy-MM-dd HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture), [DateTimeKind]::Utc)

function New-PeerModelJson {
    <# A peer model whose 'here' holds the given reading objects. #>
    param([object[]]$Readings)
    return (ConvertTo-Json -InputObject ([ordered]@{ app = 'since breakfast'; here = [ordered]@{ readings = @($Readings) } }) -Depth 6)
}

function New-PeerFixtureReading {
    <# One reading as a peer's model.json carries it; override fields with -Fields. #>
    param([hashtable]$Fields = @{})
    $reading = [ordered]@{ room = 'laptop'; sensor = 'zone0'; quantity = 'chip'; celsius = 40.85; uncertainty_c = $null
        uncertainty_reason = 'accuracy not documented'; reason = ''; step_c = 1.0; label = 'M'; source = 'Windows counter'
        kind = 'live'; observed_utc = '2026-12-14T17:00:00.000Z'; note = '' }
    foreach ($key in $Fields.Keys) { $reading[$key] = $Fields[$key] }
    return $reading
}

Test-Case 'peer readings are S, name the peer, and keep its bound, reason and time' {
    $readings = @(Build-PeerReadings -JsonText $Script:PeerModelJson -PeerName 'spare laptop' -RoundTripSeconds 0.04 -ObservedUtc $Script:PeerReceivedUtc)
    Assert-Equal 1 $readings.Count 'S row, replay row and unknown quantity left out'
    Assert-Equal 'spare laptop laptop' $readings[0].room
    Assert-Equal 'S' $readings[0].label
    Assert-Equal 41.85 ([double]$readings[0].celsius)
    Assert-Equal 'accuracy not documented' $readings[0].uncertainty_reason
    Assert-Match $readings[0].source 'peer spare laptop \(M there, Windows counter\); fetched in 0\.0 s'
    Assert-Match ([string]$readings[0].observed_utc) '^2026-12-14T17:00:00'
}

Test-Case 'only what the peer measured: S and C readings left out, an unknown M kept with its reason' {
    $json = New-PeerModelJson -Readings @(
        (New-PeerFixtureReading -Fields @{ room = 'outside'; quantity = 'outside air'; label = 'S'; source = 'weather.gov'; celsius = 3.2; uncertainty_reason = 'not stated' }),
        (New-PeerFixtureReading -Fields @{ label = 'C'; source = 'computed'; celsius = 12.0 }),
        (New-PeerFixtureReading -Fields @{ sensor = 'zone1'; celsius = $null; reason = 'counter read failed' }))
    $readings = @(Build-PeerReadings -JsonText $json -PeerName 'pi' -ObservedUtc $Script:PeerReceivedUtc)
    Assert-Equal 1 $readings.Count 'only the M reading'
    Assert-Equal 'zone1' $readings[0].sensor
    Assert-True ($null -eq $readings[0].celsius) 'unknown stays unknown'
    Assert-Equal 'counter read failed' $readings[0].reason
}

Test-Case 'relays are left out: a reading whose source starts with "peer "' {
    $json = New-PeerModelJson -Readings @(
        (New-PeerFixtureReading -Fields @{ source = 'peer attic (M there, Windows counter)' }),
        (New-PeerFixtureReading -Fields @{ sensor = 'zone1' }))
    $readings = @(Build-PeerReadings -JsonText $json -PeerName 'pi' -ObservedUtc $Script:PeerReceivedUtc)
    Assert-Equal 1 $readings.Count 'the relay is not taken'
    Assert-Equal 'zone1' $readings[0].sensor
}

Test-Case 'one bad reading is rejected with its reason; the rest of the peer is kept' {
    $json = New-PeerModelJson -Readings @(
        (New-PeerFixtureReading -Fields @{ sensor = 'zone0'; uncertainty_reason = '' }),
        (New-PeerFixtureReading -Fields @{ sensor = 'zone1'; observed_utc = 'not a time' }),
        (New-PeerFixtureReading -Fields @{ sensor = 'zone2' }))
    $readings = @(Build-PeerReadings -JsonText $json -PeerName 'pi' -ObservedUtc $Script:PeerReceivedUtc)
    Assert-Equal 3 $readings.Count
    Assert-True ($null -eq $readings[0].celsius) 'no bound and no reason: rejected'
    Assert-Match $readings[0].reason '^peer reading rejected: .*no bound and no reason'
    Assert-True ($null -eq $readings[1].celsius) 'unreadable time: rejected'
    Assert-Match $readings[1].reason '^peer reading rejected: '
    Assert-Equal 40.85 ([double]$readings[2].celsius) 'the good reading is kept'
}

Test-Case 'a peer clock ahead of this one gives no value, the reason, and the receive time' {
    $json = New-PeerModelJson -Readings @(
        (New-PeerFixtureReading -Fields @{ sensor = 'zone0'; observed_utc = '2026-12-14T17:10:05.000Z' }),
        (New-PeerFixtureReading -Fields @{ sensor = 'zone1'; observed_utc = '2026-12-14T17:01:00.000Z' }))
    $readings = @(Build-PeerReadings -JsonText $json -PeerName 'pi' -ObservedUtc $Script:PeerReceivedUtc)
    Assert-Equal 2 $readings.Count
    Assert-True ($null -eq $readings[0].celsius) 'an age that cannot be known shows no value'
    Assert-Equal 'peer clock ahead by 600 s' $readings[0].reason
    Assert-Match ([string]$readings[0].observed_utc) '^2026-12-14T17:00:05'
    Assert-Equal 40.85 ([double]$readings[1].celsius) '55 s ahead is within the allowance'
}

Test-Case 'no peer set gives -- with the reason and no request' {
    $readings = @(Read-PeerSource -Config ([pscustomobject]@{ breakfast_local = '08:15' }))
    Assert-Equal 1 $readings.Count
    Assert-True ($null -eq $readings[0].celsius)
    Assert-Equal 'no peer set' $readings[0].reason
    Assert-False (Test-PeerSourceAvailable).available 'the committed config names no peer'
}

Test-Case 'a loopback peer answers; a closed port says the peer did not answer' {
    $probe = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
    $serverPowerShell = [PowerShell]::Create()
    $null = $serverPowerShell.AddScript({
            param($Port, $Body)
            $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
            $listener.Start()
            try {
                $client = $listener.AcceptTcpClient()
                $stream = $client.GetStream()
                $reader = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
                $line = $reader.ReadLine(); while ($null -ne $line -and $line.Length -gt 0) { $line = $reader.ReadLine() }
                $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
                $head = [System.Text.Encoding]::ASCII.GetBytes("HTTP/1.1 200 OK`r`nContent-Type: application/json`r`nContent-Length: " + $bodyBytes.Length + "`r`nConnection: close`r`n`r`n")
                $stream.Write($head, 0, $head.Length); $stream.Write($bodyBytes, 0, $bodyBytes.Length); $stream.Flush()
                $client.Close()
            } finally { $listener.Stop() }
        }).AddArgument($port).AddArgument($Script:PeerModelJson)
    $asyncHandle = $serverPowerShell.BeginInvoke()
    try {
        Start-Sleep -Milliseconds 300
        $config = [pscustomobject]@{ peers = @([pscustomobject]@{ name = 'loopback peer'; url = ('http://127.0.0.1:' + $port + '/') }) }
        $readings = @(Read-PeerSource -Config $config)
        Assert-Equal 1 $readings.Count ('readings: ' + (($readings | ForEach-Object { $_.reason }) -join ' / '))
        Assert-Match $readings[0].source 'peer loopback peer'
        $null = $asyncHandle.AsyncWaitHandle.WaitOne(5000)
    } finally { $serverPowerShell.Dispose() }
    $closed = @(Read-PeerSource -Config ([pscustomobject]@{ peers = @([pscustomobject]@{ name = 'gone'; url = ('http://127.0.0.1:' + $port) }) }))
    Assert-Equal 1 $closed.Count
    Assert-Match $closed[0].reason '^peer did not answer'
}

Test-Case 'peer source is 7-bit ASCII and names no default address' {
    $sourceText = [System.IO.File]::ReadAllText((Join-Path (Join-Path $chapterDir 'sources') 'PeerSource.ps1'))
    foreach ($character in $sourceText.ToCharArray()) { if ([int]$character -gt 127) { throw 'non-ASCII character' } }
    Assert-NotMatch $sourceText '(?m)^\$Script:\S+ = .http' 'no built-in peer address'
    Assert-NotMatch $sourceText '192\.168\.|\b10\.\d+\.\d+\.|172\.(1[6-9]|2\d|3[01])\.' 'no example private address'
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
