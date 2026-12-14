<#
Script: 02-since-breakfast/tests/HousePhonePage.Tests.ps1
What it does:
  Offline tests for HousePhonePage.ps1: the page carries the REPLAY line, the kitchen answer
  first, every room and the live readings; its source is 7-bit ASCII with glyphs as entities and
  no script; breakfast '--' carries its reason and the offset note needs an answer; the router
  answers /, /model.json and 404; a loopback server serves one request, gives a trickling client
  and an oversized head 400 (or a close) within one deadline, and rebuilds the model while idle,
  never inside a request; the request head reader on in-memory streams.
Inputs:
  A hand-built model; a loopback TCP port chosen by the system.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  None.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path $chapterDir 'SinceBreakfastScreens.ps1')
. (Join-Path $chapterDir 'HousePhonePage.ps1')

Reset-TestSuite

function New-TestPhoneModel {
    <# A small model: kitchen, one other room, one live chip. #>
    $chip = New-HouseReading -Room 'laptop' -Sensor 'zone0' -Quantity 'chip' -Celsius 46 -UncertaintyReason 'accuracy not documented' -StepC 1.0 -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc ([DateTime]::UtcNow)
    return [ordered]@{
        app = 'since breakfast'; version = '9.9.9-test'; local_time = '2026-12-14 11:30:00'; breakfast_time = '08:15'
        replay = [ordered]@{
            line = 'REPLAY . a low-energy house in Belgium . not this house'; cursor = '2016-01-12 11:30:00'
            rooms = @(
                [ordered]@{ room = 'kitchen'; answer = [ordered]@{ verdict = 'colder'; text = '1.8 C colder than at 08:10 +- 0.2 C <b>' } },
                [ordered]@{ room = 'office'; answer = [ordered]@{ verdict = 'no change'; text = 'no change larger than +- 0.1 C since 08:10' } }
            )
        }
        here = [ordered]@{ readings = @($chip) }
    }
}

Test-Case 'page shows the REPLAY line, the kitchen answer before the other rooms, and the live chip' {
    $html = Get-HousePhoneHtml -Model (New-TestPhoneModel)
    Assert-Match $html 'REPLAY \. a low-energy house in Belgium \. not this house'
    $kitchenAt = $html.IndexOf('1.8 C colder')
    $officeAt = $html.IndexOf('no change larger than')
    Assert-True ($kitchenAt -gt 0 -and $kitchenAt -lt $officeAt) 'kitchen first'
    Assert-Match $html 'laptop chip \(zone0\)'
    Assert-Match $html 'http-equiv="refresh" content="300"'
}

Test-Case 'page text is escaped, 7-bit ASCII and has no script' {
    $html = Get-HousePhoneHtml -Model (New-TestPhoneModel)
    Assert-Match $html '&lt;b&gt;' 'model text is escaped'
    foreach ($character in $html.ToCharArray()) { if ([int]$character -gt 126) { throw 'non-ASCII character on the page' } }
    Assert-NotMatch $html '(?i)<script|onload=|onclick=|https?://' 'no script and no external request'
}

Test-Case 'router: page, model json and 404' {
    $model = New-TestPhoneModel
    Assert-Equal 200 (Invoke-HousePhoneRoute -Path '/' -Model $model).status
    $jsonRoute = Invoke-HousePhoneRoute -Path '/model.json?x=1' -Model $model
    Assert-Equal 'application/json' $jsonRoute.contentType
    Assert-Equal 'kitchen' ([string](($jsonRoute.body | ConvertFrom-Json).replay.rooms[0].room))
    Assert-Equal 404 (Invoke-HousePhoneRoute -Path '/nope' -Model $model).status
}

