<#
Script: 02-since-breakfast/Prints.ps1
What it does:
  Builds the two printed pages of chapter 2, each as ONE self-contained HTML file sized for A4
  portrait, to be printed from a browser:
    1. the daily fridge chart  - one small panel per sensor, same time axis 00:00 to 24:00, each
       panel with its own marked temperature scale, a vertical line at breakfast, and the
       breakfast-to-last-reading change with its measured bound as text. Outside sensors last.
    2. the weekly almanac      - per sensor per day: lowest and highest with the recorded times,
       the daily range, the inside-minus-outside difference at 08:15 (only when both readings
       exist), and a small 7-day strip per sensor.
  Everything is inline SVG and inline CSS: no scripts, no external fonts, no requests of any kind.
  Every function here is pure (readings in, text out) except Save-PrintHtml and the two
  sample helpers at the end of the file.
Print dialect (declared):
  The terminal brand (soot background, ember, plum, verdigris) is inverted for paper: near-white
  paper (#FBF9F6), soot ink (#0E0B0A), ash/dim (#8A7C73 / #5C4A42) for ticks and secondary text,
  ember (#D0623F) as the ONE accent (breakfast marker, 08:15 ticks, nothing else), and verdigris
  (#5FA48F) for measured bands only (the repeatability band around the breakfast reading, the
  daily low-to-high bars). Corner ticks, never full boxes. Lines are 'key ..... value' ledgers
  (CSS dot leaders, so they fit whatever width the paper gives). Lowercase calm voice, no emoji.
Honesty rules kept on paper:
  - A line is drawn only through real readings. A gap (a missing value, or two readings more
    than 15 minutes apart) breaks the line. No smoothing, no interpolation, no splines.
  - Absolute values from the replay have no stated accuracy; they are shown as recorded, each
    marked with its label (S) and 'plus-minus --', the reason stated once per panel, and the page
    says: 'absolute accuracy not stated by source; changes carry a measured bound'. In the
    almanac the marker sits in the row name of the lowest and highest rows (cells stay short).
  - A change is last reading of the day minus the breakfast reading, on the same sensor, with
    the bound measured from that sensor (Breakfast.ps1). The sentence is Build-BreakfastAnswer's
    own: the bound is rounded UP at its own decimals and the change is called colder or warmer
    only when it, rounded at those decimals, is larger than that bound; otherwise 'no change
    larger than'. The verdigris band uses the same rounded-up bound.
  - The footer prints the version read from 02-since-breakfast/VERSION unless the caller passes one.
  - Replay pages start with 'REPLAY . a low-energy house in Belgium, <date> . not this house'
    and carry the source attribution in the footer.
  - The tool reports temperatures only: no notes about people, cooking or doors.
Inputs:
  House readings (HouseReading.ps1 shape), a day or week label, the breakfast time 'HH:mm', a
  hashtable 'room|sensor' -> @{ bound_c = <double or $null>; reason = <text> } of measured
  repeatability (keyed by room AND sensor, so two sensors in one room never share a bound),
  the version text, and optionally a hashtable of sun times.
Outputs:
  HTML text (ASCII only: every non-ASCII glyph is written as a numeric character entity) and,
  from Save-PrintHtml, a UTF-8 file without a byte-order mark.
Units:
  Degrees Celsius (C). A change of 1 C equals a change of 1 K, so bounds are in kelvin-sized
  degrees. Times are the readings' own local wall-clock times (replay: recorded local time,
  no time zone stated by the source). Page size 210 mm x 297 mm.
Compatibility:
  Strictly 7-bit ASCII source; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

# Dot-source the reading shape, the breakfast answer and the replay source when the caller has
# not. Nested dot-sourcing at script scope puts their functions in the caller's scope.
$printsChapterDir = (Resolve-Path -LiteralPath $PSScriptRoot).Path
if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    . (Join-Path $printsChapterDir 'HouseReading.ps1')
}
if (-not (Get-Command Build-BreakfastAnswer -ErrorAction SilentlyContinue)) {
    . (Join-Path $printsChapterDir 'Breakfast.ps1')
}
if (-not (Get-Command Read-ReplaySource -ErrorAction SilentlyContinue)) {
    . (Join-Path (Join-Path $printsChapterDir 'sources') 'ReplaySource.ps1')
}

# Two readings further apart than this are never joined by a line (same limit Breakfast.ps1 uses
# for successive differences, so one gap rule runs through the chapter).
$Script:PrintGapMinutes = 15

# The almanac compares inside and outside at this clock time (task statement), within the same
# 10-minute window as the breakfast reading (Breakfast.ps1).
$Script:PrintDifferenceTime = '08:15'

$Script:PrintAccuracyLine = 'absolute accuracy not stated by source; changes carry a measured bound'
$Script:PrintInvariant = [System.Globalization.CultureInfo]::InvariantCulture
$Script:PrintVersionPath = Join-Path $printsChapterDir 'VERSION'

# Print palette (see the dialect comment above). Hex text only; the numbers are the brand's RGB.
$Script:PrintInk = @{
    paper     = '#FBF9F6'
    soot      = '#0E0B0A'
    dim       = '#5C4A42'
    ash       = '#8A7C73'
    ember     = '#D0623F'
    verdigris = '#5FA48F'
}

# ----------------------------------------------------------------------------------------------
# small text helpers
# ----------------------------------------------------------------------------------------------

function ConvertTo-PrintHtmlText {
    <#
    What it does:
      Escapes text for HTML and writes every non-ASCII character (degree sign, plus-minus,
      middle dot) as a numeric character entity, so the page is pure ASCII on disk and in memory.
    Inputs:
      Text [string].
    Outputs:
      [string] ASCII-only, safe inside element text and quoted attributes.
    #>
    param([AllowEmptyString()][AllowNull()][string]$Text = '')
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    $builder = New-Object System.Text.StringBuilder
    for ($charIndex = 0; $charIndex -lt $Text.Length; $charIndex++) {
        $oneChar = $Text[$charIndex]
        $charCode = [int]$oneChar
        if ($oneChar -eq '&') { [void]$builder.Append('&amp;') }
        elseif ($oneChar -eq '<') { [void]$builder.Append('&lt;') }
        elseif ($oneChar -eq '>') { [void]$builder.Append('&gt;') }
        elseif ($oneChar -eq '"') { [void]$builder.Append('&quot;') }
        elseif ($charCode -ge 32 -and $charCode -le 126) { [void]$builder.Append($oneChar) }
        elseif ([char]::IsHighSurrogate($oneChar) -and ($charIndex + 1) -lt $Text.Length -and [char]::IsLowSurrogate($Text[$charIndex + 1])) {
            # A surrogate pair is one code point; entities must name the whole code point.
            [void]$builder.Append('&#' + [char]::ConvertToUtf32($oneChar, $Text[$charIndex + 1]) + ';')
            $charIndex++
        }
        else { [void]$builder.Append('&#' + $charCode + ';') }
    }
    return $builder.ToString()
}

function Format-PrintNumber {
    <#
    What it does:
      Formats a number with fixed decimals using the invariant culture. NaN, infinity and $null
      become '--', so such text can never reach a page. Negative zero prints as zero.
    Inputs:
      Value [double or null], Decimals [int].
    Outputs:
      [string]
    #>
    param($Value, [int]$Decimals = 1)
    if ($null -eq $Value) { return '--' }
    $numberValue = [double]$Value
    if ([double]::IsNaN($numberValue) -or [double]::IsInfinity($numberValue)) { return '--' }
    $roundedValue = [Math]::Round($numberValue, $Decimals, [System.MidpointRounding]::AwayFromZero)
    if ($roundedValue -eq 0) { $roundedValue = 0.0 }
    return $roundedValue.ToString('F' + $Decimals, $Script:PrintInvariant)
}

function Get-PrintVersionText {
    <#
    What it does:
      Reads the chapter's one VERSION file (first line, trimmed). A missing or empty file gives
      '--' with the reason, never an invented version.
    Inputs:
      none.
    Outputs:
      [string]
    #>
    if (-not (Test-Path -LiteralPath $Script:PrintVersionPath)) { return '-- (VERSION file missing)' }
    $versionLines = @(Get-Content -LiteralPath $Script:PrintVersionPath -ErrorAction SilentlyContinue)
    if ($versionLines.Count -eq 0 -or [string]::IsNullOrWhiteSpace([string]$versionLines[0])) { return '-- (VERSION file empty)' }
    return ([string]$versionLines[0]).Trim()
}

function Get-PrintAbsoluteText {
    <#
    What it does:
      One absolute value as printed: 'value C <plus-minus> bound', where the bound is the stated
      one (rounded up at its own decimals) or '--' when the source states none.
    Inputs:
      Point {celsius, reading}.
    Outputs:
      [string] the plus-minus is a real character; ConvertTo-PrintHtmlText escapes it later.
    #>
    param([Parameter(Mandatory = $true)]$Point)
    $plusMinusText = [string][char]0x00B1
    $boundText = '--'
    if ($null -ne $Point.reading -and $null -ne $Point.reading.uncertainty_c) { $boundText = Format-TangoBound -Bound ([double]$Point.reading.uncertainty_c) }
    return ((Format-PrintNumber $Point.celsius 1) + ' C ' + $plusMinusText + ' ' + $boundText)
}

