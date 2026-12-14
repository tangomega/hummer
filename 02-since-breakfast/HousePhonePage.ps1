<#
Script: 02-since-breakfast/HousePhonePage.ps1
What it does:
  The phone view of since breakfast. Builds one small page from the house model (the same model
  -Json prints): the kitchen answer first, then every room, then what this machine measures now,
  with the REPLAY line at the top whenever replay data is shown. The laptop (or a Raspberry Pi)
  serves it on the home Wi-Fi; the page reloads itself every 5 minutes and the model is rebuilt
  then. GET / -> the page, GET /model.json -> the model, anything else -> 404.
Inputs:
  The Build-HouseModel hashtable; a TCP port; a model builder scriptblock for the server.
Outputs:
  HTML (ASCII; glyphs as entities), HTTP responses.
Units:
  Degrees Celsius; seconds for ages.
Compatibility:
  Strictly 7-bit ASCII source; Windows PowerShell 5.1 and PowerShell 7. TcpListener, so no admin
  URL reservation. Read-only. Network addresses come from chapter 1's Get-PhonePageLanAddresses.
#>

# Default port: one above chapter 1's phone page (8642), so both can run at once.
$Script:HousePhoneDefaultPort = 8643
# The page reloads itself every 5 minutes: the replay steps every 10 minutes and live sources are
# read when the model is rebuilt, so a faster reload would only repeat the same numbers.
$Script:HousePhoneRefreshSeconds = 300

function ConvertTo-HousePhoneHtmlText {
    <#
    What it does:
      HTML-escapes text and turns the glyphs the app uses into ASCII entities, so the page source
      stays 7-bit.
    Inputs:
      Text [string].
    Outputs:
      [string]
    #>
    param([AllowEmptyString()][string]$Text = '')
    $escapedText = [System.Net.WebUtility]::HtmlEncode($Text)
    $builder = New-Object System.Text.StringBuilder
    foreach ($character in $escapedText.ToCharArray()) {
        if ([int]$character -gt 126) { [void]$builder.Append('&#' + [int]$character + ';') } else { [void]$builder.Append($character) }
    }
    return $builder.ToString()
}

