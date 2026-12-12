<#
Script: 01-fraction-clock/tests/PhonePage.Tests.ps1
What it does:
  Offline tests for 01-fraction-clock/PhonePage.ps1 (the phone page served on the home Wi-Fi):
  Unix ms conversion, the laptop status sign flip, the /now JSON, the router, the page markup
  (version, ASCII, no outside URLs), and one real request over loopback.
Inputs:
  Synthetic probes and instants only. The loopback test binds 127.0.0.1 on a free port and
  never touches the network or the live clock.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Milliseconds (ms) for clock fields; seconds (s) for displayed offsets.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'fraction-clock.ps1')

Reset-TestSuite

$plusMinusGlyph = [string][char]0x00B1
$fixedUtc = New-Object DateTime(2026, 12, 11, 20, 40, 7, 500, [DateTimeKind]::Utc)

Test-Case 'Unix ms conversion keeps sub-millisecond ticks (2026-12-11T20:40:07.5Z)' {
    # 2026-12-11T20:40:07.5Z = 1 797 021 607 500 ms since 1970-01-01T00:00:00Z.
    Assert-Equal 1797021607500.0 (ConvertTo-PhonePageUnixMs -Utc $fixedUtc)
    Assert-Equal 1797021607500.25 (ConvertTo-PhonePageUnixMs -Utc $fixedUtc.AddTicks(2500))
}

Test-Case 'Laptop status flips SNTP offset (server - laptop) into laptop-fast, and is null with a reason offline' {
    $probeRecord = [ordered]@{ host = 'time.nist.gov'; stratum = 1; offsetMs = 110.4; uncToUtcMs = 20.0; observedAtUtc = $fixedUtc }
    $statusOnline = Build-PhonePageLaptopStatus -Probe $probeRecord -NowUtc $fixedUtc.AddSeconds(12)
    # +110.4 ms (server ahead) means the laptop is 110.4 ms slow, i.e. laptopFastMs = -110.4.
    Assert-Equal -110.4 $statusOnline.laptopFastMs
    Assert-Equal 20.0 $statusOnline.laptopUncMs
    Assert-Equal 12 $statusOnline.ageSeconds
    Assert-Equal 'time.nist.gov' $statusOnline.source

    $statusOffline = Build-PhonePageLaptopStatus -Probe $null -NowUtc $fixedUtc -Reason 'offline'
    Assert-Equal $null $statusOffline.laptopFastMs
    Assert-Equal $null $statusOffline.laptopUncMs
    Assert-Equal 'offline' $statusOffline.reason
}

Test-Case 'Offset text shows only the decimals the +- supports' {
    Assert-Equal "0.11 s slow $plusMinusGlyph 0.02 s" (Format-PhonePageOffsetText -FastMs -110.4 -UncMs 20.0)
    Assert-Equal "0.004 s fast $plusMinusGlyph 0.003 s" (Format-PhonePageOffsetText -FastMs 4.2 -UncMs 3.0)
    Assert-Equal "1.3 s fast $plusMinusGlyph 0.5 s" (Format-PhonePageOffsetText -FastMs 1250.0 -UncMs 500.0)
    Assert-Equal '-- (no uncertainty)' (Format-PhonePageOffsetText -FastMs -110.4 -UncMs $null)
    Assert-Equal '-- (no uncertainty)' (Format-PhonePageOffsetText -FastMs -110.4 -UncMs 0.0)
}

Test-Case '/now JSON is invariant-culture, null (not 0) when offline, and parses back' {
    $statusOffline = Build-PhonePageLaptopStatus -Probe $null -NowUtc $fixedUtc -Reason 'offline'
    $jsonText = ConvertTo-PhonePageNowJson -LaptopUnixMs 1797021607500.25 -LaptopStatus $statusOffline -Version '2.0.0-dev'
    Assert-Match $jsonText '"laptopUnixMs":1797021607500\.250'
    Assert-Match $jsonText '"laptopFastMs":null'
    Assert-Match $jsonText '"reason":"offline"'
    $parsedNow = $jsonText | ConvertFrom-Json
    Assert-Equal '2.0.0-dev' $parsedNow.version
    Assert-Equal $null $parsedNow.laptopUncMs
}

Test-Case 'Router serves the page at /, the stamp at /now, and 404 elsewhere' {
    $statusOffline = Build-PhonePageLaptopStatus -Probe $null -NowUtc $fixedUtc -Reason 'offline'
    $pageRoute = Invoke-PhonePageRoute -Path '/' -LaptopUnixMs 1.0 -LaptopStatus $statusOffline -Version '2.0.0-dev'
    Assert-Equal 200 $pageRoute.status
    Assert-Match $pageRoute.contentType 'text/html'
    $nowRoute = Invoke-PhonePageRoute -Path '/now?n=3&t=17' -LaptopUnixMs 1.0 -LaptopStatus $statusOffline -Version '2.0.0-dev'
    Assert-Equal 'application/json' $nowRoute.contentType
    $missingRoute = Invoke-PhonePageRoute -Path '/etc/passwd' -LaptopUnixMs 1.0 -LaptopStatus $statusOffline -Version '2.0.0-dev'
    Assert-Equal 404 $missingRoute.status
}