function Format-PrintClock {
    <# Returns 'HH:mm' for a DateTime, or '--' for $null. #>
    param($Time)
    if ($null -eq $Time) { return '--' }
    return ([DateTime]$Time).ToString('HH:mm', $Script:PrintInvariant)
}

function Format-PrintDateText {
    <# Returns 'yyyy-MM-dd' for a DateTime. #>
    param([Parameter(Mandatory = $true)][DateTime]$Date)
    return $Date.ToString('yyyy-MM-dd', $Script:PrintInvariant)
}

function New-PrintLedgerHtml {
    <#
    What it does:
      One 'key ..... value' line. The dot leader is drawn by CSS between the two texts, so it is
      exactly as long as the paper allows, never wider.
    Inputs:
      Key [string], Value [string] (plain text, escaped here), Class [string] optional.
    Outputs:
      [string] one HTML line.
    #>
    param([string]$Key, [string]$Value, [string]$Class = '')
    $classText = 'kv'
    if ($Class) { $classText = 'kv ' + $Class }
    return ('<div class="' + $classText + '"><span class="k">' + (ConvertTo-PrintHtmlText $Key) + '</span><i></i><span class="v">' + (ConvertTo-PrintHtmlText $Value) + '</span></div>')
}

function Get-PrintScale {
    <#
    What it does:
      Picks a marked temperature scale for one panel: a round step, a low and a high that
      contain the data, and at most five intervals. Each panel has its own scale; the scale is
      printed on the panel, so nothing is hidden.
    Inputs:
      Min [double], Max [double] of the plotted values.
    Outputs:
      Ordered hashtable {low, high, step, decimals}.
    #>
    param([Parameter(Mandatory = $true)][double]$Min, [Parameter(Mandatory = $true)][double]$Max)
    $stepChoices = @(0.1, 0.2, 0.5, 1.0, 2.0, 5.0, 10.0, 20.0, 50.0)
    $chosenStep = 50.0
    $lowValue = 0.0
    $highValue = 0.0
    foreach ($stepValue in $stepChoices) {
        # The small epsilon keeps a value that sits exactly on a step on that step.
        $candidateLow = [Math]::Floor(($Min / $stepValue) + 1e-9) * $stepValue
        $candidateHigh = [Math]::Ceiling(($Max / $stepValue) - 1e-9) * $stepValue
        if ($candidateHigh -le $candidateLow) { $candidateHigh = $candidateLow + $stepValue }
        $intervalCount = [Math]::Round(($candidateHigh - $candidateLow) / $stepValue)
        if ($intervalCount -le 5) {
            $chosenStep = $stepValue
            $lowValue = $candidateLow
            $highValue = $candidateHigh
            break
        }
    }
    if ($highValue -le $lowValue) {
        $chosenStep = 50.0
        $lowValue = [Math]::Floor($Min / 50.0) * 50.0
        $highValue = $lowValue + 50.0
    }
    # At least two intervals, so a flat series is not drawn on a one-step axis that fills the panel.
    if ([Math]::Round(($highValue - $lowValue) / $chosenStep) -lt 2) { $highValue = $highValue + $chosenStep }
    $decimalPlaces = 0
    if ($chosenStep -lt 1.0) { $decimalPlaces = 1 }
    return [ordered]@{ low = $lowValue; high = $highValue; step = $chosenStep; decimals = $decimalPlaces }
}

# ----------------------------------------------------------------------------------------------
# readings -> groups of points
# ----------------------------------------------------------------------------------------------

function ConvertTo-PrintGroups {
    <#
    What it does:
      Groups readings by sensor (room, sensor id and quantity), each with its points sorted by
      local time. A reading with no value stays in the list as a point with celsius $null; it
      marks a gap and is never drawn. Groups that measure outside air come last.
    Inputs:
      Readings [object[]] - house readings.
    Outputs:
      [object[]] ordered hashtables {key, room, sensor, quantity, outside, kind, unbounded,
      points} where each point is {time, celsius, reading}.
    #>
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings)
    $groupTable = [ordered]@{}
    foreach ($reading in $Readings) {
        if ($null -eq $reading) { continue }
        $groupKey = [string]$reading.room + '|' + [string]$reading.sensor + '|' + [string]$reading.quantity
        if (-not $groupTable.Contains($groupKey)) {
            $groupTable[$groupKey] = [ordered]@{
                key       = $groupKey
                room      = [string]$reading.room
                sensor    = [string]$reading.sensor
                quantity  = [string]$reading.quantity
                outside   = ([string]$reading.quantity -eq 'outside air')
                kind      = [string]$reading.kind
                unbounded = $false
                points    = New-Object System.Collections.Generic.List[object]
            }
        }
        $groupItem = $groupTable[$groupKey]
        $localTime = Get-HouseReadingLocalTime -Reading $reading
        if ($null -eq $localTime) { continue }
        $celsiusValue = $null
        if ($null -ne $reading.celsius) {
            $parsedValue = [double]$reading.celsius
            if (-not [double]::IsNaN($parsedValue) -and -not [double]::IsInfinity($parsedValue)) { $celsiusValue = $parsedValue }
            # A value with no stated bound is what makes the page print its accuracy sentence.
            if ($null -eq $reading.uncertainty_c) { $groupItem.unbounded = $true }
        }
        $groupItem.points.Add([ordered]@{ time = $localTime; celsius = $celsiusValue; reading = $reading })
    }
    $insideList = New-Object System.Collections.Generic.List[object]
    $outsideList = New-Object System.Collections.Generic.List[object]
    foreach ($groupKey in $groupTable.Keys) {
        $groupItem = $groupTable[$groupKey]
        # Sources return rows in time order; sort only when something is out of order.
        $needsSort = $false
        for ($pointIndex = 1; $pointIndex -lt $groupItem.points.Count; $pointIndex++) {
            if ($groupItem.points[$pointIndex].time -lt $groupItem.points[$pointIndex - 1].time) { $needsSort = $true; break }
        }
        if ($needsSort) {
            $sortedPoints = @($groupItem.points.ToArray() | Sort-Object { $_.time })
            $groupItem.points = New-Object System.Collections.Generic.List[object]
            foreach ($sortedPoint in $sortedPoints) { $groupItem.points.Add($sortedPoint) }
        }
        if ($groupItem.outside) { $outsideList.Add($groupItem) } else { $insideList.Add($groupItem) }
    }
    return @($insideList.ToArray() + $outsideList.ToArray())
}

function Get-PrintSegments {
    <#
    What it does:
      Splits points into runs that may be joined by a line. A run ends at a point with no value
      and at any step longer than 15 minutes. Nothing is bridged.
    Inputs:
      Points [object[]] of {time, celsius}.
    Outputs:
      The run list as ONE object (a List of Lists), so a single run is not unrolled.
    #>
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Points)
    $segmentList = New-Object System.Collections.Generic.List[object]
    $currentRun = New-Object System.Collections.Generic.List[object]
    $previousPoint = $null
    foreach ($point in $Points) {
        if ($null -eq $point.celsius) {
            if ($currentRun.Count -gt 0) { $segmentList.Add($currentRun); $currentRun = New-Object System.Collections.Generic.List[object] }
            $previousPoint = $null
            continue
        }
        if ($null -ne $previousPoint -and ($point.time - $previousPoint.time).TotalMinutes -gt $Script:PrintGapMinutes) {
            if ($currentRun.Count -gt 0) { $segmentList.Add($currentRun); $currentRun = New-Object System.Collections.Generic.List[object] }
        }
        $currentRun.Add($point)
        $previousPoint = $point
    }
    if ($currentRun.Count -gt 0) { $segmentList.Add($currentRun) }
    return , $segmentList
}

function ConvertTo-PrintRepeatability {
    <#
    What it does:
      Looks up one sensor's measured repeatability in the caller's hashtable (key 'room|sensor')
      and returns the shape Build-BreakfastAnswer expects. A missing or unusable bound stays
      unknown with its reason. There is no fallback to a bare room key: another sensor's bound
      is never lent to this one.
    Inputs:
      Repeatability [hashtable 'room|sensor' -> {bound_c, reason, inputs}] or $null, Room, Sensor.
    Outputs:
      Ordered hashtable {bound_c, reason, inputs, differences, sigma_c, label}.
    #>
    param($Repeatability, [Parameter(Mandatory = $true)][string]$Room, [string]$Sensor = '')
    $result = [ordered]@{
        bound_c     = $null
        reason      = 'no measured bound passed for this sensor'
        inputs      = @()
        differences = 0
        sigma_c     = $null
        label       = 'C'
    }
    if ($null -eq $Repeatability) { return $result }
    $entry = $Repeatability[($Room + '|' + $Sensor)]
    if ($null -eq $entry) { return $result }
    $boundValue = $null
    if ($null -ne $entry.bound_c) { $boundValue = [double]$entry.bound_c }
    if ($null -ne $boundValue -and ([double]::IsNaN($boundValue) -or [double]::IsInfinity($boundValue) -or $boundValue -le 0.0)) { $boundValue = $null }
    if ($null -ne $boundValue) {
        $result.bound_c = $boundValue
        $result.reason = ''
        if ($null -ne $entry.inputs) { $result.inputs = @($entry.inputs) }
    } elseif ($entry.reason) {
        $result.reason = [string]$entry.reason
    }
    return $result
}

