<#
Script: 02-since-breakfast/HousePhonePage.ps1
What it does:
  The phone view of since breakfast. Builds one small page from the house model (the same model
  -Json prints): the kitchen answer first, then every room, then what this machine measures now,
  with the REPLAY line at the top whenever replay data is shown. The laptop (or a Raspberry Pi)
  serves it on the home Wi-Fi; the page reloads itself every 5 minutes. A request is answered from
  the last built model and never starts a rebuild; the model is rebuilt between requests, while
  the listener is idle, whenever it is older than 60 s (one thread: a request that arrives during
  such a rebuild waits for it to finish). GET / -> the page,
  GET /model.json -> the model, anything else -> 404. Each request head must arrive whole within
  3 s and fit in 8 KB, or the connection gets 400 and is closed.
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
# The model is rebuilt when it is older than this, between requests, never inside one.
# WHY: live sources move slowly; 60 s keeps any page load at most about a minute behind. Each
# rebuild reads every live source the builder names (weather too, unless offline), whether or not
# anyone is looking.
$Script:HousePhoneRebuildSeconds = 300
# One total deadline for the whole request head, and its largest size.
# WHY: the server answers one connection at a time; a client that trickles bytes or sends an
# endless header must not hold it. A phone sends its few hundred header bytes in milliseconds.
$Script:HousePhoneRequestDeadlineMilliseconds = 3000
$Script:HousePhoneMaxHeadBytes = 8192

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
    # Breakfast: the time, or '--' with its reason (the model's note, else 'breakfast time not set').
    $breakfastText = [string]$Model.breakfast_time
    if ([string]::IsNullOrWhiteSpace($breakfastText)) {
        $breakfastReason = [string]$Model.breakfast_note
        if ([string]::IsNullOrWhiteSpace($breakfastReason)) { $breakfastReason = 'breakfast time not set' }
        $breakfastText = '-- (' + $breakfastReason + ')'
    }
    [void]$builder.Append('<div class="note">replay cursor ' + (& $text ([string]$Model.replay.cursor).Substring(0, 16)) + ' recorded &middot; breakfast ' + (& $text $breakfastText) + '</div>')
    [void]$builder.Append('<div class="what">what you are looking at: each room&#39;s temperature change since breakfast in a recorded house, and what this machine measures now</div>')
    $kitchenRoom = $Model.replay.rooms[0]
    $kitchenClass = 'ash'
    if ($kitchenRoom.answer.verdict -eq 'colder' -or $kitchenRoom.answer.verdict -eq 'warmer') { $kitchenClass = 'ember' }
    [void]$builder.Append('<div class="k">is the kitchen colder than it was at breakfast?</div>')
    [void]$builder.Append('<p class="answer ' + $kitchenClass + '">' + (& $text $kitchenRoom.answer.text) + '</p>')
    # The offset note explains a change; with no change to show ('--') it would explain nothing.
    $knownVerdicts = @('colder', 'warmer', 'no change')
    if ($knownVerdicts -contains [string]$kitchenRoom.answer.verdict) {
        [void]$builder.Append('<div class="note">C &middot; one sensor, so its fixed offset cancels</div>')
    }
    [void]$builder.Append('<h2>other rooms since breakfast</h2>')
    for ($roomIndex = 1; $roomIndex -lt $Model.replay.rooms.Count; $roomIndex++) {
        $roomEntry = $Model.replay.rooms[$roomIndex]
        [void]$builder.Append('<div class="row"><span class="k">' + (& $text $roomEntry.room) + '</span>' + (& $text $roomEntry.answer.text) + '</div>')
    }
    [void]$builder.Append('<h2>here, now (this machine)</h2>')
    # The LIVE line opens this block, as the REPLAY line opens the replay block.
    $liveLineText = 'LIVE . this machine . measured here, today'
    if ($Model.Contains('live_room') -and $null -ne $Model.live_room) { $liveLineText = [string]$Model.live_room.line }
    [void]$builder.Append('<div class="row ember">' + (& $text $liveLineText) + '</div>')
    if (@($Model.here.readings).Count -eq 0) { [void]$builder.Append('<div class="row ash">-- (no live source read)</div>') }
    foreach ($liveReading in $Model.here.readings) {
        $formatted = Format-SinceBreakfastLiveReading -Reading $liveReading -NowUtc $NowUtc
        [void]$builder.Append('<div class="row"><span class="k">' + (& $text $formatted.key) + '</span>' + (& $text $formatted.value) + '</div>')
    }
    if ($Model.Contains('live_room') -and $null -ne $Model.live_room) {
        foreach ($liveSensor in @($Model.live_room.sensors)) {
            $liveSensorName = [string]$liveSensor.sensor
            if ($liveSensorName -match '^\\_tz\.(.+)$') { $liveSensorName = 'zone ' + $Matches[1] }
            [void]$builder.Append('<div class="row"><span class="k">' + (& $text ([string]$liveSensor.room + ' ' + [string]$liveSensor.quantity + ' since breakfast (' + $liveSensorName + ')')) + '</span>' + (& $text ([string]$liveSensor.answer.text)) + '</div>')
        }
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

function Read-HousePhoneRequestHead {
    <#
    What it does:
      Reads one HTTP request head (the request line and headers, up to the blank line) as raw
      bytes, under one total deadline and a size cap. A socket read timeout counts per read, so a
      client sending one byte every 2 s would never trip it; here each read may wait only for what
      is left of the one deadline, and the head may not grow past MaxBytes.
    Inputs:
      Stream [System.IO.Stream] (a NetworkStream), DeadlineMilliseconds [int], MaxBytes [int].
    Outputs:
      [ordered]@{ ok [bool]; request_line [string or $null]; reason [string] }. reason is '' when
      ok, otherwise 'request head not complete within N ms', 'request head over N bytes' or
      'connection closed before the request head ended'. Never throws.
    Units:
      Milliseconds; bytes.
    #>
    param(
        [Parameter(Mandatory = $true)]$Stream,
        [int]$DeadlineMilliseconds = $Script:HousePhoneRequestDeadlineMilliseconds,
        [int]$MaxBytes = $Script:HousePhoneMaxHeadBytes
    )
    $culture = [System.Globalization.CultureInfo]::InvariantCulture
    $slowReason = 'request head not complete within ' + $DeadlineMilliseconds.ToString($culture) + ' ms'
    $largeReason = 'request head over ' + $MaxBytes.ToString($culture) + ' bytes'
    $closedReason = 'connection closed before the request head ended'
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $headBytes = New-Object 'byte[]' $MaxBytes
    $headLength = 0
    while ($true) {
        if ($headLength -ge $MaxBytes) { return [ordered]@{ ok = $false; request_line = $null; reason = $largeReason } }
        $remainingMilliseconds = $DeadlineMilliseconds - [int]$stopwatch.ElapsedMilliseconds
        # 0 would mean 'wait forever' to the socket, so a spent deadline ends here.
        if ($remainingMilliseconds -le 0) { return [ordered]@{ ok = $false; request_line = $null; reason = $slowReason } }
        $readCount = 0
        try {
            if ($Stream.CanTimeout) { $Stream.ReadTimeout = $remainingMilliseconds }
            $readCount = $Stream.Read($headBytes, $headLength, $MaxBytes - $headLength)
        } catch {
            if ($stopwatch.ElapsedMilliseconds -ge $DeadlineMilliseconds) { return [ordered]@{ ok = $false; request_line = $null; reason = $slowReason } }
            return [ordered]@{ ok = $false; request_line = $null; reason = $closedReason }
        }
        if ($readCount -le 0) { return [ordered]@{ ok = $false; request_line = $null; reason = $closedReason } }
        # Look for the blank line (CRLF CRLF, or a bare LF LF) in the new bytes and the 3 before them.
        $scanStart = [Math]::Max(0, $headLength - 3)
        $headLength += $readCount
        for ($index = $scanStart; $index -lt $headLength; $index++) {
            if ($headBytes[$index] -ne 10) { continue }
            $endsHead = ($index -ge 1 -and $headBytes[$index - 1] -eq 10) -or
                ($index -ge 2 -and $headBytes[$index - 1] -eq 13 -and $headBytes[$index - 2] -eq 10)
            if (-not $endsHead) { continue }
            $headText = [System.Text.Encoding]::ASCII.GetString($headBytes, 0, $headLength)
            $requestLine = $headText.Split([char]10)[0].TrimEnd([char]13)
            return [ordered]@{ ok = $true; request_line = $requestLine; reason = '' }
        }
    }
}

function Start-HousePhoneServer {
    <#
    What it does:
      Serves the phone page until Ctrl+C (or MaxRequests). One connection at a time, one line per
      request. The model is built once at start; after that every request is answered from the
      last built model and never starts a rebuild. While the listener is idle (no connection
      Pending), the model is rebuilt whenever it is older than RebuildSeconds. There is one
      thread, so a request that arrives during such a rebuild waits for it to finish. A failed
      rebuild keeps the last model (its own time stays on the page) and is tried again after
      RebuildSeconds. A request head that is not whole within RequestDeadlineMilliseconds or is
      larger than 8 KB gets 400 and the connection is closed.
    Inputs:
      ModelBuilder [scriptblock] returning a model; Port [int]; Version [string];
      ListenAddress [IPAddress] (tests pass Loopback); MaxRequests [int] (0 = no limit; counts
      every connection, bad ones too); RebuildSeconds [int] (300, the page's own refresh); RequestDeadlineMilliseconds
      [int] (3000).
    Outputs:
      Console lines: header, the address to open, one line per request.
    #>
    param(
        [Parameter(Mandatory = $true)][scriptblock]$ModelBuilder,
        [int]$Port = 8643,
        [string]$Version = '',
        [System.Net.IPAddress]$ListenAddress = [System.Net.IPAddress]::Any,
        [int]$MaxRequests = 0,
        [int]$RebuildSeconds = $Script:HousePhoneRebuildSeconds,
        [int]$RequestDeadlineMilliseconds = $Script:HousePhoneRequestDeadlineMilliseconds
    )
    $midDot = [string][char]0x00B7
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $state = @{ model = (& $ModelBuilder); builtUtc = [DateTime]::UtcNow }
    $rebuildModel = {
        try {
            $state.model = (& $ModelBuilder)
        } catch {
            Write-Output ('model rebuild failed ' + $midDot + ' ' + ($_.Exception.Message -replace '\r?\n', ' ') + ' ' + $midDot + ' the last model is kept')
        }
        $state.builtUtc = [DateTime]::UtcNow
    }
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
            if (-not $listener.Pending()) {
                # Idle: rebuild here, between requests, or wait a moment for the next connection.
                $modelAgeSeconds = ([DateTime]::UtcNow - $state.builtUtc).TotalSeconds
                if ($modelAgeSeconds -ge $RebuildSeconds) {
                    & $rebuildModel
                } else {
                    Start-Sleep -Milliseconds 50
                }
                continue
            }
            $tcpClient = $listener.AcceptTcpClient()
            $requestPath = '-'
            $logNote = ''
            try {
                $tcpClient.SendTimeout = 3000
                $networkStream = $tcpClient.GetStream()
                $requestHead = Read-HousePhoneRequestHead -Stream $networkStream -DeadlineMilliseconds $RequestDeadlineMilliseconds
                if (-not $requestHead.ok) {
                    $routeResult = [ordered]@{ status = 400; reason = 'Bad Request'; contentType = 'text/plain; charset=utf-8'; body = ('bad request: ' + $requestHead.reason) }
                    $logNote = ' ' + $midDot + ' ' + $requestHead.reason
                } else {
                    $requestParts = ([string]$requestHead.request_line).Split(' ')
                    $requestPath = '/'
                    if ($requestParts.Count -ge 2) { $requestPath = $requestParts[1] }
                    $routeResult = Invoke-HousePhoneRoute -Path $requestPath -Model $state.model
                }
                $bodyBytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes([string]$routeResult.body)
                $headerText = 'HTTP/1.1 ' + $routeResult.status + ' ' + $routeResult.reason + "`r`n" + 'Content-Type: ' + $routeResult.contentType + "`r`n" + 'Content-Length: ' + $bodyBytes.Length + "`r`n" + "Cache-Control: no-store`r`nConnection: close`r`n`r`n"
                $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($headerText)
                $networkStream.Write($headerBytes, 0, $headerBytes.Length)
                $networkStream.Write($bodyBytes, 0, $bodyBytes.Length)
                $networkStream.Flush()
                Write-Output ([DateTime]::Now.ToString('HH:mm:ss', $invariantCulture) + ' ' + $midDot + ' ' + $requestPath + ' ' + $midDot + ' ' + $routeResult.status + $logNote)
            } catch {
                Write-Output ('request failed ' + $midDot + ' ' + ($_.Exception.Message -replace '\r?\n', ' ') + $logNote)
            } finally {
                $tcpClient.Close()
            }
            $servedCount++
        }
    } finally {
        $listener.Stop()
    }
}