Test-Case 'Page markup carries the version and logo drop, is 7-bit ASCII, and loads nothing from outside' {
    $pageHtml = Get-PhonePageHtml -Version '2.0.0-dev'
    Assert-Match $pageHtml 'fraction clock 2\.0\.0-dev'
    Assert-Match $pageHtml 'id="drop"'
    Assert-Match $pageHtml 'what you are looking at:'
    Assert-Match $pageHtml 'BIPM'
    Assert-Match $pageHtml 'prefers-reduced-motion'
    Assert-NotMatch $pageHtml 'transition:'
    $nonAsciiCount = 0
    foreach ($pageChar in $pageHtml.ToCharArray()) {
        if ([int]$pageChar -gt 127) { $nonAsciiCount++ }
    }
    Assert-Equal 0 $nonAsciiCount 'page must be 7-bit ASCII (glyphs as entities or \u escapes)'
    Assert-NotMatch $pageHtml '(?i)(src|href)\s*=\s*"(https?:)?//'
    Assert-NotMatch $pageHtml '(?i)fetch\("https?:'
    # HTML-escaping: a hostile version string cannot inject markup.
    Assert-NotMatch (Get-PhonePageHtml -Version '<b>x</b>') '<b>x</b>'
}

Test-Case 'One real request over loopback: stamp taken when the request arrives, JSON back, connection closed' {
    $loopbackListener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $loopbackListener.Start()
    try {
        $boundPort = ([System.Net.IPEndPoint]$loopbackListener.LocalEndpoint).Port
        $testClient = New-Object System.Net.Sockets.TcpClient
        $testClient.Connect([System.Net.IPAddress]::Loopback, $boundPort)
        $clientStream = $testClient.GetStream()
        $requestBytes = [System.Text.Encoding]::ASCII.GetBytes("GET /now?n=0 HTTP/1.1`r`nHost: test`r`n`r`n")
        $clientStream.Write($requestBytes, 0, $requestBytes.Length)
        $clientStream.Flush()

        $statusProvider = { param($requestPath) Build-PhonePageLaptopStatus -Probe $null -NowUtc $fixedUtc -Reason 'offline' }
        $serveResult = Invoke-PhonePageServeOnce -Listener $loopbackListener -LaptopStatusProvider $statusProvider -Version '2.0.0-dev' -ClockProvider { $fixedUtc }
        Assert-Equal 200 $serveResult.status
        Assert-Equal '/now?n=0' $serveResult.path
        Assert-Equal 1797021607500.0 $serveResult.laptopUnixMs

        $responseReader = New-Object System.IO.StreamReader($clientStream, [System.Text.Encoding]::ASCII)
        $responseText = $responseReader.ReadToEnd()
        $testClient.Close()
        Assert-Match $responseText '^HTTP/1\.1 200 OK'
        Assert-Match $responseText 'Cache-Control: no-store'
        Assert-Match $responseText '"laptopUnixMs":1797021607500\.000'
    } finally {
        $loopbackListener.Stop()
    }
}

Test-Case 'A spare connection that never sends (as phone browsers open) does not stall or stop the server' {
    # Find a free loopback port, then let the server bind it.
    $portFinder = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $portFinder.Start()
    $freePort = ([System.Net.IPEndPoint]$portFinder.LocalEndpoint).Port
    $portFinder.Stop()

    # The phone side runs in its own opened runspace (works in 5.1 and 7): wait until the server
    # listener is bound, open one idle socket first, then send a real request on a second socket.
    $readySignal = New-Object System.Threading.ManualResetEventSlim($false)
    $phoneRunspace = [runspacefactory]::CreateRunspace()
    $phoneRunspace.Open()
    $phoneSide = [powershell]::Create()
    $phoneSide.Runspace = $phoneRunspace
    [void]$phoneSide.AddScript({
        param($targetPort, $serverReady)
        $idleSocket = $null
        $realSocket = $null
        try {
            if (-not $serverReady.Wait(5000)) { throw 'server did not signal ready within 5 s' }
            $idleSocket = New-Object System.Net.Sockets.TcpClient([System.Net.Sockets.AddressFamily]::InterNetwork)
            $idleSocket.Connect([System.Net.IPAddress]::Loopback, $targetPort)
            $realSocket = New-Object System.Net.Sockets.TcpClient([System.Net.Sockets.AddressFamily]::InterNetwork)
            $realSocket.Connect([System.Net.IPAddress]::Loopback, $targetPort)
            $realSocket.ReceiveTimeout = 5000
            $realStream = $realSocket.GetStream()
            $requestBytes = [System.Text.Encoding]::ASCII.GetBytes("GET /now?n=0 HTTP/1.1`r`nHost: test`r`n`r`n")
            $realStream.Write($requestBytes, 0, $requestBytes.Length)
            $responseText = (New-Object System.IO.StreamReader($realStream, [System.Text.Encoding]::ASCII)).ReadToEnd()
            return $responseText
        } finally {
            if ($null -ne $realSocket) { try { $realSocket.Close() } catch { } }
            if ($null -ne $idleSocket) { try { $idleSocket.Close() } catch { } }
        }
    }).AddArgument($freePort).AddArgument($readySignal)
    $phoneHandle = $phoneSide.BeginInvoke()
    try {
        $serverLines = @(Start-PhonePageServer -Port $freePort -Offline -MaxRequests 1 -ListenAddress ([System.Net.IPAddress]::Loopback) -MaxWaitSeconds 10 -ReadySignal $readySignal)
        $phoneResponse = [string]($phoneSide.EndInvoke($phoneHandle) | Select-Object -First 1)
    } finally {
        $phoneSide.Dispose()
        $phoneRunspace.Close()
        $phoneRunspace.Dispose()
        $readySignal.Dispose()
    }
    Assert-Match $phoneResponse '^HTTP/1\.1 200 OK'
    Assert-Match $phoneResponse '"laptopUnixMs":'
    Assert-True ($serverLines.Count -gt 0) 'server printed its banner'
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