# ----------------------------------------------------------------------------------------------
# shared page pieces
# ----------------------------------------------------------------------------------------------

function Get-PrintStyleHtml {
    <#
    What it does:
      The one inline stylesheet both pages use: A4 portrait, print dialect inks, system monospace
      fonts only (no web fonts, no imports, no url()).
    Inputs:
      none.
    Outputs:
      [string] a <style> element.
    #>
    $ink = $Script:PrintInk
    $lines = @(
        '<style>',
        '@page { size: A4 portrait; margin: 0; }',
        'html, body { margin: 0; padding: 0; background: ' + $ink.paper + '; }',
        '* { -webkit-print-color-adjust: exact; print-color-adjust: exact; }',
        'body { font-family: Consolas, "Cascadia Mono", "DejaVu Sans Mono", "Liberation Mono", Menlo, monospace; color: ' + $ink.soot + '; font-size: 7.4pt; line-height: 1.35; }',
        '.page { width: 210mm; height: 296mm; box-sizing: border-box; padding: 9mm 12mm 8mm 12mm; display: flex; flex-direction: column; }',
        '.replay { margin: 0 0 1.6mm 0; font-weight: bold; font-size: 7.6pt; letter-spacing: 0.02em; color: ' + $ink.soot + '; border-bottom: 0.35mm solid ' + $ink.ember + '; padding-bottom: 1mm; }',
        'h1 { margin: 0 0 1.2mm 0; font-size: 15pt; font-weight: bold; letter-spacing: 0.01em; }',
        '.what, .note { margin: 0 0 0.8mm 0; color: ' + $ink.dim + '; }',
        '.kv { display: flex; align-items: baseline; margin: 0; }',
        '.kv .k { white-space: nowrap; }',
        '.kv i { flex: 1 1 auto; min-width: 3mm; margin: 0 1.2mm; border-bottom: 0.3mm dotted ' + $ink.ash + '; transform: translateY(-0.5mm); }',
        '.kv .v { text-align: right; max-width: 78%; }',
        '.head { margin-bottom: 2.4mm; }',
        '.grid { display: grid; grid-template-columns: 1fr 1fr; column-gap: 4mm; row-gap: 2mm; }',
        '.grid svg { display: block; width: 100%; height: auto; }',
        '.foot { margin-top: auto; padding-top: 2mm; border-top: 0.3mm solid ' + $ink.ash + '; font-size: 6.6pt; color: ' + $ink.dim + '; }',
        '.room { position: relative; padding: 1.2mm 0 1mm 2mm; margin-bottom: 0.9mm; page-break-inside: avoid; }',
        '.room:before, .room:after { content: ""; position: absolute; width: 2.6mm; height: 2.6mm; }',
        '.room:before { left: 0; top: 0; border-left: 0.3mm solid ' + $ink.soot + '; border-top: 0.3mm solid ' + $ink.soot + '; }',
        '.room:after { right: 0; bottom: 0; border-right: 0.3mm solid ' + $ink.soot + '; border-bottom: 0.3mm solid ' + $ink.soot + '; }',
        '.rh { font-size: 8pt; }',
        '.rh span { color: ' + $ink.dim + '; }',
        '.page > * { flex-shrink: 0; }',
        '.rb { display: flex; align-items: flex-start; gap: 3mm; }',
        '.lc { flex: 0 0 42mm; width: 42mm; }',
        '.lc .rh { margin-bottom: 0.3mm; line-height: 1.25; }',
        '.lc .rh b { display: block; font-size: 8pt; }',
        '.lc .rh span { display: block; font-size: 6.2pt; }',
        '.lc svg { width: 42mm; height: auto; display: block; }',
        'table.al { table-layout: fixed; width: 136.5mm; border-collapse: collapse; font-size: 6.2pt; }',
        'table.al th, table.al td { padding: 0; height: 2.7mm; text-align: right; white-space: nowrap; overflow: hidden; }',
        'table.al th { color: ' + $ink.dim + '; font-weight: normal; border-bottom: 0.2mm solid ' + $ink.ash + '; }',
        'table.al td.k, table.al th.k { text-align: left; width: 21mm; color: ' + $ink.dim + '; }',
        'table.al td.accent { color: ' + $ink.soot + '; }',
        '</style>'
    )
    return ($lines -join "`n")
}

function Get-PrintReplayDateText {
    <# The date text the REPLAY line carries: one date, or 'first to last'. #>
    param([DateTime]$FirstDate, [DateTime]$LastDate)
    if ($FirstDate.Date -eq $LastDate.Date) { return (Format-PrintDateText -Date $FirstDate) }
    return ((Format-PrintDateText -Date $FirstDate) + ' to ' + (Format-PrintDateText -Date $LastDate))
}

function Get-PrintFooterHtml {
    <#
    What it does:
      The footer ledger shared by both pages: version, labels, time rule, and for replay pages
      the source attribution.
    Inputs:
      Version [string] (empty means read VERSION), IsReplay [bool], ExtraLines [string[]]
      already-built ledger lines.
    Outputs:
      [string] a <div class="foot"> block.
    #>
    param([string]$Version, [bool]$IsReplay, [string[]]$ExtraLines = @())
    $versionText = $Version
    if ([string]::IsNullOrWhiteSpace($versionText)) { $versionText = Get-PrintVersionText }
    $footLines = New-Object System.Collections.Generic.List[string]
    $footLines.Add('<div class="foot">')
    foreach ($extraLine in $ExtraLines) { $footLines.Add($extraLine) }
    $footLines.Add((New-PrintLedgerHtml -Key 'labels' -Value 'S stated by the source (absolute values), C computed here (changes, ranges, bounds)'))
    $footLines.Add((New-PrintLedgerHtml -Key 'times' -Value 'recorded local time of each reading; no time zone is stated by the source'))
    if ($IsReplay) {
        $footLines.Add((New-PrintLedgerHtml -Key 'source' -Value 'UCI appliances energy prediction, Candanedo, Feldheim, Deramaix 2017, CC BY 4.0, DOI 10.24432/C5VC8G'))
        $footLines.Add((New-PrintLedgerHtml -Key 'house' -Value 'a low-energy house in Belgium, recorded in 2016; not this house'))
    }
    $footLines.Add((New-PrintLedgerHtml -Key 'printed by' -Value ('hummer since breakfast ' + $versionText)))
    $footLines.Add('</div>')
    return ($footLines -join "`n")
}

function Get-PrintBreakfastTarget {
    <# Parses 'HH:mm' to a time-of-day DateTime, or $null when empty or malformed. #>
    param([string]$BreakfastTime = '')
    if ([string]::IsNullOrWhiteSpace($BreakfastTime)) { return $null }
    $parsedTime = [DateTime]::MinValue
    if (-not [DateTime]::TryParseExact($BreakfastTime, 'HH:mm', $Script:PrintInvariant, [System.Globalization.DateTimeStyles]::None, [ref]$parsedTime)) { return $null }
    return $parsedTime
}

function Get-PrintWeekdayText {
    <# Lowercase three-letter weekday from a DateTime, in the invariant culture. #>
    param([DateTime]$Date)
    return $Date.ToString('ddd', $Script:PrintInvariant).ToLowerInvariant()
}

# ----------------------------------------------------------------------------------------------
# daily fridge chart
# ----------------------------------------------------------------------------------------------