Test-Case 'a loopback server serves one page and stops' {
    $probe = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
    $serverPowerShell = [PowerShell]::Create()
    $null = $serverPowerShell.AddScript({
            param($ChapterDir, $SharedDir, $Port)
            . (Join-Path $SharedDir 'TangoShell.ps1')
            . (Join-Path $ChapterDir 'HouseReading.ps1')
            . (Join-Path $ChapterDir 'SinceBreakfastScreens.ps1')
            . (Join-Path $ChapterDir 'HousePhonePage.ps1')
            $builder = { [ordered]@{ app = 'since breakfast'; version = 't'; local_time = '2026-12-14 11:30:00'; breakfast_time = '08:15'; replay = [ordered]@{ line = 'REPLAY . test'; cursor = '2016-01-12 11:30:00'; rooms = @([ordered]@{ room = 'kitchen'; answer = [ordered]@{ verdict = 'unknown'; text = '-- (test)' } }) }; here = [ordered]@{ readings = @() } } }
            Start-HousePhoneServer -ModelBuilder $builder -Port $Port -ListenAddress ([System.Net.IPAddress]::Loopback) -MaxRequests 1
        }).AddArgument($chapterDir).AddArgument($sharedDir).AddArgument($port)
    $asyncHandle = $serverPowerShell.BeginInvoke()
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $connected = $false
        for ($attempt = 0; $attempt -lt 50 -and -not $connected; $attempt++) {
            try { $client.Connect('127.0.0.1', $port); $connected = $true } catch { Start-Sleep -Milliseconds 100; $client = New-Object System.Net.Sockets.TcpClient }
        }
        Assert-True $connected 'connected'
        $stream = $client.GetStream()
        $requestBytes = [System.Text.Encoding]::ASCII.GetBytes("GET / HTTP/1.1`r`nHost: test`r`n`r`n")
        $stream.Write($requestBytes, 0, $requestBytes.Length)
        $reader = New-Object System.IO.StreamReader($stream)
        $responseText = $reader.ReadToEnd()
        $client.Close()
        Assert-Match $responseText '^HTTP/1\.1 200 OK'
        Assert-Match $responseText 'REPLAY \. test'
        $null = $asyncHandle.AsyncWaitHandle.WaitOne(10000)
        Assert-True $asyncHandle.IsCompleted 'server stopped after one request'
    } finally {
        $serverPowerShell.Dispose()
    }
}

Test-Case 'breakfast -- carries its reason, the page says this machine, the offset note needs an answer' {
    $model = New-TestPhoneModel
    $html = Get-HousePhoneHtml -Model $model
    Assert-Match $html 'breakfast 08:15'
    Assert-Match $html 'what this machine measures now'
    Assert-NotMatch $html 'this laptop' 'no hard-coded laptop'
    Assert-Match $html 'one sensor, so its fixed offset cancels' 'shown with a colder answer'
    $model.breakfast_time = $null
    $model.replay.rooms[0].answer = [ordered]@{ verdict = '--'; text = '-- (breakfast time not set)' }
    $unsetHtml = Get-HousePhoneHtml -Model $model
    Assert-Match $unsetHtml 'breakfast -- \(breakfast time not set\)'
    Assert-NotMatch $unsetHtml 'fixed offset cancels' 'no offset note without an answer'
    $model['breakfast_note'] = 'breakfast time not set in config.json'
    Assert-Match (Get-HousePhoneHtml -Model $model) 'breakfast -- \(breakfast time not set in config\.json\)' 'the model note is the reason'
}

function Start-TestPhoneServer {
    <# Starts Start-HousePhoneServer in its own runspace; the model's version is 'build N'. #>
    param([int]$Port, [int]$MaxRequests, [int]$RebuildSeconds = 60, [int]$DeadlineMilliseconds = 3000, [int]$SlowBuildMilliseconds = 0)
    $serverPowerShell = [PowerShell]::Create()
    $null = $serverPowerShell.AddScript({
            param($ChapterDir, $SharedDir, $Port, $MaxRequests, $RebuildSeconds, $DeadlineMilliseconds, $SlowBuildMilliseconds)
            . (Join-Path $SharedDir 'TangoShell.ps1')
            . (Join-Path $ChapterDir 'HouseReading.ps1')
            . (Join-Path $ChapterDir 'SinceBreakfastScreens.ps1')
            . (Join-Path $ChapterDir 'HousePhonePage.ps1')
            $buildCounter = @{ count = 0 }
            $builder = {
                $buildCounter.count++
                if ($buildCounter.count -gt 1 -and $SlowBuildMilliseconds -gt 0) { Start-Sleep -Milliseconds $SlowBuildMilliseconds }
                [ordered]@{ app = 'since breakfast'; version = ('build ' + $buildCounter.count); local_time = '2026-12-14 11:30:00'; breakfast_time = '08:15'; replay = [ordered]@{ line = 'REPLAY . test'; cursor = '2016-01-12 11:30:00'; rooms = @([ordered]@{ room = 'kitchen'; answer = [ordered]@{ verdict = '--'; text = '-- (test)' } }) }; here = [ordered]@{ readings = @() } }
            }
            Start-HousePhoneServer -ModelBuilder $builder -Port $Port -ListenAddress ([System.Net.IPAddress]::Loopback) -MaxRequests $MaxRequests -RebuildSeconds $RebuildSeconds -RequestDeadlineMilliseconds $DeadlineMilliseconds
        }).AddArgument($chapterDir).AddArgument($sharedDir).AddArgument($Port).AddArgument($MaxRequests).AddArgument($RebuildSeconds).AddArgument($DeadlineMilliseconds).AddArgument($SlowBuildMilliseconds)
    return [ordered]@{ shell = $serverPowerShell; handle = $serverPowerShell.BeginInvoke() }
}