function Get-HousePhoneHtml {
    <#
    What it does:
      The whole phone page for one model.
    Inputs:
      Model [hashtable] (Build-HouseModel), NowUtc [DateTime] for live reading ages.
    Outputs:
      [string] HTML document.
    #>
    param([Parameter(Mandatory = $true)]$Model, [DateTime]$NowUtc = [DateTime]::UtcNow)
    $text = { param($value) ConvertTo-HousePhoneHtmlText -Text ([string]$value) }
    $builder = New-Object System.Text.StringBuilder
    $versionText = & $text $Model.version
    [void]$builder.Append('<!DOCTYPE html><html lang="en"><head><meta charset="utf-8">')
    [void]$builder.Append('<meta name="viewport" content="width=device-width, initial-scale=1"><meta name="color-scheme" content="dark">')
    [void]$builder.Append('<meta http-equiv="refresh" content="' + $Script:HousePhoneRefreshSeconds + '">')
    [void]$builder.Append('<title>since breakfast ' + $versionText + ' &middot; phone</title><style>')
    [void]$builder.Append(':root{--soot:#0e0b0a;--dim:#5c4a42;--ash:#8a7c73;--bone:#e8ded6;--ember:#d0623f;--plum:#9d6ba4;--verdigris:#5fa48f}')
    [void]$builder.Append('html,body{margin:0;background:var(--soot);color:var(--bone)}body{font:15px/1.45 ui-monospace,Menlo,Consolas,monospace;padding:18px 18px 28px}')
    [void]$builder.Append('.head{display:flex;justify-content:space-between;color:var(--ash);font-size:12px}.head b{color:var(--ember);font-weight:normal}')
    [void]$builder.Append('.replay{color:var(--plum);margin:14px 0 4px}.what,.note,.k{color:var(--ash)}.what{margin:10px 0 16px}')
    [void]$builder.Append('.answer{font-size:22px;line-height:1.3;margin:4px 0 4px}.ember{color:var(--ember)}.ash{color:var(--ash)}')
    [void]$builder.Append('h2{font-size:13px;font-weight:normal;color:var(--ash);border-bottom:1px solid var(--dim);margin:22px 0 8px;padding-bottom:4px}')
    [void]$builder.Append('.row{margin:0 0 8px}.row .k{display:block;font-size:12px}')
    [void]$builder.Append('</style></head><body>')
    [void]$builder.Append('<div class="head"><span><b>t&#9656;</b> since breakfast ' + $versionText + '</span><span>' + (& $text ([string]$Model.local_time).Substring(11, 5)) + '</span></div>')
    [void]$builder.Append('<div class="replay">' + (& $text $Model.replay.line) + '</div>')
    [void]$builder.Append('<div class="note">replay cursor ' + (& $text ([string]$Model.replay.cursor).Substring(0, 16)) + ' recorded &middot; breakfast ' + (& $text $(if ($Model.breakfast_time) { $Model.breakfast_time } else { '--' })) + '</div>')
    [void]$builder.Append('<div class="what">what you are looking at: each room&#39;s temperature change since breakfast in a recorded house, and what this laptop measures now</div>')
    $kitchenRoom = $Model.replay.rooms[0]
    $kitchenClass = 'ash'
    if ($kitchenRoom.answer.verdict -eq 'colder' -or $kitchenRoom.answer.verdict -eq 'warmer') { $kitchenClass = 'ember' }
    [void]$builder.Append('<div class="k">is the kitchen colder than it was at breakfast?</div>')
    [void]$builder.Append('<p class="answer ' + $kitchenClass + '">' + (& $text $kitchenRoom.answer.text) + '</p>')
    [void]$builder.Append('<div class="note">C &middot; one sensor, so its fixed offset cancels</div>')
    [void]$builder.Append('<h2>other rooms since breakfast</h2>')
    for ($roomIndex = 1; $roomIndex -lt $Model.replay.rooms.Count; $roomIndex++) {
        $roomEntry = $Model.replay.rooms[$roomIndex]
        [void]$builder.Append('<div class="row"><span class="k">' + (& $text $roomEntry.room) + '</span>' + (& $text $roomEntry.answer.text) + '</div>')
    }
    [void]$builder.Append('<h2>here, now (this machine)</h2>')
    if (@($Model.here.readings).Count -eq 0) { [void]$builder.Append('<div class="row ash">-- (no live source read)</div>') }
    foreach ($liveReading in $Model.here.readings) {
        $formatted = Format-SinceBreakfastLiveReading -Reading $liveReading -NowUtc $NowUtc
        [void]$builder.Append('<div class="row"><span class="k">' + (& $text $formatted.key) + '</span>' + (& $text $formatted.value) + '</div>')
    }
    [void]$builder.Append('<div class="note" style="margin-top:22px">replay: UCI appliances energy prediction (Candanedo, Feldheim, Deramaix 2017), CC BY 4.0 &middot; reloads every ' + [int]($Script:HousePhoneRefreshSeconds / 60) + ' min</div>')
    [void]$builder.Append('</body></html>')
    return $builder.ToString()
}

function Invoke-HousePhoneRoute {
    <#
    What it does:
      Pure router: a request path and a model to {status, reason, contentType, body}.
    Inputs:
      Path [string], Model [hashtable].
    Outputs:
      Ordered hashtable.
    #>
    param([string]$Path = '/', [Parameter(Mandatory = $true)]$Model)
    $pathOnly = ([string]$Path).Split('?')[0]
    if ($pathOnly -eq '/' -or $pathOnly -eq '/index.html') {
        return [ordered]@{ status = 200; reason = 'OK'; contentType = 'text/html; charset=utf-8'; body = (Get-HousePhoneHtml -Model $Model) }
    }
    if ($pathOnly -eq '/model.json') {
        return [ordered]@{ status = 200; reason = 'OK'; contentType = 'application/json'; body = (ConvertTo-Json -InputObject $Model -Depth 12) }
    }
    return [ordered]@{ status = 404; reason = 'Not Found'; contentType = 'text/plain; charset=utf-8'; body = 'not here: try /' }
}