function Build-FridgePanelSvg {
    <#
    What it does:
      Draws one sensor's panel: title, own scale, 6-hourly time ticks, breakfast line, the
      measured band around the breakfast reading, the trace (one polyline per unbroken run),
      markers at breakfast and the last reading, and three lines of text.
    Inputs:
      Group [hashtable] from ConvertTo-PrintGroups (points of ONE day), DayStart [DateTime],
      BreakfastTime [string], Repeatability [hashtable].
    Outputs:
      [string] an <svg> element (viewBox 360 x 164, about 91 mm wide on the page).
    #>
    param(
        [Parameter(Mandatory = $true)]$Group,
        [Parameter(Mandatory = $true)][DateTime]$DayStart,
        [string]$BreakfastTime = '',
        $Repeatability = $null
    )
    $ink = $Script:PrintInk
    $plotLeft = 36.0
    $plotRight = 350.0
    $plotTop = 30.0
    $plotBottom = 106.0
    $plotWidth = $plotRight - $plotLeft
    $plotHeight = $plotBottom - $plotTop
    $points = @($Group.points.ToArray())
    $valuePoints = @($points | Where-Object { $null -ne $_.celsius })
    $svg = New-Object System.Text.StringBuilder
    [void]$svg.AppendLine('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 360 174" width="360" height="174"font-family="Consolas, Cascadia Mono, DejaVu Sans Mono, Liberation Mono, monospace">')

    # Corner ticks, not a full box (brand: corner ticks).
    $cornerPath = 'M2,10 V2 H10 M350,2 H358 V10 M358,154 V162 H350 M10,162 H2 V154'
    [void]$svg.AppendLine('<path d="' + $cornerPath + '" fill="none" stroke="' + $ink.soot + '" stroke-width="0.9"/>')

    # Title: outside sensors are labelled outside, and every sensor says what it measures.
    $titleText = $Group.room
    if ($Group.outside -and -not $Group.room.StartsWith('outside')) { $titleText = 'outside: ' + $Group.room }
    $subtitleText = $Group.quantity + ' . ' + $Group.sensor
    [void]$svg.AppendLine('<text x="9" y="18" font-size="12" font-weight="bold" fill="' + $ink.soot + '">' + (ConvertTo-PrintHtmlText $titleText) + '</text>')
    [void]$svg.AppendLine('<text x="351" y="18" font-size="9" text-anchor="end" fill="' + $ink.dim + '">' + (ConvertTo-PrintHtmlText $subtitleText) + '</text>')

    # Own scale from this panel's values; with no values the panel says so and draws no axis.
    $scale = $null
    if ($valuePoints.Count -gt 0) {
        $minValue = [double]::MaxValue
        $maxValue = [double]::MinValue
        foreach ($valuePoint in $valuePoints) {
            if ($valuePoint.celsius -lt $minValue) { $minValue = $valuePoint.celsius }
            if ($valuePoint.celsius -gt $maxValue) { $maxValue = $valuePoint.celsius }
        }
        $scale = Get-PrintScale -Min $minValue -Max $maxValue
    }

    # Time axis: 00:00 to 24:00 for every panel, so panels compare by eye.
    for ($hourMark = 0; $hourMark -le 24; $hourMark += 6) {
        $tickX = $plotLeft + ($plotWidth * $hourMark / 24.0)
        $tickXText = Format-PrintNumber -Value $tickX -Decimals 2
        [void]$svg.AppendLine('<line x1="' + $tickXText + '" y1="' + (Format-PrintNumber $plotTop 2) + '" x2="' + $tickXText + '" y2="' + (Format-PrintNumber $plotBottom 2) + '" stroke="' + $ink.ash + '" stroke-width="0.4" stroke-dasharray="1.5 2.5"/>')
        $hourLabel = ('{0:00}' -f $hourMark)
        $labelAnchor = 'middle'
        if ($hourMark -eq 0) { $labelAnchor = 'start' }
        if ($hourMark -eq 24) { $labelAnchor = 'end' }
        [void]$svg.AppendLine('<text x="' + $tickXText + '" y="117" font-size="8.5" text-anchor="' + $labelAnchor + '" fill="' + $ink.dim + '">' + $hourLabel + ':00</text>')
    }
    [void]$svg.AppendLine('<line x1="' + (Format-PrintNumber $plotLeft 2) + '" y1="' + (Format-PrintNumber $plotBottom 2) + '" x2="' + (Format-PrintNumber $plotRight 2) + '" y2="' + (Format-PrintNumber $plotBottom 2) + '" stroke="' + $ink.soot + '" stroke-width="0.8"/>')

    $scaleText = 'no readings this day'
    if ($null -ne $scale) {
        [void]$svg.AppendLine('<text x="33" y="26" font-size="7.5" text-anchor="end" fill="' + $ink.dim + '">&#176;C</text>')
        $tickCount = [int][Math]::Round(($scale.high - $scale.low) / $scale.step)
        for ($tickIndex = 0; $tickIndex -le $tickCount; $tickIndex++) {
            $tickValue = $scale.low + ($tickIndex * $scale.step)
            $tickY = $plotBottom - (($tickValue - $scale.low) / ($scale.high - $scale.low) * $plotHeight)
            [void]$svg.AppendLine('<line x1="' + (Format-PrintNumber $plotLeft 2) + '" y1="' + (Format-PrintNumber $tickY 2) + '" x2="' + (Format-PrintNumber $plotRight 2) + '" y2="' + (Format-PrintNumber $tickY 2) + '" stroke="' + $ink.ash + '" stroke-width="0.4" stroke-dasharray="1.5 2.5"/>')
            [void]$svg.AppendLine('<text x="33" y="' + (Format-PrintNumber ($tickY + 3) 2) + '" font-size="8.5" text-anchor="end" fill="' + $ink.dim + '">' + (Format-PrintNumber $tickValue $scale.decimals) + '</text>')
        }
        $scaleText = 'own scale ' + (Format-PrintNumber $scale.low $scale.decimals) + ' to ' + (Format-PrintNumber $scale.high $scale.decimals) + ' C'
    }

    # Breakfast reading, the answer, and the bound for this room.
    $breakfastTarget = Get-PrintBreakfastTarget -BreakfastTime $BreakfastTime
    $answerText = '-- (breakfast time not set)'
    $recordedText = '--'
    $breakfastPoint = $null
    $lastPoint = $null
    if ($valuePoints.Count -gt 0) { $lastPoint = $valuePoints[$valuePoints.Count - 1] }
    $repeatabilityEntry = ConvertTo-PrintRepeatability -Repeatability $Repeatability -Room $Group.room -Sensor $Group.sensor
    $roundedBound = $null
    if ($null -ne $repeatabilityEntry.bound_c) { $roundedBound = Get-TangoBoundRoundedUp -Bound ([double]$repeatabilityEntry.bound_c) }
    $absoluteReasonText = ''
    if ($null -ne $breakfastTarget) {
        $breakfastInstant = $DayStart.AddHours($breakfastTarget.Hour).AddMinutes($breakfastTarget.Minute)
        $breakfastFind = Find-BreakfastPoint -Series $valuePoints -TargetLocal $breakfastInstant
        $breakfastPoint = $breakfastFind.point
        if ($null -eq $lastPoint) {
            $answerText = '-- (no readings this day)'
        } elseif ($lastPoint.time -lt $breakfastInstant) {
            $answerText = '-- (no reading after breakfast)'
        } else {
            $answer = Build-BreakfastAnswer -Room $Group.room -Readings @($Group.points.ToArray() | ForEach-Object { $_.reading }) -NowLocal $lastPoint.time -BreakfastTime $BreakfastTime -Repeatability $repeatabilityEntry
            $answerText = $answer.text
        }
        if ($null -ne $breakfastPoint -and $null -ne $lastPoint) {
            $absoluteLabel = [string]$lastPoint.reading.label
            if ([string]::IsNullOrWhiteSpace($absoluteLabel)) { $absoluteLabel = 'S' }
            $recordedText = $absoluteLabel + ' breakfast ' + (Format-PrintClock $breakfastPoint.time) + ' ' + (Get-PrintAbsoluteText -Point $breakfastPoint) + ' . last ' + (Format-PrintClock $lastPoint.time) + ' ' + (Get-PrintAbsoluteText -Point $lastPoint)
            # The reason a bound is missing is stated once for the panel, not once per value.
            foreach ($shownPoint in @($breakfastPoint, $lastPoint)) {
                if ($null -eq $shownPoint.reading.uncertainty_c -and -not $absoluteReasonText) {
                    $missingReason = ([string]$shownPoint.reading.uncertainty_reason).Trim()
                    if (-not $missingReason) { $missingReason = 'no bound stated' }
                    $absoluteReasonText = 'absolute ' + [string][char]0x00B1 + ' -- (' + $missingReason + ')'
                }
            }
        } elseif ($null -eq $breakfastPoint) {
            $recordedText = '-- (' + $breakfastFind.reason + ')'
        }

        # The measured band: the bound around the breakfast reading, drawn only from real numbers.
        if ($null -ne $scale -and $null -ne $breakfastPoint -and $null -ne $roundedBound) {
            # The band is the same rounded-up bound the sentence prints (Build-BreakfastAnswer).
            $bandHigh = $breakfastPoint.celsius + $roundedBound
            $bandLow = $breakfastPoint.celsius - $roundedBound
            $bandTopY = $plotBottom - (($bandHigh - $scale.low) / ($scale.high - $scale.low) * $plotHeight)
            $bandBottomY = $plotBottom - (($bandLow - $scale.low) / ($scale.high - $scale.low) * $plotHeight)
            if ($bandTopY -lt $plotTop) { $bandTopY = $plotTop }
            if ($bandBottomY -gt $plotBottom) { $bandBottomY = $plotBottom }
            $bandHeight = $bandBottomY - $bandTopY
            # A band thinner than 0.8 units would vanish in print; it is widened for sight only.
            if ($bandHeight -lt 0.8) { $bandTopY = $bandTopY - ((0.8 - $bandHeight) / 2.0); $bandHeight = 0.8 }
            [void]$svg.AppendLine('<rect class="band" x="' + (Format-PrintNumber $plotLeft 2) + '" y="' + (Format-PrintNumber $bandTopY 2) + '" width="' + (Format-PrintNumber $plotWidth 2) + '" height="' + (Format-PrintNumber $bandHeight 2) + '" fill="' + $ink.verdigris + '" fill-opacity="0.45"/>')
        }

        # The breakfast line: ember, dashed, labelled.
        $breakfastMinutes = ($breakfastInstant - $DayStart).TotalMinutes
        $breakfastX = $plotLeft + ($plotWidth * $breakfastMinutes / 1440.0)
        $breakfastXText = Format-PrintNumber $breakfastX 2
        [void]$svg.AppendLine('<line class="breakfast" x1="' + $breakfastXText + '" y1="' + (Format-PrintNumber ($plotTop - 4) 2) + '" x2="' + $breakfastXText + '" y2="' + (Format-PrintNumber $plotBottom 2) + '" stroke="' + $ink.ember + '" stroke-width="1.1" stroke-dasharray="4 2"/>')
        $labelX = $breakfastX + 3
        $labelAnchorText = 'start'
        if ($breakfastX -gt 250) { $labelX = $breakfastX - 3; $labelAnchorText = 'end' }
        [void]$svg.AppendLine('<text x="' + (Format-PrintNumber $labelX 2) + '" y="' + (Format-PrintNumber ($plotTop - 0.5) 2) + '" font-size="8.5" text-anchor="' + $labelAnchorText + '" fill="' + $ink.soot + '">breakfast ' + (Format-PrintClock $breakfastTarget) + '</text>')
    }

    # The trace: one polyline per unbroken run; a single isolated reading is a dot, not a line.
    if ($null -ne $scale) {
        $segmentList = Get-PrintSegments -Points $points
        foreach ($segment in $segmentList) {
            $coordinateList = New-Object System.Collections.Generic.List[string]
            foreach ($segmentPoint in $segment) {
                $pointMinutes = ($segmentPoint.time - $DayStart).TotalMinutes
                $pointX = $plotLeft + ($plotWidth * $pointMinutes / 1440.0)
                $pointY = $plotBottom - (($segmentPoint.celsius - $scale.low) / ($scale.high - $scale.low) * $plotHeight)
                $coordinateList.Add((Format-PrintNumber $pointX 2) + ',' + (Format-PrintNumber $pointY 2))
            }
            if ($segment.Count -ge 2) {
                [void]$svg.AppendLine('<polyline class="trace" points="' + ($coordinateList -join ' ') + '" fill="none" stroke="' + $ink.soot + '" stroke-width="1.1" stroke-linejoin="round"/>')
            } else {
                $dotParts = $coordinateList[0].Split(',')
                [void]$svg.AppendLine('<circle class="lone" cx="' + $dotParts[0] + '" cy="' + $dotParts[1] + '" r="1.3" fill="' + $ink.soot + '"/>')
            }
        }
        foreach ($markerPoint in @($breakfastPoint, $lastPoint)) {
            if ($null -eq $markerPoint) { continue }
            $markerMinutes = ($markerPoint.time - $DayStart).TotalMinutes
            $markerX = $plotLeft + ($plotWidth * $markerMinutes / 1440.0)
            $markerY = $plotBottom - (($markerPoint.celsius - $scale.low) / ($scale.high - $scale.low) * $plotHeight)
            $markerFill = $ink.soot
            if ($null -ne $breakfastPoint -and [object]::ReferenceEquals($markerPoint, $breakfastPoint)) { $markerFill = $ink.ember }
            [void]$svg.AppendLine('<circle class="marker" cx="' + (Format-PrintNumber $markerX 2) + '" cy="' + (Format-PrintNumber $markerY 2) + '" r="2.4" fill="' + $markerFill + '" stroke="' + $ink.paper + '" stroke-width="0.8"/>')
        }
    }

    # Text under the plot: recorded values, the answer with its bound, and the scale and gaps.
    $segmentCountForText = (Get-PrintSegments -Points $points).Count
    $gapCount = 0
    if ($segmentCountForText -gt 1) { $gapCount = $segmentCountForText - 1 }
    $readingCount = $valuePoints.Count
    $answerFill = $ink.soot
    [void]$svg.AppendLine('<text class="recorded" x="9" y="128" font-size="9" fill="' + $ink.dim + '">' + (ConvertTo-PrintHtmlText $recordedText) + '</text>')
    if ($absoluteReasonText) {
        [void]$svg.AppendLine('<text class="absolute-reason" x="9" y="137" font-size="7.5" fill="' + $ink.dim + '">' + (ConvertTo-PrintHtmlText $absoluteReasonText) + '</text>')
    }
    [void]$svg.AppendLine('<text class="answer" x="9" y="148" font-size="9.5" font-weight="bold" fill="' + $answerFill + '">' + (ConvertTo-PrintHtmlText $answerText) + '</text>')
    [void]$svg.AppendLine('<text x="9" y="158" font-size="8" fill="' + $ink.dim + '">' + (ConvertTo-PrintHtmlText ($scaleText + ' . ' + $readingCount + ' readings, ' + $gapCount + ' gaps')) + '</text>')
    [void]$svg.AppendLine('</svg>')
    return $svg.ToString()
}

