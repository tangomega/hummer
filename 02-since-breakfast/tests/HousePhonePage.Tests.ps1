<#
Script: 02-since-breakfast/tests/HousePhonePage.Tests.ps1
What it does:
  Offline tests for HousePhonePage.ps1: the page carries the REPLAY line, the kitchen answer
  first, every room and the live readings; its source is 7-bit ASCII with glyphs as entities and
  no script; the router answers /, /model.json and 404; a loopback server serves one request.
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

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