function Start-HousePhoneServer {
    <#
    What it does:
      Serves the phone page until Ctrl+C (or MaxRequests). Rebuilds the model with ModelBuilder
      for each page load, but not more often than every 60 s. One line per request.
    Inputs:
      ModelBuilder [scriptblock] returning a model; Port [int]; Version [string];
      ListenAddress [IPAddress] (tests pass Loopback); MaxRequests [int] (0 = no limit).
    Outputs:
      Console lines: header, the address to open, one line per request.
    #>
    param(
        [Parameter(Mandatory = $true)][scriptblock]$ModelBuilder,
        [int]$Port = 8643,
        [string]$Version = '',
        [System.Net.IPAddress]$ListenAddress = [System.Net.IPAddress]::Any,
        [int]$MaxRequests = 0
    )
    $midDot = [string][char]0x00B7
    $state = @{ model = (& $ModelBuilder); builtUtc = [DateTime]::UtcNow }
    $listener = New-Object System.Net.Sockets.TcpListener($ListenAddress, $Port)
    $listener.Start()
    $servedCount = 0
    try {
        Write-Output ('t' + [string][char]0x25B8 + ' since breakfast ' + $Version + ' ' + $midDot + ' phone page')
        Write-Output ''
        $addressList = @()
        if (Get-Command Get-PhonePageLanAddresses -ErrorAction SilentlyContinue) { $addressList = @(Get-PhonePageLanAddresses) }
        if ($addressList.Count -eq 0) { Write-Output ('open on your phone: -- (no network address found) ' + $midDot + ' port ' + $Port) }
        foreach ($addressText in $addressList) { Write-Output ('open on your phone: http://' + $addressText + ':' + $Port) }
        Write-Output 'stop with ctrl+c'
        while ($MaxRequests -eq 0 -or $servedCount -lt $MaxRequests) {
            $tcpClient = $listener.AcceptTcpClient()
            try {
                $tcpClient.ReceiveTimeout = 3000
                $tcpClient.SendTimeout = 3000
                $networkStream = $tcpClient.GetStream()
                $asciiEncoding = [System.Text.Encoding]::ASCII
                $requestReader = New-Object System.IO.StreamReader($networkStream, $asciiEncoding, $false, 1024, $true)
                $requestLine = $requestReader.ReadLine()
                $headerLine = $requestLine
                $headerCount = 0
                while ($null -ne $headerLine -and $headerLine.Length -gt 0 -and $headerCount -lt 100) { $headerLine = $requestReader.ReadLine(); $headerCount++ }
                $requestPath = '/'
                if ($null -ne $requestLine) { $requestParts = $requestLine.Split(' '); if ($requestParts.Count -ge 2) { $requestPath = $requestParts[1] } }
                if (([DateTime]::UtcNow - $state.builtUtc).TotalSeconds -ge 60) { $state.model = (& $ModelBuilder); $state.builtUtc = [DateTime]::UtcNow }
                $routeResult = Invoke-HousePhoneRoute -Path $requestPath -Model $state.model
                $bodyBytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes([string]$routeResult.body)
                $headerText = 'HTTP/1.1 ' + $routeResult.status + ' ' + $routeResult.reason + "`r`n" + 'Content-Type: ' + $routeResult.contentType + "`r`n" + 'Content-Length: ' + $bodyBytes.Length + "`r`n" + "Cache-Control: no-store`r`nConnection: close`r`n`r`n"
                $headerBytes = $asciiEncoding.GetBytes($headerText)
                $networkStream.Write($headerBytes, 0, $headerBytes.Length)
                $networkStream.Write($bodyBytes, 0, $bodyBytes.Length)
                $networkStream.Flush()
                Write-Output ([DateTime]::Now.ToString('HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture) + ' ' + $midDot + ' ' + $requestPath + ' ' + $midDot + ' ' + $routeResult.status)
            } catch {
                Write-Output ('request failed ' + $midDot + ' ' + ($_.Exception.Message -replace '\r?\n', ' '))
            } finally {
                $tcpClient.Close()
            }
            $servedCount++
        }
    } finally {
        $listener.Stop()
    }
}