function Build-DailyFridgeChartHtml {
    <#
    What it does:
      Builds the daily fridge chart page for one day of readings from all rooms.
    Inputs:
      Readings [object[]] - one day, all rooms (readings of other dates are ignored).
      DayLabel [string] - shown in the title, for example '2016-01-12 tuesday'.
      BreakfastTime [string 'HH:mm'] - empty means no breakfast line and '--' answers.
      Repeatability [hashtable 'room|sensor' -> {bound_c, reason}] - measured bounds per sensor.
      Version [string] - the chapter's VERSION text.
    Outputs:
      [string] a complete HTML document, ASCII only, no scripts, no requests.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        [Parameter(Mandatory = $true)][string]$DayLabel,
        [string]$BreakfastTime = '',
        $Repeatability = $null,
        [string]$Version = ''
    )
    $allGroups = ConvertTo-PrintGroups -Readings $Readings
    # The day is the local date of the earliest reading; other dates are left out, not merged.
    $earliestTime = $null
    foreach ($groupItem in $allGroups) {
        foreach ($groupPoint in $groupItem.points) {
            if ($null -eq $earliestTime -or $groupPoint.time -lt $earliestTime) { $earliestTime = $groupPoint.time }
        }
    }
    $isReplay = $false
    foreach ($groupItem in $allGroups) { if ($groupItem.kind -eq 'replay') { $isReplay = $true } }
    $anyUnbounded = $false
    foreach ($groupItem in $allGroups) { if ($groupItem.unbounded) { $anyUnbounded = $true } }

    $html = New-Object System.Text.StringBuilder
    [void]$html.AppendLine('<!DOCTYPE html>')
    [void]$html.AppendLine('<html lang="en"><head><meta charset="utf-8">')
    [void]$html.AppendLine('<title>' + (ConvertTo-PrintHtmlText ('since breakfast . ' + $DayLabel)) + '</title>')
    [void]$html.AppendLine((Get-PrintStyleHtml))
    [void]$html.AppendLine('</head>')
    [void]$html.AppendLine('<body>')
    [void]$html.AppendLine('<div class="page">')
    if ($null -eq $earliestTime) {
        # No readings at all: say so and stop; no invented axis.
        [void]$html.AppendLine('<h1>' + (ConvertTo-PrintHtmlText ('since breakfast . ' + $DayLabel)) + '</h1>')
        [void]$html.AppendLine((New-PrintLedgerHtml -Key 'readings' -Value '-- (none given)'))
        [void]$html.AppendLine((Get-PrintFooterHtml -Version $Version -IsReplay $false))
        [void]$html.AppendLine('</div></body></html>')
        return $html.ToString()
    }
    $dayStart = $earliestTime.Date
    $dayEnd = $dayStart.AddDays(1)
    $dateText = Format-PrintDateText -Date $dayStart

    [void]$html.AppendLine('<div class="head">')
    if ($isReplay) {
        [void]$html.AppendLine('<p class="replay">REPLAY . a low-energy house in Belgium, ' + $dateText + ' . not this house</p>')
    }
    [void]$html.AppendLine('<h1>' + (ConvertTo-PrintHtmlText ('since breakfast . ' + $DayLabel)) + '</h1>')
    [void]$html.AppendLine('<p class="what">what you are looking at: one panel per sensor, temperature through the day from 00:00 to 24:00. each panel has its own temperature scale, marked on its left. outside sensors come last.</p>')
    $breakfastTargetForHead = Get-PrintBreakfastTarget -BreakfastTime $BreakfastTime
    if ($null -ne $breakfastTargetForHead) {
        [void]$html.AppendLine('<p class="what">the ember dashed line is breakfast at ' + (Format-PrintClock $breakfastTargetForHead) + '. the verdigris band is the measured repeatability around the breakfast reading. a line is drawn only through readings; it breaks where they are more than ' + $Script:PrintGapMinutes + ' minutes apart.</p>')
    } else {
        [void]$html.AppendLine('<p class="what">breakfast time: -- (not set), so no breakfast line and no change is shown. a line breaks where readings are more than ' + $Script:PrintGapMinutes + ' minutes apart.</p>')
    }
    if ($anyUnbounded) {
        [void]$html.AppendLine('<p class="note">' + (ConvertTo-PrintHtmlText $Script:PrintAccuracyLine) + '.</p>')
    } else {
        [void]$html.AppendLine('<p class="note">absolute values carry the bound their source states.</p>')
    }
    [void]$html.AppendLine('</div>')

    [void]$html.AppendLine('<div class="grid">')
    foreach ($groupItem in $allGroups) {
        $dayPoints = New-Object System.Collections.Generic.List[object]
        foreach ($groupPoint in $groupItem.points) {
            if ($groupPoint.time -ge $dayStart -and $groupPoint.time -lt $dayEnd) { $dayPoints.Add($groupPoint) }
        }
        $dayGroup = [ordered]@{
            key = $groupItem.key; room = $groupItem.room; sensor = $groupItem.sensor; quantity = $groupItem.quantity
            outside = $groupItem.outside; kind = $groupItem.kind; unbounded = $groupItem.unbounded; points = $dayPoints
        }
        [void]$html.AppendLine((Build-FridgePanelSvg -Group $dayGroup -DayStart $dayStart -BreakfastTime $BreakfastTime -Repeatability $Repeatability))
    }
    [void]$html.AppendLine('</div>')
    [void]$html.AppendLine((Get-PrintFooterHtml -Version $Version -IsReplay $isReplay))
    [void]$html.AppendLine('</div>')
    [void]$html.AppendLine('</body></html>')
    return $html.ToString()
}

