<#
Script: 01-fraction-clock/PhonePage.ps1
What it does:
  The phone version of fraction clock. The laptop (or a Raspberry Pi) serves one small web page
  on the home Wi-Fi. A phone opens it; the page times several HTTP round trips to the laptop,
  keeps the shortest, and works out how far the phone's clock is from the laptop's (+- half that
  round trip). The laptop adds its own SNTP reading against UTC, so the page can say how far the
  phone is from UTC, with every link of the chain measured.
Inputs:
  A TCP port, the laptop clock, and an SNTP probe (Get-SntpReadings schema) or none (offline).
Outputs:
  HTTP responses: GET / -> the page (text/html), GET /now -> one JSON timestamp, anything else -> 404.
Units:
  Clock times in Unix milliseconds (ms since 1970-01-01T00:00:00Z); offsets and +- in seconds (s)
  on screen, milliseconds (ms) in JSON.
Compatibility:
  Strictly 7-bit ASCII source (glyphs on the page are HTML entities); Windows PowerShell 5.1 and
  PowerShell 7 (Windows/Linux). Uses System.Net.Sockets.TcpListener, so it needs no admin URL
  reservation (HttpListener would). Read-only: it never changes the laptop's clock.
#>

# Default port: an arbitrary high port for this app (no registry claim); -Port picks another.
$Script:PhonePageDefaultPort = 8642
# Unix epoch as .NET ticks (100 ns each): 1970-01-01T00:00:00Z.
$Script:PhonePageUnixEpochTicks = 621355968000000000L
# .NET ticks per millisecond (100 ns ticks).
$Script:PhonePageTicksPerMs = 10000.0
# Refresh the laptop's own SNTP reading when a page is opened and the last one is older than this.
# Human pace: at most one SNTP query per page load, never on the /now round trips themselves.
$Script:PhonePageSntpRefreshSeconds = 30

function ConvertTo-PhonePageUnixMs {
    <#
    What it does:
      Converts a UTC DateTime to Unix milliseconds with sub-millisecond decimals kept.
    Inputs:
      Utc [DateTime] - instant in UTC.
    Outputs:
      [double] milliseconds since 1970-01-01T00:00:00Z.
    Units:
      Milliseconds (ms).
    #>
    param([Parameter(Mandatory = $true)][DateTime]$Utc)

    $utcTicks = $Utc.ToUniversalTime().Ticks
    return ([double]($utcTicks - $Script:PhonePageUnixEpochTicks)) / $Script:PhonePageTicksPerMs
}

function Format-PhonePageOffsetText {
    <#
    What it does:
      Writes an offset as "0.11 s slow +- 0.02 s", showing only the decimals the +- supports
      (the same rule as the page's script and the rest of the app).
    Inputs:
      FastMs [double] - how far ahead the clock is (negative = behind), in ms.
      UncMs [double or null] - +- bound in ms; null or <= 0 prints "-- (no uncertainty)".
    Outputs:
      [string] offset text with the +- glyph.
    Units:
      Input in milliseconds (ms); output in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)][double]$FastMs,
        $UncMs = $null
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $plusMinusGlyph = [string][char]0x00B1
    $directionWord = if ($FastMs -ge 0) { 'fast' } else { 'slow' }
    $absSeconds = [Math]::Abs($FastMs) / 1000.0
    if ($null -eq $UncMs -or [double]$UncMs -le 0) {
        # No valid bound: never invent decimal digits without a positive +- uncertainty.
        return '-- (no uncertainty)'
    }
    $uncSeconds = [double]$UncMs / 1000.0
    # Decimals follow the bound: >= 1 s -> 0, >= 0.1 s -> 1, >= 0.01 s -> 2, else 3.
    $decimalCount = 3
    if ($uncSeconds -ge 1.0) { $decimalCount = 0 } elseif ($uncSeconds -ge 0.1) { $decimalCount = 1 } elseif ($uncSeconds -ge 0.01) { $decimalCount = 2 }
    $formatText = if ($decimalCount -eq 0) { '0' } else { '0.' + ('0' * $decimalCount) }
    return ($absSeconds.ToString($formatText, $invariantCulture) + " s $directionWord $plusMinusGlyph " + $uncSeconds.ToString($formatText, $invariantCulture) + ' s')
}