function Connect-TestPhoneServer {
    <# A connected TcpClient (retries while the server starts), or $null. #>
    param([int]$Port)
    for ($attempt = 0; $attempt -lt 100; $attempt++) {
        $client = New-Object System.Net.Sockets.TcpClient
        try { $client.Connect('127.0.0.1', $Port); $client.ReceiveTimeout = 10000; return $client } catch { $client.Close(); Start-Sleep -Milliseconds 100 }
    }
    return $null
}

function Read-TestPhoneResponse {
    <# Everything the server sends until it closes; '' when the connection was reset. #>
    param($Client)
    $buffer = New-Object 'byte[]' 65536
    $collected = New-Object System.IO.MemoryStream
    try {
        $stream = $Client.GetStream()
        while ($true) { $count = $stream.Read($buffer, 0, $buffer.Length); if ($count -le 0) { break }; $collected.Write($buffer, 0, $count) }
    } catch { $null = $_ }
    return [System.Text.Encoding]::ASCII.GetString($collected.ToArray())
}

function Get-TestPhonePort {
    <# A free loopback port chosen by the system. #>
    $probe = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
    $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
    return $port
}

Test-Case 'a trickling client and an oversized head get 400 or a close within the one deadline; the next request is served' {
    $port = Get-TestPhonePort
    $server = Start-TestPhoneServer -Port $port -MaxRequests 3 -DeadlineMilliseconds 1000
    try {
        # One byte every 300 ms: each read succeeds, so only a total deadline ends this request.
        $slowClient = Connect-TestPhoneServer -Port $port
        Assert-True ($null -ne $slowClient) 'connected'
        $slowWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $slowStream = $slowClient.GetStream()
        $requestBytes = [System.Text.Encoding]::ASCII.GetBytes('GET / HTTP/1.1 and more and more')
        $closedEarly = $false
        foreach ($oneByte in $requestBytes) {
            try { $slowStream.Write([byte[]]@($oneByte), 0, 1) } catch { $closedEarly = $true; break }
            Start-Sleep -Milliseconds 300
            if ($slowClient.Client.Poll(0, [System.Net.Sockets.SelectMode]::SelectRead)) { $closedEarly = $true; break }
        }
        $slowText = Read-TestPhoneResponse -Client $slowClient
        $slowMilliseconds = $slowWatch.ElapsedMilliseconds
        $slowClient.Close()
        Assert-True $closedEarly 'the server ended the trickle before the client finished'
        Assert-True ($slowMilliseconds -lt 2500) ('ended after ' + $slowMilliseconds + ' ms')
        Assert-True ($slowText -eq '' -or $slowText -match '^HTTP/1\.1 400 Bad Request') ('answer: ' + $slowText)

        # 9000 bytes and no blank line: over the 8 KB cap.
        $bigClient = Connect-TestPhoneServer -Port $port
        $bigWatch = [System.Diagnostics.Stopwatch]::StartNew()
        try { $bigClient.GetStream().Write([System.Text.Encoding]::ASCII.GetBytes('GET /' + ('a' * 9000)), 0, 9005) } catch { $null = $_ }
        $bigText = Read-TestPhoneResponse -Client $bigClient
        $bigMilliseconds = $bigWatch.ElapsedMilliseconds
        $bigClient.Close()
        Assert-True ($bigMilliseconds -lt 900) ('ended after ' + $bigMilliseconds + ' ms, before the deadline')
        Assert-True ($bigText -eq '' -or $bigText -match '^HTTP/1\.1 400 Bad Request') ('answer: ' + $bigText)

        $goodClient = Connect-TestPhoneServer -Port $port
        $goodBytes = [System.Text.Encoding]::ASCII.GetBytes("GET / HTTP/1.1`r`nHost: test`r`n`r`n")
        $goodClient.GetStream().Write($goodBytes, 0, $goodBytes.Length)
        $goodText = Read-TestPhoneResponse -Client $goodClient
        $goodClient.Close()
        Assert-Match $goodText '^HTTP/1\.1 200 OK'
        $null = $server.handle.AsyncWaitHandle.WaitOne(10000)
        Assert-True $server.handle.IsCompleted 'server stopped after three connections'
    } finally {
        $server.shell.Dispose()
    }
}