# ----------------------------------------------------------------------------------------------
# weekly almanac
# ----------------------------------------------------------------------------------------------

function Get-PrintDayStats {
    <#
    What it does:
      For one sensor's points of ONE day: the lowest and highest recorded value with their times
      (the first time wins a tie), the range, and the reading nearest at-or-before the
      difference time within 10 minutes.
    Inputs:
      Points [object[]] {time, celsius}, DifferenceTarget [DateTime] or $null.
    Outputs:
      Ordered hashtable {count, low, low_time, high, high_time, range, at_target} or $null when
      the day has no value.
    #>
    param([Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Points, $DifferenceTarget = $null)
    $valuePoints = @($Points | Where-Object { $null -ne $_.celsius })
    if ($valuePoints.Count -eq 0) { return $null }
    $lowPoint = $valuePoints[0]
    $highPoint = $valuePoints[0]
    foreach ($valuePoint in $valuePoints) {
        if ($valuePoint.celsius -lt $lowPoint.celsius) { $lowPoint = $valuePoint }
        if ($valuePoint.celsius -gt $highPoint.celsius) { $highPoint = $valuePoint }
    }
    $targetPoint = $null
    if ($null -ne $DifferenceTarget) {
        $targetFind = Find-BreakfastPoint -Series $valuePoints -TargetLocal $DifferenceTarget
        $targetPoint = $targetFind.point
    }
    return [ordered]@{
        count     = $valuePoints.Count
        low       = $lowPoint.celsius
        low_time  = $lowPoint.time
        high      = $highPoint.celsius
        high_time = $highPoint.time
        range     = $highPoint.celsius - $lowPoint.celsius
        at_target = $targetPoint
    }
}

function Build-AlmanacStripSvg {
    <#
    What it does:
      The small 7-day strip for one sensor: one bar per day from that day's lowest to highest
      recorded value, an ember tick at the 08:15 reading, the week's own scale at the left.
      Days with no readings draw nothing. Bars are never joined across days.
    Inputs:
      DayStats [object[]] of 7 (stats hashtable or $null), DayDates [DateTime[]] of 7.
    Outputs:
      [string] an <svg> element (viewBox 152 x 41, 42 mm wide on the page).
    #>
    param([Parameter(Mandatory = $true)][AllowNull()][object[]]$DayStats, [Parameter(Mandatory = $true)][DateTime[]]$DayDates)
    $ink = $Script:PrintInk
    $weekMin = [double]::MaxValue
    $weekMax = [double]::MinValue
    foreach ($dayStat in $DayStats) {
        if ($null -eq $dayStat) { continue }
        if ($dayStat.low -lt $weekMin) { $weekMin = $dayStat.low }
        if ($dayStat.high -gt $weekMax) { $weekMax = $dayStat.high }
    }
    $svg = New-Object System.Text.StringBuilder
    [void]$svg.AppendLine('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 152 41" width="152" height="41" font-family="Consolas, Cascadia Mono, DejaVu Sans Mono, Liberation Mono, monospace">')
    $plotLeft = 26.0
    $plotRight = 150.0
    $plotTop = 3.0
    $plotBottom = 30.0
    $dayWidth = ($plotRight - $plotLeft) / 7.0
    [void]$svg.AppendLine('<line x1="' + (Format-PrintNumber $plotLeft 2) + '" y1="' + (Format-PrintNumber $plotBottom 2) + '" x2="' + (Format-PrintNumber $plotRight 2) + '" y2="' + (Format-PrintNumber $plotBottom 2) + '" stroke="' + $ink.soot + '" stroke-width="0.7"/>')
    if ($weekMax -ge $weekMin) {
        $scale = Get-PrintScale -Min $weekMin -Max $weekMax
        foreach ($edgeValue in @($scale.high, $scale.low)) {
            $edgeY = $plotBottom - (($edgeValue - $scale.low) / ($scale.high - $scale.low) * ($plotBottom - $plotTop))
            [void]$svg.AppendLine('<line x1="' + (Format-PrintNumber $plotLeft 2) + '" y1="' + (Format-PrintNumber $edgeY 2) + '" x2="' + (Format-PrintNumber $plotRight 2) + '" y2="' + (Format-PrintNumber $edgeY 2) + '" stroke="' + $ink.ash + '" stroke-width="0.4" stroke-dasharray="1.5 2.5"/>')
            [void]$svg.AppendLine('<text x="23" y="' + (Format-PrintNumber ($edgeY + 3) 2) + '" font-size="8" text-anchor="end" fill="' + $ink.dim + '">' + (Format-PrintNumber $edgeValue $scale.decimals) + '</text>')
        }
        for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) {
            $dayStat = $DayStats[$dayIndex]
            if ($null -eq $dayStat) { continue }
            $centerX = $plotLeft + (($dayIndex + 0.5) * $dayWidth)
            $highY = $plotBottom - (($dayStat.high - $scale.low) / ($scale.high - $scale.low) * ($plotBottom - $plotTop))
            $lowY = $plotBottom - (($dayStat.low - $scale.low) / ($scale.high - $scale.low) * ($plotBottom - $plotTop))
            $barHeight = $lowY - $highY
            # A bar thinner than 1.2 units would vanish in print; it is widened for sight only.
            if ($barHeight -lt 1.2) { $highY = $highY - ((1.2 - $barHeight) / 2.0); $barHeight = 1.2 }
            [void]$svg.AppendLine('<rect class="daybar" x="' + (Format-PrintNumber ($centerX - 4.5) 2) + '" y="' + (Format-PrintNumber $highY 2) + '" width="9" height="' + (Format-PrintNumber $barHeight 2) + '" fill="' + $ink.verdigris + '"/>')
            if ($null -ne $dayStat.at_target) {
                $tickY = $plotBottom - (($dayStat.at_target.celsius - $scale.low) / ($scale.high - $scale.low) * ($plotBottom - $plotTop))
                [void]$svg.AppendLine('<line class="tick0815" x1="' + (Format-PrintNumber ($centerX - 7) 2) + '" y1="' + (Format-PrintNumber $tickY 2) + '" x2="' + (Format-PrintNumber ($centerX + 7) 2) + '" y2="' + (Format-PrintNumber $tickY 2) + '" stroke="' + $ink.ember + '" stroke-width="1.2"/>')
            }
        }
    }
    for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) {
        $labelX = $plotLeft + (($dayIndex + 0.5) * $dayWidth)
        $dayName = (Get-PrintWeekdayText -Date $DayDates[$dayIndex]).Substring(0, 2)
        [void]$svg.AppendLine('<text x="' + (Format-PrintNumber $labelX 2) + '" y="39" font-size="8" text-anchor="middle" fill="' + $ink.dim + '">' + $dayName + '</text>')
    }
    [void]$svg.AppendLine('</svg>')
    return $svg.ToString()
}

