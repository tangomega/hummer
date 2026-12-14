<#
Script: 02-since-breakfast/tests/WeatherGovSource.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/sources/WeatherGovSource.ps1: parsing of hand-written
  fixtures, a null temperature, a missing location, unit handling, rounding of the location to 2
  decimals in the URL, a generic User-Agent, and one end-to-end run of the live function against a
  loopback fake API (TcpListener on 127.0.0.1, random free port).
Inputs:
  Fixtures in tests/fixtures. No internet, no live clock for assertions, no real location.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; seconds for timeouts.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$testsDir = $PSScriptRoot
$chapterDir = (Resolve-Path -LiteralPath (Join-Path $testsDir '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $chapterDir '..')).Path
$fixturesDir = Join-Path $testsDir 'fixtures'

. (Join-Path (Join-Path $repoRoot 'shared') 'TangoShell.ps1')
. (Join-Path (Join-Path $repoRoot 'shared') 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path (Join-Path $chapterDir 'sources') 'WeatherGovSource.ps1')

Reset-TestSuite

function Read-FixtureText {
    <# Reads one fixture file as text. Input: file name. Output: [string]. #>
    param([Parameter(Mandatory = $true)][string]$Name)
    return [System.IO.File]::ReadAllText((Join-Path $fixturesDir $Name))
}

function Start-FakeWeatherGovServer {
    <#
    What it does:
      Starts a background loopback HTTP server (TcpListener on 127.0.0.1, free port) that serves
      the fixtures for the three NWS paths and records every request line and User-Agent.
    Inputs:
      ObservationFixture [string] - which observation fixture to serve.
      MaxSeconds [int] - the server stops by itself after this long, so a test can never hang.
    Outputs:
      Hashtable { Port; State; Stop (scriptblock) }.
    #>
    param(
        [string]$ObservationFixture = 'weather-gov-observation.json',
        [int]$MaxSeconds = 30
    )
    $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
    $state = [hashtable]::Synchronized(@{
            Stop      = $false
            Requests  = New-Object System.Collections.ArrayList
            Agents    = New-Object System.Collections.ArrayList
            Points    = Read-FixtureText 'weather-gov-points.json'
            Stations  = Read-FixtureText 'weather-gov-stations.json'
            Observe   = Read-FixtureText $ObservationFixture
            MaxSeconds = $MaxSeconds
        })
    $worker = {
        param($listener, $state)
        $deadline = [DateTime]::UtcNow.AddSeconds($state.MaxSeconds)
        while (-not $state.Stop -and [DateTime]::UtcNow -lt $deadline) {
            if (-not $listener.Pending()) { Start-Sleep -Milliseconds 20; continue }
            $client = $listener.AcceptTcpClient()
            try {
                $client.ReceiveTimeout = 2000
                $stream = $client.GetStream()
                $buffer = New-Object byte[] 8192
                $received = ''
                while ($received -notmatch "`r`n`r`n") {
                    $count = $stream.Read($buffer, 0, $buffer.Length)
                    if ($count -le 0) { break }
                    $received += [System.Text.Encoding]::ASCII.GetString($buffer, 0, $count)
                }
                $lines = $received -split "`r`n"
                $requestLine = $lines[0]
                [void]$state.Requests.Add($requestLine)
                foreach ($headerLine in $lines) {
                    if ($headerLine -match '^(?i)user-agent:\s*(.*)$') { [void]$state.Agents.Add($Matches[1]) }
                }
                $path = ($requestLine -split ' ')[1]
                $status = '200 OK'
                $body = ''
                if ($path -like '/points/*') { $body = $state.Points }
                elseif ($path -like '/gridpoints/*/stations') { $body = $state.Stations }
                elseif ($path -like '/stations/*/observations/latest') { $body = $state.Observe }
                else { $status = '404 Not Found'; $body = '{}' }
                $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($body)
                $head = "HTTP/1.1 $status`r`nContent-Type: application/geo+json`r`nContent-Length: $($bodyBytes.Length)`r`nConnection: close`r`n`r`n"
                $headBytes = [System.Text.Encoding]::ASCII.GetBytes($head)
                $stream.Write($headBytes, 0, $headBytes.Length)
                $stream.Write($bodyBytes, 0, $bodyBytes.Length)
                $stream.Flush()
            } catch {
                # A broken client connection must not stop the server.
            } finally {
                $client.Close()
            }
        }
    }
    $runspace = [runspacefactory]::CreateRunspace()
    $runspace.Open()
    $shell = [powershell]::Create()
    $shell.Runspace = $runspace
    [void]$shell.AddScript($worker).AddArgument($listener).AddArgument($state)
    $async = $shell.BeginInvoke()
    $stopper = {
        $state.Stop = $true
        try { [void]$shell.EndInvoke($async) } catch { }
        $shell.Dispose()
        $runspace.Dispose()
        $listener.Stop()
    }.GetNewClosure()
    return @{ Port = $port; State = $state; Stop = $stopper }
}

$receivedUtc = New-Object DateTime(2026, 12, 14, 15, 0, 0, [DateTimeKind]::Utc)
$observationJson = Read-FixtureText 'weather-gov-observation.json'
$nullJson = Read-FixtureText 'weather-gov-observation-null.json'

Test-Case 'fixture parses: 3.3 C, S label, outside air, station sensor id' {
    $reading = @(Build-WeatherGovReadings -ObservationJson $observationJson -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal 3.3 $reading.celsius
    Assert-Equal 'S' $reading.label
    Assert-Equal 'outside air' $reading.quantity
    Assert-Equal 'outside' $reading.room
    Assert-Equal 'nws:KXYZ' $reading.sensor
    Assert-Equal 'live' $reading.kind
    Assert-Match $reading.source 'National Weather Service'
    Assert-Match $reading.source 'KXYZ'
}

Test-Case 'reading time is the observation timestamp, not the receive instant' {
    $reading = @(Build-WeatherGovReadings -ObservationJson $observationJson -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal '2026-12-14T14:53:00.000Z' $reading.observed_utc
    Assert-Match $reading.note 'received 2026-12-14T15:00:00.000Z'
    Assert-Match $reading.note 'qc flag V'
}

Test-Case 'the ASOS bound is used only for a station whose provider is ASOS' {
    $meso = @(Build-WeatherGovReadings -ObservationJson $observationJson -StationId 'KXYZ' -Provider 'MesoWest' -ObservedUtc $receivedUtc)[0]
    Assert-True ($null -eq $meso.uncertainty_c) 'no bound lent to another network'
    Assert-Equal 'accuracy not stated for MesoWest stations' $meso.uncertainty_reason
    $none = @(Build-WeatherGovReadings -ObservationJson $observationJson -StationId 'KXYZ' -ObservedUtc $receivedUtc)[0]
    Assert-True ($null -eq $none.uncertainty_c)
    Assert-Match $none.uncertainty_reason 'network not stated'
    $flagged = $observationJson -replace '"qualityControl"\s*:\s*"V"', '"qualityControl": "X"'
    $failed = @(Build-WeatherGovReadings -ObservationJson $flagged -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-True ($null -eq $failed.celsius) 'qc flag X is not shown'
    Assert-Match $failed.reason 'qc flag X'
}

Test-Case 'bound is the ASOS max error of 1.0 C, inside -58..122 F' {
    $reading = @(Build-WeatherGovReadings -ObservationJson $observationJson -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal 1.0 $reading.uncertainty_c
    # 122 F is 50 C and 124 F is about 51.1 C; the edge rows give 2.0 C, beyond 130 F nothing.
    Assert-Equal 1.0 (Get-WeatherGovAirBoundC -Celsius 50.0)
    Assert-Equal 2.0 (Get-WeatherGovAirBoundC -Celsius 51.1)
    Assert-Equal 2.0 (Get-WeatherGovAirBoundC -Celsius -55.0)
    Assert-Equal $null (Get-WeatherGovAirBoundC -Celsius 60.0)
    Assert-Equal $null (Get-WeatherGovAirBoundC -Celsius -70.0)
}

Test-Case 'null temperature gives null celsius with the reason, never 0' {
    $reading = @(Build-WeatherGovReadings -ObservationJson $nullJson -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal $null $reading.celsius
    Assert-Equal 'station reported no temperature' $reading.reason
    Assert-Equal 'nws:KXYZ' $reading.sensor
}

Test-Case 'unit other than wmoUnit:degC gives null with a reason' {
    $fahrenheitJson = $observationJson.Replace('wmoUnit:degC", "value": 3.3', 'wmoUnit:degF", "value": 37.9')
    $reading = @(Build-WeatherGovReadings -ObservationJson $fahrenheitJson -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal $null $reading.celsius
    Assert-Match $reading.reason 'wmoUnit:degF'
}

Test-Case 'missing observation time gives null (a value that cannot be aged is not shown)' {
    $noTimeJson = $observationJson.Replace('"timestamp": "2026-12-14T14:53:00+00:00",', '')
    $reading = @(Build-WeatherGovReadings -ObservationJson $noTimeJson -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal $null $reading.celsius
    Assert-Equal 'station gave no observation time' $reading.reason
}

Test-Case 'garbage text gives null with a reason and does not throw' {
    $reading = @(Build-WeatherGovReadings -ObservationJson 'not json' -StationId 'KXYZ' -Provider 'ASOS-HFM' -ObservedUtc $receivedUtc)[0]
    Assert-Equal $null $reading.celsius
    Assert-Match $reading.reason 'not valid json'
}

Test-Case 'no location configured: null with reason location not set (no default)' {
    $fromNull = @(Read-WeatherGovSource -Config @{} -BaseUrl 'http://127.0.0.1:1')[0]
    Assert-Equal $null $fromNull.celsius
    Assert-Equal 'location not set' $fromNull.reason
    $partial = @(Read-WeatherGovSource -Config @{ location = @{ latitude = 40.0 } } -BaseUrl 'http://127.0.0.1:1')[0]
    Assert-Equal 'location not set' $partial.reason
    $outOfRange = @(Read-WeatherGovSource -Config @{ location = @{ latitude = 95; longitude = 10 } } -BaseUrl 'http://127.0.0.1:1')[0]
    Assert-Equal $null $outOfRange.celsius
    Assert-Match $outOfRange.reason 'outside'
}

Test-Case 'location rounds to 2 decimals in the URL path, culture-independent' {
    Assert-Equal '/points/39.12,-94.58' (Get-WeatherGovPointsPath -Latitude 39.1234 -Longitude -94.5781)
    Assert-Equal '/points/40.00,-100.51' (Get-WeatherGovPointsPath -Latitude 40.0049 -Longitude -100.5051)
    Assert-Equal '/points/0.00,0.01' (Get-WeatherGovPointsPath -Latitude -0.001 -Longitude 0.005)
}

Test-Case 'User-Agent is generic and holds no @' {
    Assert-False ($Script:WeatherGovUserAgent.Contains('@')) 'user agent must not hold an email'
    Assert-Match $Script:WeatherGovUserAgent '^hummer-since-breakfast/'
}

Test-Case 'source info follows FORMAT.md' {
    $info = Get-WeatherGovSourceInfo
    Assert-Equal 'S' $info.label
    Assert-Equal 'outside air' $info.quantity
    Assert-Equal 'a location' $info.needs
    Assert-Equal 'live' $info.kind
}

Test-Case 'live function end to end against a loopback fake API' {
    $server = Start-FakeWeatherGovServer
    try {
        $baseUrl = 'http://127.0.0.1:' + $server.Port
        $reading = @(Read-WeatherGovSource -Latitude 40.0049 -Longitude -100.5051 -BaseUrl $baseUrl -TimeoutSeconds 5 -NowUtc $receivedUtc)[0]
        Assert-Equal 3.3 $reading.celsius
        Assert-Equal 'nws:KXYZ' $reading.sensor
        Assert-Equal '2026-12-14T14:53:00.000Z' $reading.observed_utc
        $requests = @($server.State.Requests)
        Assert-Equal 3 $requests.Count
        Assert-Match $requests[0] '^GET /points/40\.00,-100\.51 '
        Assert-Match $requests[1] '^GET /gridpoints/XYZ/42,17/stations '
        Assert-Match $requests[2] '^GET /stations/KXYZ/observations/latest '
        $agents = @($server.State.Agents)
        Assert-Equal 3 $agents.Count
        foreach ($agentText in $agents) {
            Assert-Equal $Script:WeatherGovUserAgent $agentText
            Assert-False ($agentText.Contains('@')) 'sent user agent must not hold @'
        }
    } finally {
        & $server.Stop
    }
}

Test-Case 'live function with a null-value fixture returns null with the reason' {
    $server = Start-FakeWeatherGovServer -ObservationFixture 'weather-gov-observation-null.json'
    try {
        $baseUrl = 'http://127.0.0.1:' + $server.Port
        $reading = @(Read-WeatherGovSource -Latitude 40.0 -Longitude -100.5 -BaseUrl $baseUrl -TimeoutSeconds 5 -NowUtc $receivedUtc)[0]
        Assert-Equal $null $reading.celsius
        Assert-Equal 'station reported no temperature' $reading.reason
    } finally {
        & $server.Stop
    }
}

Test-Case 'live function with nothing listening returns null with a reason, quickly' {
    # Port 1 on loopback is closed on a normal machine: the connection is refused at once.
    $reading = @(Read-WeatherGovSource -Latitude 40.0 -Longitude -100.5 -BaseUrl 'http://127.0.0.1:1' -TimeoutSeconds 3 -NowUtc $receivedUtc)[0]
    Assert-Equal $null $reading.celsius
    Assert-Match $reading.reason 'not reachable'
}

$exitCodeBox = [ref]0
Complete-TestSuite -ExitCode $exitCodeBox
exit $exitCodeBox.Value