Test-Case 'the model is rebuilt while idle, so a request after the rebuild does not wait on it' {
    # Builds after the first take 1500 ms; the model is stale after 3 s. Timeline from the first
    # build: idle rebuild 3.0 to 4.5 s (build 2), next stale at 7.5 s. The second request comes
    # 5.5 s after the first, so it must get build 2 at once; rebuilding inside the request would
    # take at least 1500 ms.
    $port = Get-TestPhonePort
    $server = Start-TestPhoneServer -Port $port -MaxRequests 2 -RebuildSeconds 3 -SlowBuildMilliseconds 1500
    try {
        $requestBytes = [System.Text.Encoding]::ASCII.GetBytes("GET /model.json HTTP/1.1`r`nHost: test`r`n`r`n")
        $firstClient = Connect-TestPhoneServer -Port $port
        $firstClient.GetStream().Write($requestBytes, 0, $requestBytes.Length)
        $firstText = Read-TestPhoneResponse -Client $firstClient
        $firstClient.Close()
        Assert-Match $firstText '"version":\s*"build 1"'
        Start-Sleep -Milliseconds 5500
        $secondWatch = [System.Diagnostics.Stopwatch]::StartNew()
        $secondClient = Connect-TestPhoneServer -Port $port
        $secondClient.GetStream().Write($requestBytes, 0, $requestBytes.Length)
        $secondText = Read-TestPhoneResponse -Client $secondClient
        $secondMilliseconds = $secondWatch.ElapsedMilliseconds
        $secondClient.Close()
        Assert-Match $secondText '"version":\s*"build 2"' 'rebuilt between requests'
        Assert-True ($secondMilliseconds -lt 1000) ('answered in ' + $secondMilliseconds + ' ms')
        $null = $server.handle.AsyncWaitHandle.WaitOne(10000)
    } finally {
        $server.shell.Dispose()
    }
}

Test-Case 'request head reader: whole head, a closed connection, and the size cap' {
    $wholeStream = New-Object System.IO.MemoryStream(, [System.Text.Encoding]::ASCII.GetBytes("GET /x HTTP/1.1`r`nHost: a`r`n`r`n"))
    $whole = Read-HousePhoneRequestHead -Stream $wholeStream -DeadlineMilliseconds 1000
    Assert-True $whole.ok
    Assert-Equal 'GET /x HTTP/1.1' $whole.request_line
    $shortStream = New-Object System.IO.MemoryStream(, [System.Text.Encoding]::ASCII.GetBytes("GET /x HTTP/1.1`r`nHost: a`r`n"))
    $short = Read-HousePhoneRequestHead -Stream $shortStream -DeadlineMilliseconds 1000
    Assert-False $short.ok
    Assert-Equal 'connection closed before the request head ended' $short.reason
    $bigStream = New-Object System.IO.MemoryStream(, [System.Text.Encoding]::ASCII.GetBytes('a' * 100))
    $big = Read-HousePhoneRequestHead -Stream $bigStream -DeadlineMilliseconds 1000 -MaxBytes 64
    Assert-False $big.ok
    Assert-Equal 'request head over 64 bytes' $big.reason
}

Test-Case 'page shows the LIVE line and each live_room sensor answer, and still renders without live_room' {
    $withoutLiveRoom = New-TestPhoneModel
    $htmlWithout = Get-HousePhoneHtml -Model $withoutLiveRoom
    Assert-Match $htmlWithout 'LIVE \. this machine \. measured here, today' 'default LIVE line when live_room is absent'
    Assert-NotMatch $htmlWithout 'since breakfast \(' 'no live_room sensor rows without live_room'

    $withLiveRoom = New-TestPhoneModel
    $withLiveRoom['live_room'] = [ordered]@{
        line    = 'LIVE . this machine . measured here, today'
        sensors = @(
            [ordered]@{ room = 'laptop'; sensor = '\_tz.tz00'; quantity = 'chip'; answer = [ordered]@{ verdict = 'warmer'; text = '2 C warmer than at 08:10 +- 1 C' } },
            [ordered]@{ room = 'kitchen'; sensor = 'sht45'; quantity = 'air'; answer = [ordered]@{ verdict = 'colder'; text = '0.5 C colder than at 08:10 +- 0.2 C' } }
        )
    }
    $htmlWith = Get-HousePhoneHtml -Model $withLiveRoom
    Assert-Match $htmlWith 'LIVE \. this machine \. measured here, today'
    Assert-Match $htmlWith 'laptop chip since breakfast \(zone tz00\)'
    Assert-Match $htmlWith '2 C warmer than at 08:10 \+- 1 C'
    Assert-Match $htmlWith 'kitchen air since breakfast \(sht45\)'
    Assert-Match $htmlWith '0\.5 C colder than at 08:10 \+- 0\.2 C'
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