function Build-WeeklyAlmanacHtml {
    <#
    What it does:
      Builds the weekly almanac page: per sensor per day the lowest and highest recorded value
      with their times, the daily range, the inside-minus-outside difference at 08:15 (only when
      both readings exist), and a 7-day strip. The seven days start at the earliest date found.
    Inputs:
      Readings [object[]] - about 7 days, all rooms.
      WeekLabel [string] - shown in the title.
      Version [string].
      SunTimes [hashtable or $null] - 'yyyy-MM-dd' -> @{ sunrise = 'HH:mm'; sunset = 'HH:mm' },
      optional 'source' key naming where they come from. Without it the page says the location
      is not set; there is no default location.
      OutsideRoom [string] - which outside sensor the difference uses; default is the first one.
      DifferenceTime [string 'HH:mm'] - default 08:15.
    Outputs:
      [string] a complete HTML document, ASCII only, no scripts, no requests.
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings,
        [Parameter(Mandatory = $true)][string]$WeekLabel,
        [string]$Version = '',
        $SunTimes = $null,
        [string]$OutsideRoom = '',
        [string]$DifferenceTime = ''
    )
    if ([string]::IsNullOrWhiteSpace($DifferenceTime)) { $DifferenceTime = $Script:PrintDifferenceTime }
    $allGroups = ConvertTo-PrintGroups -Readings $Readings
    $earliestTime = $null
    $latestTime = $null
    foreach ($groupItem in $allGroups) {
        foreach ($groupPoint in $groupItem.points) {
            if ($null -eq $earliestTime -or $groupPoint.time -lt $earliestTime) { $earliestTime = $groupPoint.time }
            if ($null -eq $latestTime -or $groupPoint.time -gt $latestTime) { $latestTime = $groupPoint.time }
        }
    }
    $isReplay = $false
    foreach ($groupItem in $allGroups) { if ($groupItem.kind -eq 'replay') { $isReplay = $true } }

    $html = New-Object System.Text.StringBuilder
    [void]$html.AppendLine('<!DOCTYPE html>')
    [void]$html.AppendLine('<html lang="en"><head><meta charset="utf-8">')
    [void]$html.AppendLine('<title>' + (ConvertTo-PrintHtmlText ('since breakfast . almanac . ' + $WeekLabel)) + '</title>')
    [void]$html.AppendLine((Get-PrintStyleHtml))
    [void]$html.AppendLine('</head>')
    [void]$html.AppendLine('<body>')
    [void]$html.AppendLine('<div class="page">')
    if ($null -eq $earliestTime) {
        [void]$html.AppendLine('<h1>' + (ConvertTo-PrintHtmlText ('since breakfast . almanac . ' + $WeekLabel)) + '</h1>')
        [void]$html.AppendLine((New-PrintLedgerHtml -Key 'readings' -Value '-- (none given)'))
        [void]$html.AppendLine((Get-PrintFooterHtml -Version $Version -IsReplay $false))
        [void]$html.AppendLine('</div></body></html>')
        return $html.ToString()
    }
    $firstDate = $earliestTime.Date
    $dayDates = New-Object 'DateTime[]' 7
    for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) { $dayDates[$dayIndex] = $firstDate.AddDays($dayIndex) }
    $lastDate = $latestTime.Date
    if ($lastDate -gt $dayDates[6]) { $lastDate = $dayDates[6] }
    $differenceTarget = Get-PrintBreakfastTarget -BreakfastTime $DifferenceTime

    # Per sensor, per day: the points of that day, then the stats.
    $statsTable = @{}
    foreach ($groupItem in $allGroups) {
        $dayStatList = New-Object 'object[]' 7
        for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) {
            $dayStart = $dayDates[$dayIndex]
            $dayEnd = $dayStart.AddDays(1)
            $dayPoints = New-Object System.Collections.Generic.List[object]
            foreach ($groupPoint in $groupItem.points) {
                if ($groupPoint.time -ge $dayStart -and $groupPoint.time -lt $dayEnd) { $dayPoints.Add($groupPoint) }
            }
            $targetInstant = $null
            if ($null -ne $differenceTarget) { $targetInstant = $dayStart.AddHours($differenceTarget.Hour).AddMinutes($differenceTarget.Minute) }
            $dayStatList[$dayIndex] = Get-PrintDayStats -Points @($dayPoints.ToArray()) -DifferenceTarget $targetInstant
        }
        $statsTable[$groupItem.key] = $dayStatList
    }

    # The outside reference for the difference: the named room, else the first outside sensor.
    $referenceGroup = $null
    foreach ($groupItem in $allGroups) {
        if (-not $groupItem.outside) { continue }
        if ($OutsideRoom -and $groupItem.room -ne $OutsideRoom) { continue }
        $referenceGroup = $groupItem
        break
    }

    [void]$html.AppendLine('<div class="head">')
    if ($isReplay) {
        [void]$html.AppendLine('<p class="replay">REPLAY . a low-energy house in Belgium, ' + (Get-PrintReplayDateText -FirstDate $firstDate -LastDate $lastDate) + ' . not this house</p>')
    }
    [void]$html.AppendLine('<h1>' + (ConvertTo-PrintHtmlText ('since breakfast . almanac . ' + $WeekLabel)) + '</h1>')
    [void]$html.AppendLine('<p class="what">what you are looking at: per sensor and day, the lowest and highest recorded value with its time, the range, and inside minus outside at ' + (Format-PrintClock $differenceTarget) + '. strips: lowest to highest per day on each sensor&#39;s own scale; ember tick is the ' + (Format-PrintClock $differenceTarget) + ' reading.</p>')
    $anyUnbounded = $false
    foreach ($groupItem in $allGroups) { if ($groupItem.unbounded) { $anyUnbounded = $true } }
    if ($anyUnbounded) {
        [void]$html.AppendLine('<p class="note">' + (ConvertTo-PrintHtmlText $Script:PrintAccuracyLine) + '. absolute values are marked S with their bound in the row name; extremes are of recorded readings only.</p>')
    } else {
        [void]$html.AppendLine('<p class="note">absolute values carry the bound their source states. lowest and highest are of the recorded readings only.</p>')
    }
    if ($null -ne $referenceGroup) {
        [void]$html.AppendLine((New-PrintLedgerHtml -Key 'outside for the difference' -Value ($referenceGroup.room + ' (' + $referenceGroup.sensor + '); two sensors, so no bound is stated for it')))
    } else {
        [void]$html.AppendLine((New-PrintLedgerHtml -Key 'outside for the difference' -Value '-- (no outside sensor in these readings)'))
    }
    # Sun times: only when the caller passes them (no default location; the source is named).
    if ($null -ne $SunTimes -and $SunTimes.Count -gt 0) {
        $sunParts = New-Object System.Collections.Generic.List[string]
        for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) {
            $dateKey = Format-PrintDateText -Date $dayDates[$dayIndex]
            $sunEntry = $SunTimes[$dateKey]
            if ($null -ne $sunEntry) {
                $sunParts.Add((Get-PrintWeekdayText -Date $dayDates[$dayIndex]).Substring(0, 2) + ' ' + [string]$sunEntry.sunrise + '/' + [string]$sunEntry.sunset)
            }
        }
        $sunValue = '-- (no sun times for these days)'
        if ($sunParts.Count -gt 0) { $sunValue = ($sunParts -join '  ') }
        if ($SunTimes['source']) { $sunValue = $sunValue + ' (' + [string]$SunTimes['source'] + ')' }
        [void]$html.AppendLine((New-PrintLedgerHtml -Key 'sunrise and sunset' -Value $sunValue))
    } else {
        [void]$html.AppendLine((New-PrintLedgerHtml -Key 'sunrise and sunset' -Value '-- (location not set)'))
    }
    [void]$html.AppendLine('</div>')

    foreach ($groupItem in $allGroups) {
        $dayStatList = $statsTable[$groupItem.key]
        $titleText = $groupItem.room
        if ($groupItem.outside -and -not $groupItem.room.StartsWith('outside')) { $titleText = 'outside: ' + $groupItem.room }
        $readingTotal = 0
        foreach ($dayStat in $dayStatList) { if ($null -ne $dayStat) { $readingTotal += $dayStat.count } }
        [void]$html.AppendLine('<div class="room">')
        [void]$html.AppendLine('<div class="rb">')
        [void]$html.AppendLine('<div class="lc">')
        [void]$html.AppendLine('<div class="rh"><b>' + (ConvertTo-PrintHtmlText $titleText) + '</b><span>' + (ConvertTo-PrintHtmlText ($groupItem.quantity + ' . ' + $groupItem.sensor + ' . ' + $readingTotal + ' readings')) + '</span></div>')
        [void]$html.AppendLine((Build-AlmanacStripSvg -DayStats $dayStatList -DayDates $dayDates))
        [void]$html.AppendLine('</div>')
        [void]$html.AppendLine('<table class="al">')
        $headerCells = New-Object System.Collections.Generic.List[string]
        $headerCells.Add('<th class="k"></th>')
        for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) {
            $headerCells.Add('<th>' + (Get-PrintWeekdayText -Date $dayDates[$dayIndex]) + ' ' + $dayDates[$dayIndex].ToString('dd', $Script:PrintInvariant) + '</th>')
        }
        [void]$html.AppendLine('<tr>' + ($headerCells -join '') + '</tr>')
        $rowDefinitions = @('lowest', 'highest', 'range')
        if (-not $groupItem.outside -and $groupItem.quantity -eq 'air' -and $null -ne $referenceGroup) { $rowDefinitions += 'in - out' }
        foreach ($rowName in $rowDefinitions) {
            $rowCells = New-Object System.Collections.Generic.List[string]
            # Absolute rows carry their label and the missing bound in the row name (cells stay
            # short enough for the column); computed rows carry C.
            $groupLabel = 'S'
            if ($groupItem.points.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace([string]$groupItem.points[0].reading.label)) { $groupLabel = [string]$groupItem.points[0].reading.label }
            $absoluteMark = ' ' + $groupLabel
            if ($groupItem.unbounded) { $absoluteMark = ' ' + $groupLabel + ' ' + [string][char]0x00B1 + '--' }
            $rowLabel = $rowName
            if ($rowName -eq 'lowest' -or $rowName -eq 'highest') { $rowLabel = $rowName + $absoluteMark }
            elseif ($rowName -eq 'range') { $rowLabel = 'range C' }
            elseif ($rowName -eq 'in - out') { $rowLabel = 'in-out ' + (Format-PrintClock $differenceTarget) + ' C' }
            $rowCells.Add('<td class="k">' + (ConvertTo-PrintHtmlText $rowLabel) + '</td>')
            for ($dayIndex = 0; $dayIndex -lt 7; $dayIndex++) {
                $dayStat = $dayStatList[$dayIndex]
                $cellText = '--'
                if ($null -ne $dayStat) {
                    if ($rowName -eq 'lowest') { $cellText = (Format-PrintNumber $dayStat.low 1) + ' ' + (Format-PrintClock $dayStat.low_time) }
                    elseif ($rowName -eq 'highest') { $cellText = (Format-PrintNumber $dayStat.high 1) + ' ' + (Format-PrintClock $dayStat.high_time) }
                    elseif ($rowName -eq 'range') { $cellText = Format-PrintNumber $dayStat.range 1 }
                    else {
                        # Inside minus outside, only when BOTH readings exist for this day.
                        $referenceStat = $statsTable[$referenceGroup.key][$dayIndex]
                        if ($null -ne $dayStat.at_target -and $null -ne $referenceStat -and $null -ne $referenceStat.at_target) {
                            $differenceValue = $dayStat.at_target.celsius - $referenceStat.at_target.celsius
                            $signText = '+'
                            if ($differenceValue -lt 0) { $signText = '-' }
                            $cellText = $signText + (Format-PrintNumber ([Math]::Abs($differenceValue)) 1)
                            if ((Format-PrintNumber $differenceValue 1) -eq '0.0') { $cellText = '0.0' }
                        }
                    }
                }
                $cellClass = ''
                if ($rowName -eq 'in - out') { $cellClass = ' class="accent"' }
                $rowCells.Add('<td' + $cellClass + '>' + (ConvertTo-PrintHtmlText $cellText) + '</td>')
            }
            [void]$html.AppendLine('<tr>' + ($rowCells -join '') + '</tr>')
        }
        [void]$html.AppendLine('</table>')
        [void]$html.AppendLine('</div>')
        [void]$html.AppendLine('</div>')
    }

    $footerExtra = @(
        (New-PrintLedgerHtml -Key 'in-out' -Value ('inside minus outside at ' + (Format-PrintClock $differenceTarget) + ', the last reading at or before it within 10 minutes; -- when either is missing')),
        (New-PrintLedgerHtml -Key 'range' -Value 'highest minus lowest recorded value of the day')
    )
    [void]$html.AppendLine((Get-PrintFooterHtml -Version $Version -IsReplay $isReplay -ExtraLines $footerExtra))
    [void]$html.AppendLine('</div>')
    [void]$html.AppendLine('</body></html>')
    return $html.ToString()
}