function Build-PhonePageLaptopStatus {
    <#
    What it does:
      Turns the laptop's SNTP probe into the small "laptop vs UTC" record the page needs.
      With no probe, the laptop's offset and +- are null with a reason (never 0, never a default).
    Inputs:
      Probe [hashtable or null] - answering SNTP probe (offsetMs = server - laptop, uncToUtcMs, host, stratum, observedAtUtc).
      NowUtc [DateTime] - laptop clock now (for the reading's age).
      Reason [string] - why there is no probe (e.g. 'no server answered', 'offline').
    Outputs:
      Ordered hashtable {laptopFastMs, laptopUncMs, source, stratum, ageSeconds, reason}.
    Units:
      laptopFastMs and laptopUncMs in milliseconds (ms); ageSeconds in seconds (s).
    #>
    param(
        $Probe = $null,
        [Parameter(Mandatory = $true)][DateTime]$NowUtc,
        [string]$Reason = 'no server answered'
    )

    if ($null -eq $Probe -or $null -eq $Probe.offsetMs) {
        return [ordered]@{
            laptopFastMs = $null
            laptopUncMs  = $null
            source       = $null
            stratum      = $null
            ageSeconds   = $null
            reason       = $Reason
        }
    }

    # SntpClient's offsetMs is (server - laptop): positive means the laptop is behind (slow).
    # The page wants "how far ahead the laptop is", so flip the sign.
    $laptopFastMs = -1.0 * [double]$Probe.offsetMs
    $laptopUncMs = if ($null -ne $Probe.uncToUtcMs) { [double]$Probe.uncToUtcMs } else { $null }
    $probeAgeSeconds = $null
    if ($null -ne $Probe.observedAtUtc) {
        $probeObservedUtc = ([DateTime]$Probe.observedAtUtc).ToUniversalTime()
        $probeAgeSeconds = [int][Math]::Max(0, [Math]::Floor(($NowUtc.ToUniversalTime() - $probeObservedUtc).TotalSeconds))
    }
    return [ordered]@{
        laptopFastMs = $laptopFastMs
        laptopUncMs  = $laptopUncMs
        source       = [string]$Probe.host
        stratum      = $Probe.stratum
        ageSeconds   = $probeAgeSeconds
        reason       = if ($null -eq $laptopUncMs) { 'server gave no bound' } else { '' }
    }
}

function ConvertTo-PhonePageNowJson {
    <#
    What it does:
      Builds the /now answer: the laptop clock at the moment the request arrived, plus the
      laptop's own measured offset from UTC, as compact JSON (invariant culture, no locale commas).
    Inputs:
      LaptopUnixMs [double] - laptop clock when the request line was read, in Unix ms.
      LaptopStatus [hashtable] - Build-PhonePageLaptopStatus output.
      Version [string] - app version, echoed so the page can show it.
    Outputs:
      [string] JSON text.
    Units:
      Milliseconds (ms) for every time field; ageSeconds in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)][double]$LaptopUnixMs,
        [Parameter(Mandatory = $true)]$LaptopStatus,
        [string]$Version = '--'
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    # Numbers are written by hand (not ConvertTo-Json) so PS 5.1 and 7 give identical text.
    $formatNumberOrNull = {
        param($numberValue, [string]$formatText)
        if ($null -eq $numberValue) { return 'null' }
        return ([double]$numberValue).ToString($formatText, $invariantCulture)
    }
    $formatStringOrNull = {
        param($textValue)
        if ($null -eq $textValue -or [string]::IsNullOrEmpty([string]$textValue)) { return 'null' }
        $escapedText = ([string]$textValue).Replace('\', '\\').Replace('"', '\"')
        return '"' + $escapedText + '"'
    }

    $jsonParts = @(
        ('"laptopUnixMs":' + (& $formatNumberOrNull $LaptopUnixMs '0.000')),
        ('"laptopFastMs":' + (& $formatNumberOrNull $LaptopStatus.laptopFastMs '0.000')),
        ('"laptopUncMs":' + (& $formatNumberOrNull $LaptopStatus.laptopUncMs '0.000')),
        ('"source":' + (& $formatStringOrNull $LaptopStatus.source)),
        ('"stratum":' + (& $formatNumberOrNull $LaptopStatus.stratum '0')),
        ('"ageSeconds":' + (& $formatNumberOrNull $LaptopStatus.ageSeconds '0')),
        ('"reason":' + (& $formatStringOrNull $LaptopStatus.reason)),
        ('"version":' + (& $formatStringOrNull $Version))
    )
    return '{' + ($jsonParts -join ',') + '}'
}