# ----------------------------------------------------------------------------------------------
# saving, and the replay sample helpers
# ----------------------------------------------------------------------------------------------

function Save-PrintHtml {
    <#
    What it does:
      Writes the page as UTF-8 without a byte-order mark, creating the folder if needed.
    Inputs:
      Html [string], Path [string].
    Outputs:
      [string] the path written.
    #>
    param([Parameter(Mandatory = $true)][string]$Html, [Parameter(Mandatory = $true)][string]$Path)
    $folderPath = Split-Path -Parent $Path
    if ($folderPath -and -not (Test-Path -LiteralPath $folderPath)) {
        [void](New-Item -ItemType Directory -Path $folderPath -Force)
    }
    $encodingNoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Html, $encodingNoBom)
    return $Path
}

function Get-ReplayPrintRepeatability {
    <#
    What it does:
      Measures each replay room's repeatability from its own whole column of the recording
      (Breakfast.ps1, quiet hours, 3 standard deviations, no step floor because the replay states
      none) and returns it as the 'room|sensor' -> {bound_c, reason, inputs} hashtable the pages take.
    Inputs:
      Table [hashtable] - a ReplaySource table (Get-ReplaySourceTable).
    Outputs:
      [hashtable] 'room|sensor' -> ordered hashtable.
    #>
    param([Parameter(Mandatory = $true)]$Table)
    $repeatabilityTable = @{}
    foreach ($columnInfo in $Script:ReplaySourceColumns) {
        if (-not $Table.columns.ContainsKey($columnInfo.column)) { continue }
        $measured = Measure-SensorRepeatabilityFromArrays -Times $Table.times -Values $Table.columns[$columnInfo.column]
        $repeatabilityTable[($columnInfo.room + '|' + $columnInfo.sensor)] = [ordered]@{
            bound_c = $measured.bound_c
            reason  = $measured.reason
            inputs  = @($measured.inputs)
        }
    }
    return $repeatabilityTable
}

function Write-ReplayPrintSamples {
    <#
    What it does:
      Builds the two pages from the real replay recording and saves them: the daily fridge chart
      for one day and the weekly almanac for that day and the six after it. File names carry the
      real date range.
    Inputs:
      OutputDir [string], Day [DateTime] (first day), BreakfastTime [string 'HH:mm'], Version
      [string], Path [string] optional CSV override. BreakfastTime must be given and has no
      default (the caller passes config.json breakfast_local); '' is allowed and means not set,
      so the fridge page says 'breakfast time: -- (not set)' and draws no breakfast line.
    Outputs:
      Ordered hashtable {fridge_path, almanac_path}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$OutputDir,
        [Parameter(Mandatory = $true)][DateTime]$Day,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$BreakfastTime,
        [string]$Version = '',
        [string]$Path = ''
    )
    $replayTable = Get-ReplaySourceTable -Path $Path
    $repeatabilityTable = Get-ReplayPrintRepeatability -Table $replayTable
    $weekReadings = Read-ReplaySource -FromLocal $Day.Date -ToLocal $Day.Date.AddDays(7).AddSeconds(-1) -Path $Path
    $dayText = Format-PrintDateText -Date $Day
    $dayReadings = @($weekReadings | Where-Object { ([string]$_.recorded_local).StartsWith($dayText) })
    $dayLabel = $dayText + ' ' + (Get-PrintWeekdayText -Date $Day)
    $fridgeHtml = Build-DailyFridgeChartHtml -Readings $dayReadings -DayLabel $dayLabel -BreakfastTime $BreakfastTime -Repeatability $repeatabilityTable -Version $Version
    $lastDay = $Day.Date.AddDays(6)
    $weekLabel = $dayText + ' to ' + (Format-PrintDateText -Date $lastDay)
    $almanacHtml = Build-WeeklyAlmanacHtml -Readings $weekReadings -WeekLabel $weekLabel -Version $Version
    $fridgePath = Join-Path $OutputDir ('since-breakfast-fridge-' + $dayText + '.html')
    $almanacPath = Join-Path $OutputDir ('since-breakfast-almanac-' + $dayText + '-to-' + $lastDay.ToString('dd', $Script:PrintInvariant) + '.html')
    [void](Save-PrintHtml -Html $fridgeHtml -Path $fridgePath)
    [void](Save-PrintHtml -Html $almanacHtml -Path $almanacPath)
    return [ordered]@{ fridge_path = $fridgePath; almanac_path = $almanacPath }
}