function Get-PhonePageHtml {
    <#
    What it does:
      Returns the whole phone page: tangoSHELL colours, the brief t>s logo drop (tap to skip),
      the version, one-glance answer first, then the measured chain. All maths runs on the phone.
    Inputs:
      Version [string] - app version shown on the page.
    Outputs:
      [string] HTML document (ASCII; glyphs as entities).
    Units:
      None (markup). The script inside works in milliseconds (ms) and shows seconds (s).
    #>
    param([string]$Version = '--')

    # Single-quoted here-string: PowerShell does not expand anything inside it; __VERSION__ is
    # replaced afterwards with an HTML-escaped version string.
    $pageTemplate = @'
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="dark">
<title>fraction clock __VERSION__ &middot; phone</title>
<style>
  /* tangoSHELL inks, the same RGB values as shared/TangoShell.ps1 */
  :root { --soot:#0e0b0a; --dim:#5c4a42; --ash:#8a7c73; --bone:#e8ded6; --ember:#d0623f;
          --plum:#9d6ba4; --verdigris:#5fa48f; --ok:#6b9e78; --warn:#d9a441; }
  html, body { margin:0; background:var(--soot); color:var(--bone); }
  body { font: 15px/1.45 ui-monospace, "SF Mono", Menlo, Consolas, "DejaVu Sans Mono", monospace;
         padding: max(18px, env(safe-area-inset-top)) 18px 28px; -webkit-text-size-adjust:100%; }
  .head { display:flex; justify-content:space-between; color:var(--ash); font-size:12px; }
  .head b { color:var(--ember); font-weight:normal; }
  .what { color:var(--ash); margin:14px 0 18px; }
  .answer { font-size:22px; line-height:1.3; margin:0 0 6px; }
  .answer .pm { color:var(--plum); }
  .label { color:var(--ash); font-size:12px; }
  .chain { margin:22px 0 0; padding:0; list-style:none; }
  .chain li { margin:0 0 10px; }
  .chain .hop { color:var(--verdigris); }
  .chain .note { color:var(--ash); display:block; padding-left:2ch; }
  .ruler { margin:18px 0 4px; height:28px; position:relative; }
  .ruler .track { position:absolute; left:0; right:0; top:13px; height:1px; background:var(--dim); }
  .ruler .zero { position:absolute; left:50%; top:4px; width:1px; height:20px; background:var(--verdigris); }
  .ruler .bar { position:absolute; top:12px; height:3px; background:var(--plum); }
  .ruler .dot { position:absolute; top:8px; width:11px; height:11px; margin-left:-5px; border-radius:50%; background:var(--ember); }
  .scale { display:flex; justify-content:space-between; color:var(--ash); font-size:12px; }
  button { margin-top:24px; width:100%; padding:14px; font:inherit; color:var(--bone);
           background:transparent; border:1px solid var(--dim); border-radius:6px; }
  button:active { border-color:var(--ember); }
  .why { color:var(--ash); font-size:12px; margin-top:22px; }
  #drop { position:fixed; inset:0; background:var(--soot); display:flex; flex-direction:column;
          align-items:center; justify-content:center; z-index:2; }
  #drop .mark { color:var(--ember); font-size:40px; letter-spacing:.2em; }
  #drop .tri { display:inline-block; }
  #drop .tick { transform:translateX(.18em); }
  #drop .sub { color:var(--ash); font-size:12px; margin-top:10px; }
</style>
</head>
<body>
<div id="drop" aria-hidden="true"><div class="mark">t <span class="tri" id="tri">&#9656;</span> s</div>
  <div class="sub">tangoSHELL &middot; fraction clock __VERSION__</div></div>

<div class="head"><span><b>t&#9656;</b> fraction clock __VERSION__</span><span id="stamp">--</span></div>
<div class="what">what you are looking at: your phone's clock compared with this laptop, and the laptop with UTC</div>

<p class="answer" id="answer">measuring&hellip;</p>
<div class="label" id="answerLabel"></div>

<div class="ruler" id="ruler"><div class="track"></div><div class="zero"></div></div>
<div class="scale"><span id="scaleLeft"></span><span>UTC</span><span id="scaleRight"></span></div>

<ul class="chain">
  <li><span class="hop">this phone</span> <span id="phoneLine">--</span>
      <span class="note">its own clock, read in whole milliseconds (&plusmn; 1 ms) &middot; M</span></li>
  <li><span class="hop">&rarr; this laptop</span> <span id="lanLine">--</span>
      <span class="note" id="lanNote">--</span></li>
  <li><span class="hop">&rarr; <span id="srcName">time server</span></span> <span id="sntpLine">--</span>
      <span class="note" id="sntpNote">--</span></li>
  <li><span class="hop">&rarr; UTC</span>
      <span class="note">from about 450 clocks in about 80 labs, computed by BIPM near Paris a month later &middot; S</span></li>
</ul>

<button id="again" type="button">measure again</button>

<div class="why">why it works: each round trip brackets the laptop's stamp between two phone readings,
so the true offset can be off by at most half the round trip. the shortest of several trips is kept.</div>

<script>
"use strict";
// --- maths (kept small and pure so it can be checked on its own) --------------------------
// One round trip: phone reads t0, asks, laptop stamps L, phone reads t3 (all Unix ms).
// The laptop's stamp lies between t0 and t3 on the phone's clock (plus the offset), so
//   phoneAheadOfLaptopMs = (t0 + t3) / 2 - L,   bound = (t3 - t0) / 2.
function roundTrip(t0, laptopMs, t3) {
  return { aheadMs: (t0 + t3) / 2 - laptopMs, boundMs: (t3 - t0) / 2, rttMs: t3 - t0 };
}
// Keep the trip with the shortest round trip: its bound is the tightest.
function bestTrip(trips) {
  var best = null;
  for (var i = 0; i < trips.length; i++) { if (best === null || trips[i].rttMs < best.rttMs) best = trips[i]; }
  return best;
}
// Phone vs UTC = phone vs laptop + laptop vs UTC. Bounds add (worst case).
// The phone's Date.now() is whole milliseconds, so add 1 ms for its own reading.
function chain(trip, laptopFastMs, laptopUncMs) {
  var lan = { aheadMs: trip.aheadMs, boundMs: trip.boundMs + 1 };
  if (laptopFastMs === null || laptopUncMs === null || laptopUncMs <= 0) return { lan: lan, utc: null };
  return { lan: lan, utc: { aheadMs: trip.aheadMs + laptopFastMs, boundMs: lan.boundMs + laptopUncMs } };
}
// Show a value only to the digits its bound supports (the app's precision rule).
function decimalsFor(boundS) {
  if (boundS >= 1) return 0; if (boundS >= 0.1) return 1; if (boundS >= 0.01) return 2; return 3;
}
function sideText(aheadMs, boundMs, word) {
  var s = Math.abs(aheadMs) / 1000, b = boundMs / 1000, d = decimalsFor(b);
  var dir = aheadMs >= 0 ? "fast" : "slow";
  return s.toFixed(d) + " s " + dir + " \u00b1 " + b.toFixed(d) + " s";
}
// --- page -----------------------------------------------------------------------------------
function el(id) { return document.getElementById(id); }
function sleep(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
async function measure() {
  el("answer").textContent = "measuring\u2026"; el("answerLabel").textContent = "";
  var trips = [], last = null;
  try {
    for (var i = 0; i < 9; i++) {
      var t0 = Date.now();
      var res = await fetch("/now?n=" + i + "&t=" + t0, { cache: "no-store" });
      if (!res.ok) throw new Error("http " + res.status);
      var t3 = Date.now();
      last = await res.json();
      trips.push(roundTrip(t0, last.laptopUnixMs, t3));
      await sleep(120);   // human pace: about one request every 0.15 s, 9 in all
    }
  } catch (err) {
    el("answer").textContent = "\u2715 unreachable";
    el("answerLabel").textContent = "why: the laptop did not answer /now \u00b7 try: check that fraction-clock -Serve is still running on the same Wi-Fi";
    el("lanLine").textContent = "\u00b7 -- (unreachable)";
    el("lanNote").textContent = "no reply from laptop \u00b7 M";
    el("sntpLine").textContent = "\u00b7 -- (unreachable)";
    el("sntpNote").textContent = "no reply from laptop";
    drawRuler(null);
    return;
  }
  var best = bestTrip(trips);
  var c = chain(best, last.laptopFastMs, last.laptopUncMs);
  el("stamp").textContent = new Date().toISOString().slice(11, 19) + " UTC (phone)";
  el("phoneLine").textContent = "\u00b7 " + trips.length + " round trips, shortest " + best.rttMs.toFixed(0) + " ms";
  el("lanLine").textContent = "\u00b7 phone is " + sideText(c.lan.aheadMs, c.lan.boundMs) + " against the laptop";
  el("lanNote").textContent = "home Wi-Fi, HTTP, \u00b1 half the shortest round trip + 1 ms \u00b7 M";
  if (last.laptopFastMs === null || last.laptopUncMs === null || last.laptopUncMs <= 0) {
    el("srcName").textContent = last.source ? (last.source + " (stratum " + last.stratum + ")") : "time server";
    el("sntpLine").textContent = "\u00b7 -- (" + (last.reason || "no reading") + ")";
    el("sntpNote").textContent = last.laptopFastMs === null
      ? "the laptop could not reach a time server, so the phone vs UTC is --"
      : "the laptop has no uncertainty bound from the time server, so the phone vs UTC is --";
  } else {
    el("srcName").textContent = last.source + " (stratum " + last.stratum + ")";
    el("sntpLine").textContent = "\u00b7 laptop is " + sideText(last.laptopFastMs, last.laptopUncMs);
    el("sntpNote").textContent = "SNTP over UDP 123, read " + last.ageSeconds + " s ago \u00b7 M";
  }
  if (c.utc === null) {
    el("answer").innerHTML = "your phone is -- from UTC";
    el("answerLabel").textContent = "M \u00b7 compared with the laptop only (see below)";
    drawRuler(null);
  } else {
    el("answer").innerHTML = "your phone is " + sideText(c.utc.aheadMs, c.utc.boundMs).replace("\u00b1", "<span class=pm>\u00b1") + "</span>";
    el("answerLabel").textContent = "M \u00b7 against UTC, through this laptop and " + last.source;
    drawRuler(c.utc);
  }
}
// Ruler on a 1-2-5 scale around UTC: the dot is the phone, the plum bar its \u00b1.
function drawRuler(u) {
  var r = el("ruler"); var old = r.querySelectorAll(".bar,.dot"); for (var i = 0; i < old.length; i++) old[i].remove();
  if (u === null) { el("scaleLeft").textContent = ""; el("scaleRight").textContent = ""; return; }
  var need = Math.abs(u.aheadMs) + u.boundMs, steps = [1,2,5], span = 1;
  outer: for (var e = 0; e < 7; e++) { for (var k = 0; k < 3; k++) { span = steps[k] * Math.pow(10, e); if (span >= need) break outer; } }
  function pos(ms) { return 50 + 50 * Math.max(-1, Math.min(1, ms / span)); }
  var bar = document.createElement("div"); bar.className = "bar";
  bar.style.left = pos(u.aheadMs - u.boundMs) + "%"; bar.style.width = (pos(u.aheadMs + u.boundMs) - pos(u.aheadMs - u.boundMs)) + "%";
  var dot = document.createElement("div"); dot.className = "dot"; dot.style.left = pos(u.aheadMs) + "%";
  r.appendChild(bar); r.appendChild(dot);
  var label = span >= 1000 ? (span / 1000) + " s" : span + " ms";
  el("scaleLeft").textContent = "\u2212" + label + " slow"; el("scaleRight").textContent = "fast +" + label;
}
// Logo drop: about 1 s, the triangle ticks once, tap anywhere to skip; skipped under reduced motion.
(function () {
  var d = el("drop"), done = false;
  function hide() { if (done) return; done = true; d.remove(); measure(); }
  if (window.matchMedia && window.matchMedia("(prefers-reduced-motion: reduce)").matches) { hide(); return; }
  d.addEventListener("click", hide);
  setTimeout(function () { var t = el("tri"); if (t) t.classList.add("tick"); }, 450);
  setTimeout(hide, 1000);
})();
el("again").addEventListener("click", measure);
</script>
</body>
</html>
'@

    $escapedVersion = [System.Net.WebUtility]::HtmlEncode([string]$Version)
    return $pageTemplate.Replace('__VERSION__', $escapedVersion)
}

function Invoke-PhonePageRoute {
    <#
    What it does:
      Pure request router: maps a request path to a status, content type and body. No sockets,
      so it is tested directly.
    Inputs:
      Path [string] - request target from the HTTP request line (query string allowed).
      LaptopUnixMs [double] - laptop clock when the request line was read (Unix ms).
      LaptopStatus [hashtable] - Build-PhonePageLaptopStatus output.
      Version [string] - app version.
    Outputs:
      Ordered hashtable {status [int], reason [string], contentType [string], body [string]}.
    Units:
      Milliseconds (ms) inside the JSON body.
    #>
    param(
        [string]$Path = '/',
        [Parameter(Mandatory = $true)][double]$LaptopUnixMs,
        [Parameter(Mandatory = $true)]$LaptopStatus,
        [string]$Version = '--'
    )

    $pathOnly = ([string]$Path).Split('?')[0]
    if ($pathOnly -eq '/' -or $pathOnly -eq '/index.html') {
        return [ordered]@{ status = 200; reason = 'OK'; contentType = 'text/html; charset=utf-8'; body = (Get-PhonePageHtml -Version $Version) }
    }
    if ($pathOnly -eq '/now') {
        return [ordered]@{ status = 200; reason = 'OK'; contentType = 'application/json'; body = (ConvertTo-PhonePageNowJson -LaptopUnixMs $LaptopUnixMs -LaptopStatus $LaptopStatus -Version $Version) }
    }
    return [ordered]@{ status = 404; reason = 'Not Found'; contentType = 'text/plain; charset=utf-8'; body = 'not here: try /' }
}

function Invoke-PhonePageServeOnce {
    <#
    What it does:
      Accepts one waiting connection, reads its request line, stamps the laptop clock right
      then (before anything else), routes it, writes the response and closes the connection.
    Inputs:
      Listener [System.Net.Sockets.TcpListener] - started listener with a pending connection.
      LaptopStatusProvider [scriptblock] - returns the current laptop status; given the path so
        a page load can refresh the SNTP reading.
      Version [string] - app version.
      ClockProvider [scriptblock or null] - test hook returning the laptop UTC DateTime.
    Outputs:
      Ordered hashtable {path, status, laptopUnixMs}.
    Units:
      laptopUnixMs in milliseconds (ms).
    #>
    param(
        [Parameter(Mandatory = $true)]$Listener,
        [Parameter(Mandatory = $true)][scriptblock]$LaptopStatusProvider,
        [string]$Version = '--',
        [scriptblock]$ClockProvider = $null
    )

    $tcpClient = $Listener.AcceptTcpClient()
    return Invoke-PhonePageServeClient -TcpClient $tcpClient -LaptopStatusProvider $LaptopStatusProvider -Version $Version -ClockProvider $ClockProvider
}

function Invoke-PhonePageServeClient {
    <#
    What it does:
      Serves one already-accepted connection: reads its request line, stamps the laptop clock
      right then (before anything else), routes it, writes the response and closes it.
      The connection is always closed, even when reading or writing fails.
    Inputs:
      TcpClient [System.Net.Sockets.TcpClient] - an accepted connection.
      LaptopStatusProvider [scriptblock] - returns the current laptop status; given the path.
      Version [string] - app version.
      ClockProvider [scriptblock or null] - test hook returning the laptop UTC DateTime.
    Outputs:
      Ordered hashtable {path, status, laptopUnixMs}. Throws if the socket fails.
    Units:
      laptopUnixMs in milliseconds (ms).
    #>
    param(
        [Parameter(Mandatory = $true)]$TcpClient,
        [Parameter(Mandatory = $true)][scriptblock]$LaptopStatusProvider,
        [string]$Version = '--',
        [scriptblock]$ClockProvider = $null
    )

    $tcpClient = $TcpClient
    try {
        $tcpClient.ReceiveTimeout = 3000
        $tcpClient.SendTimeout = 3000
        $networkStream = $tcpClient.GetStream()
        $asciiEncoding = [System.Text.Encoding]::ASCII
        $requestReader = New-Object System.IO.StreamReader($networkStream, $asciiEncoding, $false, 1024, $true)
        $requestLine = $requestReader.ReadLine()

        # Stamp first: everything after this line only adds to the phone's round trip, not to the error.
        $laptopNowUtc = if ($null -ne $ClockProvider) { & $ClockProvider } else { [DateTime]::UtcNow }
        $laptopUnixMs = ConvertTo-PhonePageUnixMs -Utc $laptopNowUtc

        # Drain the header lines (up to the blank line) so the client sees a clean close.
        $headerLine = $requestLine
        $headerCount = 0
        while ($null -ne $headerLine -and $headerLine.Length -gt 0 -and $headerCount -lt 100) {
            $headerLine = $requestReader.ReadLine()
            $headerCount++
        }

        $requestPath = '/'
        if ($null -ne $requestLine) {
            $requestParts = $requestLine.Split(' ')
            if ($requestParts.Count -ge 2) {
                $requestPath = $requestParts[1]
            }
        }

        $laptopStatus = & $LaptopStatusProvider $requestPath
        $routeResult = Invoke-PhonePageRoute -Path $requestPath -LaptopUnixMs $laptopUnixMs -LaptopStatus $laptopStatus -Version $Version

        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        $bodyBytes = $utf8NoBom.GetBytes([string]$routeResult.body)
        # no-store: every /now must reach the laptop; a cached answer would be a stale stamp.
        $headerText = "HTTP/1.1 $($routeResult.status) $($routeResult.reason)`r`n" +
            "Content-Type: $($routeResult.contentType)`r`n" +
            "Content-Length: $($bodyBytes.Length)`r`n" +
            "Cache-Control: no-store`r`n" +
            "Connection: close`r`n`r`n"
        $headerBytes = $asciiEncoding.GetBytes($headerText)
        $networkStream.Write($headerBytes, 0, $headerBytes.Length)
        $networkStream.Write($bodyBytes, 0, $bodyBytes.Length)
        $networkStream.Flush()

        return [ordered]@{ path = $requestPath; status = [int]$routeResult.status; laptopUnixMs = $laptopUnixMs }
    } finally {
        $tcpClient.Close()
    }
}

function Get-PhonePageLanAddresses {
    <#
    What it does:
      Lists this machine's IPv4 addresses a phone on the same network could reach
      (interfaces that are up; no loopback, no 169.254 link-local; only interfaces with a
      default gateway when any has one, so virtual WSL/Hyper-V adapters are left out).
    Inputs:
      None.
    Outputs:
      [string[]] dotted IPv4 addresses (may be empty).
    Units:
      None.
    #>
    $addressList = New-Object System.Collections.Generic.List[string]
    # Addresses on interfaces that have a default gateway (the home router). WHY: virtual
    # adapters (WSL, Hyper-V, Docker) have no gateway, and a phone can never reach them.
    $gatewayAddressList = New-Object System.Collections.Generic.List[string]
    try {
        foreach ($networkInterface in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
            if ($networkInterface.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) { continue }
            if ($networkInterface.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback) { continue }
            $interfaceProperties = $networkInterface.GetIPProperties()
            $hasIpv4Gateway = $false
            foreach ($gatewayInfo in $interfaceProperties.GatewayAddresses) {
                if ($null -ne $gatewayInfo.Address -and $gatewayInfo.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and $gatewayInfo.Address.ToString() -ne '0.0.0.0') { $hasIpv4Gateway = $true }
            }
            foreach ($unicastInfo in $interfaceProperties.UnicastAddresses) {
                $ipAddress = $unicastInfo.Address
                if ($ipAddress.AddressFamily -ne [System.Net.Sockets.AddressFamily]::InterNetwork) { continue }
                $addressText = $ipAddress.ToString()
                if ($addressText.StartsWith('127.') -or $addressText.StartsWith('169.254.')) { continue }
                if (-not $addressList.Contains($addressText)) { $addressList.Add($addressText) }
                if ($hasIpv4Gateway -and -not $gatewayAddressList.Contains($addressText)) { $gatewayAddressList.Add($addressText) }
            }
        }
    } catch {
        # Some sandboxes block interface enumeration; the caller prints '--' with a reason.
    }
    # Prefer the router-facing addresses; fall back to every address when none has a gateway.
    if ($gatewayAddressList.Count -gt 0) { return $gatewayAddressList.ToArray() }
    return $addressList.ToArray()
}

function Start-PhonePageServer {
    <#
    What it does:
      Serves the phone page until q is pressed (or Ctrl+C). Prints the address to open on the
      phone, the laptop's own reading against UTC, and one line per page load. Asks SNTP once
      at start and again only when a page is opened and the last reading is older than 30 s.
    Inputs:
      Port [int] - TCP port (default 8642).
      Offline [switch] - never ask SNTP; the page then shows phone vs laptop only.
      Version [string] - app version.
      SntpReader [scriptblock or null] - returns a Get-SntpReadings result (test hook).
      MaxRequests [int] - stop after this many requests (0 = no limit; tests use a small number).
      ListenAddress [System.Net.IPAddress] - interface to bind (default Any; tests pass Loopback).
      MaxWaitSeconds [double] - stop after this many seconds (0 = no limit; tests use a guard).
      ReadySignal [System.Threading.ManualResetEventSlim or null] - set once the listener is bound (test hook).
    Outputs:
      Console lines (pipeline strings, streamed as they happen): the header, the address to open,
      and one line per page load.
    Units:
      Port number; ages and wait limits in seconds (s).
    #>
    param(
        [int]$Port = 8642,
        [switch]$Offline,
        [string]$Version = '--',
        [scriptblock]$SntpReader = $null,
        [int]$MaxRequests = 0,
        [System.Net.IPAddress]$ListenAddress = [System.Net.IPAddress]::Any,
        [double]$MaxWaitSeconds = 0,
        [System.Threading.ManualResetEventSlim]$ReadySignal = $null
    )

    $midDotGlyph = [string][char]0x00B7
    $plusMinusGlyph = [string][char]0x00B1
    $state = @{ probe = $null; reason = 'no server answered'; readAtUtc = [DateTime]::MinValue }

    $refreshProbe = {
        if ($Offline) {
            $state.probe = $null
            $state.reason = 'offline'
            return
        }
        $sntpResult = if ($null -ne $SntpReader) { & $SntpReader } else { Get-SntpReadings }
        $state.probe = Select-FractionClockPrimarySntpProbe -Probes $sntpResult.probes
        $state.reason = 'no server answered'
        $state.readAtUtc = [DateTime]::UtcNow
    }
    & $refreshProbe

    $statusProvider = {
        param($requestPath)
        $pathOnly = ([string]$requestPath).Split('?')[0]
        $readingAgeSec = ([DateTime]::UtcNow - $state.readAtUtc).TotalSeconds
        if (($pathOnly -eq '/' -or $pathOnly -eq '/index.html') -and $readingAgeSec -gt $Script:PhonePageSntpRefreshSeconds) {
            & $refreshProbe
        }
        return (Build-PhonePageLaptopStatus -Probe $state.probe -NowUtc ([DateTime]::UtcNow) -Reason $state.reason)
    }

    $listener = New-Object System.Net.Sockets.TcpListener($ListenAddress, $Port)
    $listener.Start()
    if ($null -ne $ReadySignal) { $ReadySignal.Set() }
    $servedCount = 0
    $serverStartedUtc = [DateTime]::UtcNow
    # Accepted connections that have not sent their request yet (see the accept loop below).
    $waitingClients = New-Object System.Collections.Generic.List[object]
    # WHY 10 s: long enough for a slow phone on weak Wi-Fi, short enough that spare connections do not pile up.
    $idleConnectionLimitSeconds = 10
    try {
        $triangleGlyph = [string][char]0x25B8
        Write-Output "t$triangleGlyph fraction clock $Version $midDotGlyph phone page"
        Write-Output ''
        Write-Output 'what you are looking at: this laptop serving a page your phone can open on the same Wi-Fi'
        Write-Output ''
        $lanAddresses = @(Get-PhonePageLanAddresses)
        if ($lanAddresses.Count -eq 0) {
            Write-Output "open on your phone: -- (no network address found) $midDotGlyph port $Port"
        } else {
            foreach ($lanAddress in $lanAddresses) {
                Write-Output "open on your phone: http://$($lanAddress):$Port"
            }
        }
        $startStatus = Build-PhonePageLaptopStatus -Probe $state.probe -NowUtc ([DateTime]::UtcNow) -Reason $state.reason
        if ($null -eq $startStatus.laptopFastMs) {
            Write-Output "laptop vs UTC: -- ($($startStatus.reason)); the phone will see laptop vs phone only"
        } else {
            Write-Output "laptop vs UTC: $(Format-PhonePageOffsetText -FastMs $startStatus.laptopFastMs -UncMs $startStatus.laptopUncMs) via $($startStatus.source)"
        }
        Write-Output ''
        Write-Output 'same Wi-Fi only. Windows may ask to allow this app: allow it on private networks only.'
        Write-Output 'q stop'

        while ($true) {
            if ($MaxRequests -gt 0 -and $servedCount -ge $MaxRequests) { break }
            if ($MaxWaitSeconds -gt 0 -and ([DateTime]::UtcNow - $serverStartedUtc).TotalSeconds -ge $MaxWaitSeconds) { break }
            # Accept every waiting connection without reading it yet. WHY: phone browsers
            # (Safari, Chrome) open spare connections ahead of time and may never send on them;
            # a blocking read on such a socket used to stall the page and then stop the server.
            while ($listener.Pending()) {
                $waitingClients.Add([pscustomobject]@{ client = $listener.AcceptTcpClient(); acceptedUtc = [DateTime]::UtcNow })
            }
            $servedThisPass = $false
            foreach ($waitingEntry in $waitingClients.ToArray()) {
                $waitingSeconds = ([DateTime]::UtcNow - $waitingEntry.acceptedUtc).TotalSeconds
                $bytesWaiting = 0
                try { $bytesWaiting = $waitingEntry.client.Available } catch { $bytesWaiting = -1 }
                if ($bytesWaiting -gt 0) {
                    [void]$waitingClients.Remove($waitingEntry)
                    try {
                        $serveResult = Invoke-PhonePageServeClient -TcpClient $waitingEntry.client -LaptopStatusProvider $statusProvider -Version $Version
                        $servedCount++
                        $servedThisPass = $true
                        if ($serveResult.path.Split('?')[0] -ne '/now') {
                            Write-Output ("{0} {1} {2}" -f [DateTime]::UtcNow.ToString('HH:mm:ss'), $serveResult.status, $serveResult.path)
                        }
                        if ($MaxRequests -gt 0 -and $servedCount -ge $MaxRequests) { break }
                    } catch {
                        # One broken connection never stops the server; the phone simply retries.
                        Write-Output ("{0} -- connection dropped ({1})" -f [DateTime]::UtcNow.ToString('HH:mm:ss'), $_.Exception.GetType().Name)
                    }
                } elseif ($bytesWaiting -lt 0 -or $waitingSeconds -ge $idleConnectionLimitSeconds) {
                    # Spare connection that never sent a request: close it quietly.
                    [void]$waitingClients.Remove($waitingEntry)
                    try { $waitingEntry.client.Close() } catch { }
                }
            }
            if ($servedThisPass) { continue }
            # Poll at a human pace; stop on q when a real console is attached.
            $keyWaiting = $false
            try { $keyWaiting = (-not [Console]::IsInputRedirected) -and [Console]::KeyAvailable } catch { $keyWaiting = $false }
            if ($keyWaiting) {
                $pressedKey = [Console]::ReadKey($true)
                if ($pressedKey.KeyChar -eq 'q' -or $pressedKey.Key -eq [ConsoleKey]::Escape) { break }
            }
            Start-Sleep -Milliseconds 15
        }
    } finally {
        foreach ($waitingEntry in $waitingClients) { try { $waitingEntry.client.Close() } catch { } }
        $listener.Stop()
    }
}
