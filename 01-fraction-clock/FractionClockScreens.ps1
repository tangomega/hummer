<#
Script: 01-fraction-clock/FractionClockScreens.ps1
What it does:
  Builds the tangoSHELL v2 data model and 100-column screen definitions for
  01-fraction-clock: Home (answer + 1-2-5 offset ruler + crystal sync line),
  How We Know (SNTP hop chain + Kerberos/w32time checks), Opinions Taken Off
  (7-step descent stair from wall clock to caesium count), The Ladder (25-rung
  timescale views + all-of-time log ruler), read-only Fix-it advice, and t>s drop.
Inputs:
  Collector results (HostClockResult, W32TimeResult, SyncDiaryResult, SntpResult),
  optional leap-second table override, Offline/Strict switches, and terminal Width.
Outputs:
  Canonical v2 report/truth hashtable (-Json source of truth) and Screen objects
  consumed by Render-TangoScreen and Invoke-TangoScreenSession.
Units:
  Screen widths and ruler spans in terminal columns (chars); offsets and
  uncertainties in seconds (s) or milliseconds (ms); ages in seconds (s);
  animation steps in milliseconds (ms).
Compatibility:
  Strictly read-only and 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7.
#>

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $repoRootPath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $tangoShellPath = Join-Path (Join-Path $repoRootPath 'shared') 'TangoShell.ps1'
    . $tangoShellPath
}
if (-not (Get-Command New-TangoScreen -ErrorAction SilentlyContinue)) {
    $repoRootPath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $tangoScreenPath = Join-Path (Join-Path $repoRootPath 'shared') 'TangoScreen.ps1'
    . $tangoScreenPath
}
if (-not (Get-Command Build-TimeScaleDescent -ErrorAction SilentlyContinue)) {
    $repoRootPath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $timeScalesPath = Join-Path (Join-Path $repoRootPath 'shared') 'TimeScales.ps1'
    . $timeScalesPath
}
if (-not (Get-Command Build-LadderData -ErrorAction SilentlyContinue)) {
    $repoRootPath = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    $ladderPath = Join-Path (Join-Path $repoRootPath 'shared') 'Ladder.ps1'
    . $ladderPath
}
if (-not (Get-Command Build-FractionClockDeepPageScreen -ErrorAction SilentlyContinue)) {
    $deepPagesPath = Join-Path $PSScriptRoot 'DeepPages.ps1'
    . $deepPagesPath
}

$Script:FractionClockScreensDir = $PSScriptRoot

# RFC 5905 32-bit NTP short format has a 16-bit fractional part -> 1/65536 s = 1000/65536 ms (~15.26 us).
# Source: IETF RFC 5905, section 6 (Data Types - NTP Short Format).
$Script:FractionClockNtpShortQuantumMs = 1000.0 / 65536.0
# .NET DateTime ticks equal 100 ns each -> 10,000,000 ticks per SI second.
$Script:FractionClockTicksPerSecond = 10000000.0

function Get-FractionClockVersion {
    <#
    What it does:
      Reads the single-source semver string from 01-fraction-clock/VERSION.
    Inputs:
      None (reads VERSION sibling to this script).
    Outputs:
      [string] trimmed version string, or '--' if the file is missing or empty.
    Units:
      None (version identifier).
    #>
    $versionPath = Join-Path $Script:FractionClockScreensDir 'VERSION'
    if (-not (Test-Path -LiteralPath $versionPath)) {
        return '--'
    }
    $rawVersion = [System.IO.File]::ReadAllText($versionPath, [System.Text.Encoding]::ASCII).Trim()
    if ([string]::IsNullOrWhiteSpace($rawVersion)) {
        return '--'
    }
    return $rawVersion
}

function Select-FractionClockRulerHalfSpan {
    <#
    What it does:
      Chooses the smallest 1-2-5 decade half-span >= (|OffsetSec| + UncertaintySec) / 0.80
      so both the laptop dot and its +- bar sit comfortably inside 80% of the ruler arm.
    Inputs:
      OffsetSec [double] - signed clock offset in seconds (s).
      UncertaintySec [double] - non-negative +- bound in seconds (s).
    Outputs:
      [double] symmetric half-span in seconds (s), with a 0.05 s floor.
    Units:
      Seconds (s).
    #>
    param(
        [double]$OffsetSec,
        [double]$UncertaintySec = 0.0
    )

    # Keep at least 20% headroom outside the +- bar so markers do not crowd the ruler ends.
    $requiredHalfSpan = ([Math]::Abs($OffsetSec) + [Math]::Max(0.0, $UncertaintySec)) / 0.80
    if ($requiredHalfSpan -le 0.05) {
        return 0.05
    }

    $decadeBase = 0.01
    while ($decadeBase -le 1e12) {
        foreach ($multiplier in @(1.0, 2.0, 5.0)) {
            $candidateSpan = $multiplier * $decadeBase
            if ($candidateSpan -ge 0.05 -and $candidateSpan -ge $requiredHalfSpan) {
                return $candidateSpan
            }
        }
        $decadeBase *= 10.0
    }
    return $requiredHalfSpan
}

function Format-FractionClockRulerScaleLabel {
    <#
    What it does:
      Formats a 1-2-5 ruler endpoint tick label in seconds without trailing zeros.
    Inputs:
      Seconds [double] - signed scale endpoint in seconds (s).
    Outputs:
      [string] formatted label (e.g. '-0.5 s', '0', '+0.5 s', '-2 s').
    Units:
      Seconds (s).
    #>
    param([double]$Seconds)

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Seconds -eq 0.0) {
        return '0'
    }

    if ($Seconds -lt 0.0) {
        $signPrefix = '-'
    } else {
        $signPrefix = '+'
    }

    $absoluteSeconds = [Math]::Abs($Seconds)
    if ($absoluteSeconds -ge 1.0) {
        $roundedSeconds = [Math]::Round($absoluteSeconds, 2, [System.MidpointRounding]::AwayFromZero)
        return "$signPrefix$($roundedSeconds.ToString('0.##', $invariantCulture)) s"
    }

    $roundedSeconds = [Math]::Round($absoluteSeconds, 3, [System.MidpointRounding]::AwayFromZero)
    return "$signPrefix$($roundedSeconds.ToString('0.###', $invariantCulture)) s"
}

function Build-FractionClockRuler {
    <#
    What it does:
      Builds the fixed-width horizontal offset ruler with true-time center mark, laptop dot,
      +- uncertainty bar, scale endpoints, and collision-safe 'you'/'true time' labels.
    Inputs:
      OffsetSec [double or null] - clock offset (server - laptop) in seconds (s), or $null offline.
      UncertaintySec [double or null] - +- bound in seconds (s), or $null offline.
      RulerWidth [int] - ruler width in columns (forced odd, minimum 15, default 51).
      OfflineReason [string] - reason text shown when OffsetSec is $null.
      Indent [int] - left indentation in columns (spaces).
    Outputs:
      Ordered hashtable with layout coordinates (columns), halfSpanSec (s), hasReading, and lines.
    Units:
      Positions in terminal columns; scale spans in seconds (s).
    #>
    param(
        $OffsetSec = $null,
        $UncertaintySec = $null,
        [int]$RulerWidth = 51,
        [string]$OfflineReason = 'offline',
        [int]$Indent = 4
    )

    if ($RulerWidth -lt 15) {
        $RulerWidth = 15
    }
    # Force an odd ruler width so '0' / true time sits on an exact integer center column.
    if (($RulerWidth % 2) -eq 0) {
        $RulerWidth++
    }

    $centerCol = [int][Math]::Floor($RulerWidth / 2)
    $leftPadding = ' ' * $Indent

    $ruleGlyph = $Script:TangoScreenGlyph.Rule
    $barGlyph = $Script:TangoScreenGlyph.Bar
    $trueMarkGlyph = $Script:TangoScreenGlyph.TrueMark
    $dotGlyph = $Script:TangoScreenGlyph.Dot

    if ($null -eq $OffsetSec) {
        $leftDashRun = $ruleGlyph * $centerCol
        $rightDashRun = $ruleGlyph * ($RulerWidth - 1 - $centerCol)
        $trackSpans = @(
            (New-TangoScreenSpan -Text $leftPadding -Ink 'ash'),
            (New-TangoScreenSpan -Text $leftDashRun -Ink 'dim'),
            (New-TangoScreenSpan -Text $trueMarkGlyph -Ink 'verdigris'),
            (New-TangoScreenSpan -Text $rightDashRun -Ink 'dim')
        )

        $scaleChars = New-Object char[] $RulerWidth
        for ($i = 0; $i -lt $RulerWidth; $i++) {
            $scaleChars[$i] = [char]' '
        }
        $scaleChars[$centerCol] = [char]'0'
        $scaleLine = New-TangoScreenLine -Text ($leftPadding + (-join $scaleChars)) -Ink 'ash'

        $labelChars = New-Object char[] ($RulerWidth + 32)
        for ($i = 0; $i -lt $labelChars.Length; $i++) {
            $labelChars[$i] = [char]' '
        }
        $trueTimeLabel = 'true time'
        $trueStartOffset = [Math]::Max(0, $centerCol - [int][Math]::Floor($trueTimeLabel.Length / 2))
        for ($i = 0; $i -lt $trueTimeLabel.Length; $i++) {
            $labelChars[$trueStartOffset + $i] = $trueTimeLabel[$i]
        }
        $missingNote = "-- ($OfflineReason)"
        $labelSpans = @(
            (New-TangoScreenSpan -Text ($leftPadding + (-join $labelChars).TrimEnd() + '   ') -Ink 'verdigris'),
            (New-TangoScreenSpan -Text $missingNote -Ink 'ash')
        )

        return [ordered]@{
            width       = $RulerWidth
            halfSpanSec = $null
            centerCol   = $centerCol
            laptopCol   = $null
            barStartCol = $null
            barEndCol   = $null
            hasReading  = $false
            # Clarity pass: with no reading, an empty scale with a bare '0' is an instrument showing
            # nothing. Say so in one line instead. (The scale/track/label lines above are kept for
            # callers that inspect them, but are no longer drawn.)
            lines       = @(
                (New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text $leftPadding -Ink 'ash'),
                    (New-TangoScreenSpan -Text "nothing to plot ($OfflineReason)" -Ink 'ash')
                ))
            )
        }
    }

    $offsetValueSec = [double]$OffsetSec
    if ($null -ne $UncertaintySec -and [double]$UncertaintySec -gt 0.0) {
        $uncertaintyValueSec = [double]$UncertaintySec
    } else {
        $uncertaintyValueSec = 0.0
    }
    $halfSpanSec = Select-FractionClockRulerHalfSpan -OffsetSec $offsetValueSec -UncertaintySec $uncertaintyValueSec

    # Positive offsetMs in SntpClient means (server - laptop) > 0: laptop is behind/slow, plotted LEFT of true time.
    $signedColumnShift = (-1.0 * $offsetValueSec / $halfSpanSec) * [double]$centerCol
    $laptopCol = [int][Math]::Round([double]$centerCol + $signedColumnShift)
    if ($laptopCol -lt 0) {
        $laptopCol = 0
    }
    if ($laptopCol -gt ($RulerWidth - 1)) {
        $laptopCol = $RulerWidth - 1
    }

    $barHalfColumns = [int][Math]::Round(($uncertaintyValueSec / $halfSpanSec) * [double]$centerCol)
    $barStartCol = [Math]::Max(0, $laptopCol - $barHalfColumns)
    $barEndCol = [Math]::Min($RulerWidth - 1, $laptopCol + $barHalfColumns)

    $leftEndpointLabel = Format-FractionClockRulerScaleLabel -Seconds (-1.0 * $halfSpanSec)
    $rightEndpointLabel = Format-FractionClockRulerScaleLabel -Seconds $halfSpanSec
    $scaleCharacters = New-Object char[] $RulerWidth
    for ($i = 0; $i -lt $RulerWidth; $i++) {
        $scaleCharacters[$i] = [char]' '
    }
    for ($i = 0; $i -lt $leftEndpointLabel.Length -and $i -lt $RulerWidth; $i++) {
        $scaleCharacters[$i] = $leftEndpointLabel[$i]
    }
    $scaleCharacters[$centerCol] = [char]'0'
    $rightLabelCol = [Math]::Max(0, $RulerWidth - $rightEndpointLabel.Length)
    for ($i = 0; $i -lt $rightEndpointLabel.Length -and ($rightLabelCol + $i) -lt $RulerWidth; $i++) {
        $scaleCharacters[$rightLabelCol + $i] = $rightEndpointLabel[$i]
    }
    $scaleLine = New-TangoScreenLine -Text ($leftPadding + (-join $scaleCharacters)) -Ink 'ash'

    # Paint ruler track cells in priority order: base rule -> plum +- bar -> verdigris true mark -> ember laptop dot.
    $rulerCells = New-Object object[] $RulerWidth
    for ($i = 0; $i -lt $RulerWidth; $i++) {
        $rulerCells[$i] = @{ ch = $ruleGlyph; ink = 'dim' }
    }
    for ($i = $barStartCol; $i -le $barEndCol; $i++) {
        $rulerCells[$i] = @{ ch = $barGlyph; ink = 'plum-text' }
    }
    $rulerCells[$centerCol] = @{ ch = $trueMarkGlyph; ink = 'verdigris' }
    $rulerCells[$laptopCol] = @{ ch = $dotGlyph; ink = 'ember' }

    # Coalesce adjacent cells sharing an ink so ANSI sequences are minimal.
    $trackSpans = New-Object System.Collections.Generic.List[object]
    $trackSpans.Add((New-TangoScreenSpan -Text $leftPadding -Ink 'ash'))
    $currentInk = [string]$rulerCells[0].ink
    $currentRunText = [string]$rulerCells[0].ch
    for ($i = 1; $i -lt $RulerWidth; $i++) {
        $cellInk = [string]$rulerCells[$i].ink
        if ($cellInk -eq $currentInk) {
            $currentRunText += [string]$rulerCells[$i].ch
        } else {
            $trackSpans.Add((New-TangoScreenSpan -Text $currentRunText -Ink $currentInk))
            $currentInk = $cellInk
            $currentRunText = [string]$rulerCells[$i].ch
        }
    }
    $trackSpans.Add((New-TangoScreenSpan -Text $currentRunText -Ink $currentInk))

    $youLabel = 'you'
    $trueTimeLabel = 'true time'
    $youStartCol = [Math]::Max(0, [Math]::Min($RulerWidth - $youLabel.Length, $laptopCol - [int][Math]::Floor($youLabel.Length / 2)))
    $youEndCol = $youStartCol + $youLabel.Length - 1
    $trueStartCol = [Math]::Max(0, [Math]::Min($RulerWidth - $trueTimeLabel.Length, $centerCol - [int][Math]::Floor($trueTimeLabel.Length / 2)))
    $trueEndCol = $trueStartCol + $trueTimeLabel.Length - 1

    # Put 'you' and 'true time' on one line when at least one blank column separates them; otherwise split rows.
    $labelLines = New-Object System.Collections.Generic.List[object]
    $labelsDisjoint = ($youEndCol + 1 -lt $trueStartCol) -or ($trueEndCol + 1 -lt $youStartCol)
    if ($labelsDisjoint) {
        $lineSpans = New-Object System.Collections.Generic.List[object]
        $lineSpans.Add((New-TangoScreenSpan -Text $leftPadding -Ink 'ash'))
        if ($youStartCol -lt $trueStartCol) {
            if ($youStartCol -gt 0) {
                $lineSpans.Add((New-TangoScreenSpan -Text (' ' * $youStartCol) -Ink 'ash'))
            }
            $lineSpans.Add((New-TangoScreenSpan -Text $youLabel -Ink 'ember'))
            $middleGap = $trueStartCol - ($youEndCol + 1)
            if ($middleGap -gt 0) {
                $lineSpans.Add((New-TangoScreenSpan -Text (' ' * $middleGap) -Ink 'ash'))
            }
            $lineSpans.Add((New-TangoScreenSpan -Text $trueTimeLabel -Ink 'verdigris'))
        } else {
            if ($trueStartCol -gt 0) {
                $lineSpans.Add((New-TangoScreenSpan -Text (' ' * $trueStartCol) -Ink 'ash'))
            }
            $lineSpans.Add((New-TangoScreenSpan -Text $trueTimeLabel -Ink 'verdigris'))
            $middleGap = $youStartCol - ($trueEndCol + 1)
            if ($middleGap -gt 0) {
                $lineSpans.Add((New-TangoScreenSpan -Text (' ' * $middleGap) -Ink 'ash'))
            }
            $lineSpans.Add((New-TangoScreenSpan -Text $youLabel -Ink 'ember'))
        }
        $labelLines.Add((New-TangoScreenLine -Spans $lineSpans.ToArray()))
    } else {
        $labelLines.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text ($leftPadding + (' ' * $youStartCol)) -Ink 'ash'),
            (New-TangoScreenSpan -Text $youLabel -Ink 'ember')
        )))
        $labelLines.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text ($leftPadding + (' ' * $trueStartCol)) -Ink 'ash'),
            (New-TangoScreenSpan -Text $trueTimeLabel -Ink 'verdigris')
        )))
    }

    $allRulerLines = New-Object System.Collections.Generic.List[object]
    $allRulerLines.Add($scaleLine)
    $allRulerLines.Add((New-TangoScreenLine -Spans $trackSpans.ToArray()))
    foreach ($labelLine in $labelLines) {
        $allRulerLines.Add($labelLine)
    }

    return [ordered]@{
        width       = $RulerWidth
        halfSpanSec = $halfSpanSec
        centerCol   = $centerCol
        laptopCol   = $laptopCol
        barStartCol = $barStartCol
        barEndCol   = $barEndCol
        hasReading  = $true
        lines       = $allRulerLines.ToArray()
    }
}

function Get-FractionClockV2Reading {
    <#
    What it does:
      Finds the first TangoReading matching Key inside a Readings array.
    Inputs:
      Readings [array or null] - collection of reading hashtables.
      Key [string] - reading key name to match.
    Outputs:
      Matching reading hashtable, or $null if absent.
    Units:
      None.
    #>
    param($Readings, [string]$Key)

    if ($null -eq $Readings) {
        return $null
    }
    foreach ($readingItem in $Readings) {
        if ($readingItem.key -eq $Key) {
            return $readingItem
        }
    }
    return $null
}

function Get-FractionClockV2ProbeUncMs {
    <#
    What it does:
      Computes the positive UTC uncertainty floor in milliseconds for one SNTP probe.
    Inputs:
      Probe [hashtable] - SNTP probe result containing uncToUtcMs and delayQuantumMs (ms).
    Outputs:
      [double] effective +- uncertainty to UTC in milliseconds (ms).
    Units:
      Milliseconds (ms).
    #>
    param([Parameter(Mandatory = $true)]$Probe)

    if ($null -ne $Probe.delayQuantumMs -and [double]$Probe.delayQuantumMs -gt 0.0) {
        $delayQuantumMs = [double]$Probe.delayQuantumMs
    } else {
        $delayQuantumMs = $Script:FractionClockNtpShortQuantumMs
    }

    # Never report uncertainty smaller than half the delay quantum or one RFC 5905 short-format tick.
    $quantumFloorMs = [Math]::Max($delayQuantumMs / 2.0, $Script:FractionClockNtpShortQuantumMs)
    return [Math]::Max([double]$Probe.uncToUtcMs, $quantumFloorMs)
}

function Select-FractionClockV2PrimaryProbe {
    <#
    What it does:
      Picks the answering SNTP probe with smallest +- bound to UTC (ties broken by lowest stratum).
    Inputs:
      Probes [array or null] - SNTP probe hashtables.
    Outputs:
      Best probe hashtable, or $null if no probe answered with status 'ok'.
    Units:
      Probe uncertainties in milliseconds (ms); stratum dimensionless (1..15).
    #>
    param($Probes)

    if ($null -eq $Probes) {
        return $null
    }
    $bestProbe = $null
    $bestUncMs = [double]::PositiveInfinity
    $bestStratum = [int]::MaxValue

    foreach ($candidateProbe in $Probes) {
        if ($null -eq $candidateProbe -or $candidateProbe.status -ne 'ok') {
            continue
        }
        $candidateUncMs = Get-FractionClockV2ProbeUncMs -Probe $candidateProbe
        if ($null -ne $candidateProbe.stratum) {
            $candidateStratum = [int]$candidateProbe.stratum
        } else {
            $candidateStratum = [int]::MaxValue
        }

        if ($null -eq $bestProbe -or ($candidateUncMs -lt $bestUncMs) -or ($candidateUncMs -eq $bestUncMs -and $candidateStratum -lt $bestStratum)) {
            $bestProbe = $candidateProbe
            $bestUncMs = $candidateUncMs
            $bestStratum = $candidateStratum
        }
    }
    return $bestProbe
}

function Format-FractionClockV2SyncSummary {
    <#
    What it does:
      Formats the single Home screen sync-history line without hiding w32tm vs event-log disagreement.
    Inputs:
      W32TimeResult [hashtable] - w32time collector output.
      SyncDiaryResult [hashtable] - 90-day event-log collector output.
    Outputs:
      Ordered hashtable with text [string], value [string or null], and reason [string].
    Units:
      Event history window in days (90 d).
    #>
    param(
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult
    )

    $w32LastSync = Get-FractionClockV2Reading -Readings $W32TimeResult.readings -Key 'last sync'
    $diaryLastSync = Get-FractionClockV2Reading -Readings $SyncDiaryResult.readings -Key 'last sync event'

    if ($null -ne $w32LastSync -and $null -ne $w32LastSync.value) {
        $summaryText = "set $($w32LastSync.value) - running on its own crystal since"
        return [ordered]@{ text = $summaryText; value = [string]$w32LastSync.value; reason = '' }
    }

    if ($null -ne $diaryLastSync -and $null -ne $diaryLastSync.value -and [bool]$W32TimeResult.isWindows) {
        if ($null -ne $w32LastSync -and -not [string]::IsNullOrWhiteSpace([string]$w32LastSync.reason)) {
            $w32Reason = [string]$w32LastSync.reason
        } else {
            $w32Reason = 'unknown'
        }
        if ($null -ne $SyncDiaryResult.lastSyncEventId) {
            $eventIdText = [string]$SyncDiaryResult.lastSyncEventId
        } else {
            $eventIdText = '?'
        }
        # Surface both sources when w32tm reports unspecified/disabled while the event log recorded a sync.
        $summaryText = "set $($diaryLastSync.value) (diary id $eventIdText; w32tm $w32Reason) - running on its own crystal since"
        return [ordered]@{ text = $summaryText; value = [string]$diaryLastSync.value; reason = '' }
    }

    if (-not [bool]$W32TimeResult.isWindows) {
        # Clarity pass: 'windows only' read as 'wrong kind of laptop'; the sync record just isn't read here yet.
        return [ordered]@{ text = 'last sync -- (not read on this system yet)'; value = $null; reason = 'windows only' }
    }

    if ($null -ne $diaryLastSync -and -not [string]::IsNullOrWhiteSpace([string]$diaryLastSync.reason) -and ([string]$diaryLastSync.reason -notmatch '^no sync event in last')) {
        $accessReason = [string]$diaryLastSync.reason
        return [ordered]@{ text = "last sync -- ($accessReason) - running on its own crystal"; value = $null; reason = $accessReason }
    }

    return [ordered]@{ text = 'last sync -- (never in 90 days) - running on its own crystal'; value = $null; reason = 'never in 90 days' }
}

function Get-FractionClockUtcOffsetFromLocalString {
    <#
    What it does:
      Extracts the signed [+-]HH:MM timezone offset from a HostClock local time ISO string.
    Inputs:
      LocalTimeValue [string] - ISO-8601 local timestamp ending with '+HH:MM' or '-HH:MM'.
    Outputs:
      [TimeSpan] offset from UTC (defaults to TimeSpan.Zero when unparseable).
    Units:
      Minutes / hours via [TimeSpan].
    #>
    param([string]$LocalTimeValue)

    # Match the trailing ISO-8601 numeric offset ([+-]HH:MM) without querying live OS TimeZoneInfo.
    if (-not [string]::IsNullOrWhiteSpace($LocalTimeValue) -and $LocalTimeValue -match '([+-])(\d{2}):(\d{2})$') {
        if ($Matches[1] -eq '-') {
            $offsetSign = -1
        } else {
            $offsetSign = 1
        }
        $offsetHours = [int]$Matches[2]
        $offsetMinutes = [int]$Matches[3]
        return [TimeSpan]::FromMinutes($offsetSign * (($offsetHours * 60) + $offsetMinutes))
    }
    return [TimeSpan]::Zero
}

function Get-FractionClockTimeZoneName {
    <#
    What it does:
      Extracts the concise timezone identifier from the HostClock 'timezone' reading value.
    Inputs:
      HostClockResult [hashtable] - output from Build-HostClockReadings / Get-HostClockReadings.
    Outputs:
      [string] timezone display name (defaults to 'UTC' if missing).
    Units:
      None.
    #>
    param($HostClockResult)

    $timezoneReading = Get-FractionClockV2Reading -Readings $HostClockResult.readings -Key 'timezone'
    if ($null -eq $timezoneReading -or $null -eq $timezoneReading.value) {
        return 'UTC'
    }
    $rawTimezoneText = [string]$timezoneReading.value
    # HostClock formats timezone as '<Name> (UTC+HH:MM, ...)'; trim the parenthetical suffix.
    $parenIndex = $rawTimezoneText.IndexOf(' (')
    if ($parenIndex -gt 0) {
        return $rawTimezoneText.Substring(0, $parenIndex)
    }
    return $rawTimezoneText
}

function Build-FractionClockV2Data {
    <#
    What it does:
      Assembles the canonical v2 JSON truth object combining Home, How We Know, Opinions Taken Off
      (time-scale descent), and Kerberos/w32time checks from collector outputs.
    Inputs:
      HostClockResult [hashtable] - local clock & timezone readings.
      W32TimeResult [hashtable] - Windows Time service readings.
      SyncDiaryResult [hashtable] - 90-day sync event log readings.
      SntpResult [hashtable] - SNTP probes and upstream chains.
      Offline [switch] - force offline -- mode with zero network probes.
      Strict [switch] - map WARN to exit 3 instead of 1.
      GeneratedAtUtc [DateTime or null] - deterministic timestamp override for offline tests.
      LeapTable [hashtable or null] - optional preloaded leap-second table for offline tests.
      LeapTablePath [string] - optional leap-seconds JSON file override.
    Outputs:
      Ordered canonical report hashtable (schemaVersion = 2) with home, howWeKnow, descent,
      sections, checks, and exitCode.
    Units:
      Offsets and uncertainties in seconds (s) and milliseconds (ms); ruler spans in columns and s.
    #>
    param(
        [Parameter(Mandatory = $true)]$HostClockResult,
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult,
        [Parameter(Mandatory = $true)]$SntpResult,
        [switch]$Offline,
        [switch]$Strict,
        $GeneratedAtUtc = $null,
        $LeapTable = $null,
        [string]$LeapTablePath = ''
    )

    if ($null -ne $GeneratedAtUtc) {
        $observationUtc = ([DateTime]$GeneratedAtUtc).ToUniversalTime()
    } elseif ($null -ne $HostClockResult.utcNow) {
        $observationUtc = ([DateTime]$HostClockResult.utcNow).ToUniversalTime()
    } else {
        $observationUtc = [DateTime]::UtcNow
    }

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot

    $localReading = Get-FractionClockV2Reading -Readings $HostClockResult.readings -Key 'local time'
    if ($null -ne $localReading -and $null -ne $localReading.value) {
        $localTimeText = [string]$localReading.value
    } else {
        $localTimeText = '--'
    }

    if ($Offline) {
        $primaryProbe = $null
        $offlineReason = 'offline'
    } else {
        $primaryProbe = Select-FractionClockV2PrimaryProbe -Probes $SntpResult.probes
        $offlineReason = 'no server answered'
    }

    $offsetSeconds = $null
    $uncertaintySeconds = $null
    $absOffsetText = $null
    $uncertaintyText = $null
    $directionWord = $null
    $primaryHostName = $null
    $answerText = ''
    $ageSeconds = 0

    if ($null -ne $primaryProbe) {
        $offsetSeconds = [double]$primaryProbe.offsetMs / 1000.0
        $probeUncMs = Get-FractionClockV2ProbeUncMs -Probe $primaryProbe
        $uncertaintySeconds = $probeUncMs / 1000.0
        $absOffsetText = Format-TangoPrecisionValue -Value ([Math]::Abs($offsetSeconds)) -Uncertainty $uncertaintySeconds
        $uncertaintyText = Format-TangoPrecisionValue -Value $uncertaintySeconds -Uncertainty $uncertaintySeconds

        $roundedAbsOffset = 0.0
        [void][double]::TryParse($absOffsetText, [System.Globalization.NumberStyles]::Float, $invariantCulture, [ref]$roundedAbsOffset)
        if ($roundedAbsOffset -eq 0.0) {
            $directionWord = 'off'
        } elseif ($offsetSeconds -gt 0.0) {
            $directionWord = 'slow'
        } else {
            $directionWord = 'fast'
        }

        $primaryHostName = [string]$primaryProbe.host
        if ($null -ne $primaryProbe.observedAtUtc) {
            $probeObservedUtc = ([DateTime]$primaryProbe.observedAtUtc).ToUniversalTime()
        } else {
            $probeObservedUtc = $observationUtc
        }
        $ageSeconds = [int][Math]::Max(0, [Math]::Floor(($observationUtc - $probeObservedUtc).TotalSeconds))
        $answerText = "your laptop is $absOffsetText s $directionWord $plusMinusGlyph $uncertaintyText s  M $midDotGlyph $ageSeconds s ago $midDotGlyph via $primaryHostName"
    } else {
        $answerText = "your laptop is -- ($offlineReason)  M"
    }

    $rulerData = Build-FractionClockRuler `
        -OffsetSec $offsetSeconds `
        -UncertaintySec $uncertaintySeconds `
        -RulerWidth 51 `
        -OfflineReason $offlineReason
    $syncSummary = Format-FractionClockV2SyncSummary -W32TimeResult $W32TimeResult -SyncDiaryResult $SyncDiaryResult

    # Build canonical Home readings so JSON satisfies TangoLint provenance/precision rules.
    $homeReadings = New-Object System.Collections.Generic.List[object]
    $homeReadings.Add($localReading)
    if ($null -ne $primaryProbe) {
        $homeReadings.Add((New-TangoReading `
            -Key 'clock offset' `
            -Value $offsetSeconds `
            -Unit 's' `
            -Uncertainty $uncertaintySeconds `
            -Provenance 'M' `
            -Source "sntp:$primaryHostName" `
            -ObservedAtUtc $primaryProbe.observedAtUtc `
            -ValiditySeconds 10 `
            -Note $directionWord))
    } else {
        $homeReadings.Add((New-TangoReading `
            -Key 'clock offset' `
            -Value $null `
            -Provenance 'M' `
            -Source 'sntp:udp/123' `
            -ObservedAtUtc $observationUtc `
            -Reason $offlineReason))
    }
    $homeReadings.Add((New-TangoReading `
        -Key 'last sync' `
        -Value $syncSummary.value `
        -Provenance 'S' `
        -Source 'w32time+eventlog' `
        -ObservedAtUtc $observationUtc `
        -Reason $syncSummary.reason))

    # Build How We Know chain hops from laptop up to stratum 1 and BIPM UTC.
    $activeSourceReading = Get-FractionClockV2Reading -Readings $W32TimeResult.readings -Key 'active source'
    # Clarity pass: name what the value is ("time source"), and say "not read on this system yet"
    # rather than "windows only" (which read as "this is the wrong kind of laptop").
    $laptopHasSource = $false
    if ($null -ne $activeSourceReading -and $null -ne $activeSourceReading.value) {
        $laptopSourceText = "time source $([string]$activeSourceReading.value)"
        $laptopHasSource = $true
    } elseif ($null -ne $activeSourceReading -and [string]$activeSourceReading.reason -eq 'windows only') {
        $laptopSourceText = 'time source -- (not read on this system yet)'
    } elseif ($null -ne $activeSourceReading -and -not [string]::IsNullOrWhiteSpace([string]$activeSourceReading.reason)) {
        $laptopSourceText = "time source -- ($($activeSourceReading.reason))"
    } else {
        $laptopSourceText = 'time source -- (unknown)'
    }

    $chainHops = New-Object System.Collections.Generic.List[object]
    $chainHops.Add([ordered]@{
        name       = 'this laptop'
        detail     = $laptopSourceText
        provenance = 'M'
        source     = 'host-clock+w32time'
        # No age on a value that was never read ('0 s ago' on nothing read as a fresh measurement).
        ageSeconds = $(if ($laptopHasSource) { 0 } else { $null })
        verified   = $false
    })

    $knowReadings = New-Object System.Collections.Generic.List[object]
    $knowReadings.Add((New-TangoReading `
        -Key 'hop 0 (laptop)' `
        -Value $laptopSourceText `
        -Provenance 'M' `
        -Source 'host-clock+w32time' `
        -ObservedAtUtc $observationUtc `
        -ValiditySeconds 10))

    if ($null -ne $primaryProbe) {
        $roundTripMs = [double]$primaryProbe.delayMs
        $probeUncMs = Get-FractionClockV2ProbeUncMs -Probe $primaryProbe
        $roundTripWholeText = ([int64][Math]::Round($roundTripMs, 0, [System.MidpointRounding]::AwayFromZero)).ToString('0', $invariantCulture)
        $probeUncMsText = Format-TangoPrecisionValue -Value $probeUncMs -Uncertainty $probeUncMs

        $chainHops.Add([ordered]@{
            name       = $primaryHostName
            stratum    = [int]$primaryProbe.stratum
            refId      = [string]$primaryProbe.refId
            rttMs      = $roundTripMs
            rttStr     = $roundTripWholeText
            uncMs      = $probeUncMs
            uncMsStr   = $probeUncMsText
            provenance = 'M'
            source     = "sntp:$primaryHostName"
            ageSeconds = $ageSeconds
            verified   = $true
        })
        $knowReadings.Add((New-TangoReading `
            -Key "hop 1 ($primaryHostName)" `
            -Value "stratum $($primaryProbe.stratum), rtt $roundTripWholeText ms, $plusMinusGlyph $probeUncMsText ms" `
            -Provenance 'M' `
            -Source "sntp:$primaryHostName" `
            -ObservedAtUtc $primaryProbe.observedAtUtc `
            -ValiditySeconds 10))

        $topHop = $primaryProbe
        $chainStopReason = 'chain stopped before stratum 1'
        if ($null -ne $SntpResult.chains) {
            foreach ($chainRecord in $SntpResult.chains) {
                if ($chainRecord.startHost -eq $primaryHostName) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$chainRecord.stopReason)) {
                        $chainStopReason = [string]$chainRecord.stopReason
                    }
                    if ($null -ne $chainRecord.hops -and $chainRecord.hops.Count -gt 0) {
                        $topHop = $chainRecord.hops[$chainRecord.hops.Count - 1]
                        for ($hopIndex = 1; $hopIndex -lt $chainRecord.hops.Count; $hopIndex++) {
                            $upstreamHop = $chainRecord.hops[$hopIndex]
                            $chainHops.Add([ordered]@{
                                name       = [string]$upstreamHop.host
                                stratum    = $upstreamHop.stratum
                                refId      = [string]$upstreamHop.refId
                                provenance = 'S'
                                source     = "sntp-chain:$primaryHostName"
                                ageSeconds = $ageSeconds
                                verified   = $true
                            })
                            $knowReadings.Add((New-TangoReading `
                                -Key "hop $($hopIndex + 1) ($($upstreamHop.host))" `
                                -Value "stratum $($upstreamHop.stratum), refid $($upstreamHop.refId)" `
                                -Provenance 'S' `
                                -Source "sntp-chain:$primaryHostName" `
                                -ObservedAtUtc $upstreamHop.observedAtUtc `
                                -ValiditySeconds 10))
                        }
                    }
                    break
                }
            }
        }

        if ($topHop.stratum -eq 1) {
            $topRefId = [string]$topHop.refId
            # Name UTC(NIST) only when the stratum-1 server itself says so (refid NIST).
            # A blank refid proves nothing about which lab is upstream, so say that instead.
            if ($topRefId -eq 'NIST') {
                $referenceLabel = 'UTC(NIST)'
            } elseif ([string]::IsNullOrWhiteSpace($topRefId)) {
                $referenceLabel = 'stratum 1 (refid not given)'
            } else {
                $referenceLabel = $topRefId
            }
            if ($referenceLabel -eq 'UTC(NIST)') {
                $referenceDetail = 'primary atomic clock reference'
            } else {
                $referenceDetail = 'stratum 1 primary reference'
            }
            $chainHops.Add([ordered]@{
                name       = $referenceLabel
                detail     = $referenceDetail
                provenance = 'S'
                source     = 'nist:utc-nist'
                verified   = $true
            })
            $knowReadings.Add((New-TangoReading `
                -Key "reference ($referenceLabel)" `
                -Value $referenceDetail `
                -Provenance 'S' `
                -Source 'nist:utc-nist' `
                -ObservedAtUtc $observationUtc))
        } else {
            $chainHops.Add([ordered]@{
                name       = 'primary reference'
                detail     = "-- ($chainStopReason)"
                provenance = 'S'
                source     = "sntp-chain:$primaryHostName"
                verified   = $false
            })
            $knowReadings.Add((New-TangoReading `
                -Key 'reference' `
                -Value $null `
                -Provenance 'S' `
                -Source "sntp-chain:$primaryHostName" `
                -ObservedAtUtc $observationUtc `
                -Reason $chainStopReason))
        }
    } else {
        $chainHops.Add([ordered]@{
            name       = 'network time server'
            detail     = "-- ($offlineReason)"
            provenance = 'M'
            source     = 'sntp:udp/123'
            verified   = $false
        })
        $knowReadings.Add((New-TangoReading `
            -Key 'hop 1 (sntp)' `
            -Value $null `
            -Provenance 'M' `
            -Source 'sntp:udp/123' `
            -ObservedAtUtc $observationUtc `
            -Reason $offlineReason))
        $chainHops.Add([ordered]@{
            # Offline we never heard from a server, so we cannot know which lab's UTC(k) is upstream:
            # name the kind of hop, not a specific lab.
            name       = "a lab's UTC(k)"
            detail     = "not reached ($offlineReason)"
            provenance = 'S'
            source     = 'bipm:utc-k'
            verified   = $false
        })
    }

    # Source: BIPM Time Metrology / Circular T (~450 atomic clocks in ~80 labs, computed at Sevres near Paris).
    $utcDescription = 'from about 450 clocks in about 80 labs, computed near Paris a month later'
    $chainHops.Add([ordered]@{
        name       = 'UTC'
        detail     = $utcDescription
        provenance = 'S'
        source     = 'bipm:circular-t'
        verified   = ($null -ne $primaryProbe)
    })
    $knowReadings.Add((New-TangoReading `
        -Key 'UTC' `
        -Value $utcDescription `
        -Provenance 'S' `
        -Source 'bipm:circular-t' `
        -ObservedAtUtc $observationUtc))

    # Evaluate Kerberos MaxClockSkew and w32time sync checks.
    $checksList = New-Object System.Collections.Generic.List[object]
    $checksList.Add((Build-FractionClockKerberosCheck -PrimaryProbe $primaryProbe -Offline ([bool]$Offline) -NowUtc $observationUtc))
    if (-not [bool]$W32TimeResult.isWindows) {
        # WARN here means "not checked", not "broken": say so in the detail.
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail '-- (windows-only check, not run here)' -Provenance 'S' -Source 'w32time' -ObservedAtUtc $observationUtc))
    } elseif ($W32TimeResult.serviceRunning -eq $false) {
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'FAIL' -Detail 'w32time service not running' -Provenance 'M' -Source 'service:w32time' -ObservedAtUtc $observationUtc))
    } elseif ([bool]$W32TimeResult.isSynced) {
        if ($W32TimeResult.activeSource) {
            $syncSourceLabel = [string]$W32TimeResult.activeSource
        } else {
            $syncSourceLabel = 'synchronized'
        }
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'OK' -Detail "synced ($syncSourceLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $observationUtc))
    } else {
        if ($W32TimeResult.activeSource) {
            $syncSourceLabel = [string]$W32TimeResult.activeSource
        } else {
            $syncSourceLabel = 'unsynchronized'
        }
        $checksList.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail "not synced ($syncSourceLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $observationUtc))
    }

    # Build time-scale descent using exact integer ticks so sub-second SNTP offsets do not lose precision.
    if ($null -ne $primaryProbe) {
        $offsetTicks = [int64][Math]::Round(
            $offsetSeconds * $Script:FractionClockTicksPerSecond,
            0,
            [System.MidpointRounding]::AwayFromZero
        )
        $descentUtc = $observationUtc.AddTicks($offsetTicks)
        $descentUncertaintySec = $uncertaintySeconds
        $descentSource = "sntp:$primaryHostName"
        if ($null -ne $primaryProbe.observedAtUtc) {
            $descentObservedUtc = $primaryProbe.observedAtUtc
        } else {
            $descentObservedUtc = $observationUtc
        }
    } else {
        $descentUtc = $observationUtc
        $descentUncertaintySec = $null
        $descentSource = 'dotnet:DateTime.UtcNow'
        $descentObservedUtc = $observationUtc
    }

    $localUtcOffset = Get-FractionClockUtcOffsetFromLocalString -LocalTimeValue $localTimeText
    $timezoneLabel = Get-FractionClockTimeZoneName -HostClockResult $HostClockResult
    $descentData = Build-TimeScaleDescent `
        -Utc $descentUtc `
        -LocalUtcOffset $localUtcOffset `
        -TimeZoneLabel $timezoneLabel `
        -UncertaintySec $descentUncertaintySec `
        -UncertaintyReason $offlineReason `
        -UtcProvenance 'M' `
        -UtcSource $descentSource `
        -ObservedAtUtc $descentObservedUtc `
        -AgeSeconds $ageSeconds `
        -Table $LeapTable `
        -TablePath $LeapTablePath

    $ttMinusUtcSeconds = 69.184
    if ($null -ne $descentData -and $null -ne $descentData.tai -and $descentData.tai.valid) {
        $ttMinusUtcSeconds = [double]$descentData.tai.taiMinusUtcSeconds + 32.184
    }
    $ladderData = Build-LadderData `
        -Utc $descentUtc `
        -LocalUtcOffset $localUtcOffset `
        -UncertaintySec $descentUncertaintySec `
        -UncertaintyReason $offlineReason `
        -ObservedAtUtc $descentObservedUtc `
        -AgeSeconds $ageSeconds `
        -Source $descentSource `
        -TtMinusUtcSeconds $ttMinusUtcSeconds

    $reportSections = @(
        (New-TangoSection -Id 'home' -Label 'HOME' -Readings $homeReadings.ToArray()),
        (New-TangoSection -Id 'how-we-know' -Label 'HOW WE KNOW' -Readings $knowReadings.ToArray()),
        (New-TangoSection -Id 'opinions-taken-off' -Label 'OPINIONS TAKEN OFF' -Readings $descentData.readings),
        (New-TangoSection -Id 'the-ladder' -Label 'THE LADDER' -Readings $ladderData.readings)
    )

    $report = New-TangoReport `
        -Instrument '01-fraction-clock' `
        -Sections $reportSections `
        -Checks $checksList.ToArray() `
        -Strict:$Strict `
        -GeneratedAtUtc $observationUtc

    $report['app'] = 'fraction clock'
    $report['schemaVersion'] = 2
    $report['version'] = (Get-FractionClockVersion)
    $report['home'] = [ordered]@{
        localTime      = $localTimeText
        answerText     = $answerText
        offsetSec      = $offsetSeconds
        uncertaintySec = $uncertaintySeconds
        absStr         = $absOffsetText
        uncStr         = $uncertaintyText
        direction      = $directionWord
        primaryHost    = $primaryHostName
        ageSeconds     = $ageSeconds
        offlineReason  = $offlineReason
        ruler          = [ordered]@{
            width       = $rulerData.width
            halfSpanSec = $rulerData.halfSpanSec
            centerCol   = $rulerData.centerCol
            laptopCol   = $rulerData.laptopCol
            barStartCol = $rulerData.barStartCol
            barEndCol   = $rulerData.barEndCol
            hasReading  = $rulerData.hasReading
        }
        syncLine       = $syncSummary.text
        syncReason     = $syncSummary.reason
    }
    $report['howWeKnow'] = [ordered]@{
        hops   = $chainHops.ToArray()
        checks = $checksList.ToArray()
    }
    $report['descent'] = $descentData
    $report['ladder'] = $ladderData
    if (Get-Command Build-FractionClockDeepRungModel -ErrorAction SilentlyContinue) {
        $deepSummaryList = New-Object System.Collections.Generic.List[object]
        foreach ($deepRungId in (Get-FractionClockDeepPageOrder)) {
            $deepModel = Build-FractionClockDeepRungModel -RungId $deepRungId -V2Data $report
            $deepSummaryList.Add([ordered]@{
                rung            = $deepModel.rung
                title           = $deepModel.title
                headline        = $deepModel.headline
                headline_accent = $deepModel.headline_accent
                subline         = $deepModel.subline
                off_line        = $deepModel.off_line
                provenance      = $deepModel.provenance
                hasZoom         = ($null -ne $deepModel.zoom)
            })
        }
        $report['deepPages'] = $deepSummaryList.ToArray()
    }
    return $report
}

function Build-FractionClockHomeBodyLines {
    <#
    What it does:
      Constructs the answer sentence, offset ruler, and sync summary ScreenLines for the Home screen.
    Inputs:
      V2Data [hashtable] - canonical v2 report built by Build-FractionClockV2Data.
    Outputs:
      Array of ScreenLine hashtables bounded to 51-col ruler / 100-col screen.
    Units:
      Offsets and uncertainties in seconds (s); ruler width in columns.
    #>
    param([Parameter(Mandatory = $true)]$V2Data)

    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $homeData = $V2Data.home
    $rulerData = Build-FractionClockRuler `
        -OffsetSec $homeData.offsetSec `
        -UncertaintySec $homeData.uncertaintySec `
        -RulerWidth 51 `
        -OfflineReason ([string]$homeData.offlineReason)

    $bodyLines = New-Object System.Collections.Generic.List[object]
    if ($null -ne $homeData.offsetSec) {
        $answerSpans = @(
            (New-TangoScreenSpan -Text "your laptop is $($homeData.absStr) s $($homeData.direction) " -Ink 'ember'),
            (New-TangoScreenSpan -Text "$plusMinusGlyph $($homeData.uncStr) s" -Ink 'plum-text'),
            (New-TangoScreenSpan -Text "  M $midDotGlyph $($homeData.ageSeconds) s ago $midDotGlyph via $($homeData.primaryHost)" -Ink 'ash')
        )
        $bodyLines.Add((New-TangoScreenLine -Spans $answerSpans))
    } else {
        $bodyLines.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text "your laptop is -- ($($homeData.offlineReason))  M" -Ink 'ash')
        )))
    }

    $bodyLines.Add((New-TangoScreenLine -Text ''))
    foreach ($rulerLine in $rulerData.lines) {
        $bodyLines.Add($rulerLine)
    }
    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $bodyLines.Add((New-TangoScreenLine -Text "$($homeData.syncLine) $midDotGlyph S" -Ink 'ash'))
    return $bodyLines.ToArray()
}

function Build-FractionClockHomeScreen {
    <#
    What it does:
      Builds the Home Screen definition from V2Data (or a lazy SNTP resolver for live pacing).
    Inputs:
      V2Data [hashtable] - canonical v2 report.
      AnswerResolver [scriptblock or null] - optional async resolver replacing placeholder body.
      PendingServer [string] - hostname displayed while AnswerResolver runs.
    Outputs:
      Screen hashtable consumed by Render-TangoScreen or Invoke-TangoScreenSession.
    Units:
      Ages in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [scriptblock]$AnswerResolver = $null,
        [string]$PendingServer = 'time.nist.gov'
    )

    $homeData = $V2Data.home
    if ($null -ne $homeData.primaryHost) {
        $whatYouAreLookingAt = 'your laptop clock compared with an atomic time server over the network'
    } elseif ($homeData.offlineReason -eq 'offline') {
        $whatYouAreLookingAt = 'your laptop clock (offline mode; no network query sent)'
    } else {
        $whatYouAreLookingAt = 'your laptop clock compared with network time servers (none answered)'
    }

    $bodyLines = New-Object System.Collections.Generic.List[object]
    if ($null -ne $AnswerResolver) {
        $bodyLines.Add((New-TangoScreenLine `
            -PendingText "asking $PendingServer ..." `
            -Resolve $AnswerResolver))
    } else {
        foreach ($bodyLine in (Build-FractionClockHomeBodyLines -V2Data $V2Data)) {
            $bodyLines.Add($bodyLine)
        }
    }

    if ($null -ne $homeData.primaryHost) {
        $sourceLabel = "sntp:$($homeData.primaryHost)"
    } else {
        $sourceLabel = 'sntp:udp/123'
    }

    $whyItems = @(
        [ordered]@{ label = 'answer'; reason = 'SNTP round-trip offset against UTC'; source = $sourceLabel; provenance = 'M'; age = "$($homeData.ageSeconds) s ago" },
        [ordered]@{ label = 'ruler'; reason = 'offset and +- bound plotted on a 1-2-5 scale around true time'; source = $sourceLabel; provenance = 'C' },
        [ordered]@{ label = 'sync line'; reason = 'last system clock synchronization record'; source = 'w32time + eventlog'; provenance = 'S' }
    )

    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionString = [string]$V2Data.version
    } else {
        $versionString = Get-FractionClockVersion
    }

    return New-TangoScreen `
        -Id 'home' `
        -Title "fraction clock $versionString" `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt $whatYouAreLookingAt `
        -Lines $bodyLines.ToArray() `
        -Footer 'enter how we know   f fix it   ? why   q done' `
        -WhyItems $whyItems
}

function Format-FractionClockScreenCheckLines {
    <#
    What it does:
      Formats one check record into dot-leader ScreenLines ending in [ OK ], [WARN], or [FAIL],
      keeping status ink strictly inside the bracketed tag.
    Inputs:
      Check [hashtable] - check record (key, status, detail).
      Width [int] - maximum terminal column width (columns).
    Outputs:
      Array of ScreenLine hashtables bounded to Width.
    Units:
      Terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$Check,
        [int]$Width = 100
    )

    $tagPlain = switch ($Check.status) {
        'OK'    { '[ OK ]' }
        'WARN'  { '[WARN]' }
        default { '[FAIL]' }
    }
    $tagInk = switch ($Check.status) {
        'OK'    { 'ok' }
        'WARN'  { 'warn' }
        default { 'fail' }
    }

    $checkKey = [string]$Check.key
    $checkDetail = [string]$Check.detail
    $rightWidth = $checkDetail.Length + 1 + $tagPlain.Length
    # Require at least 2 spaces + 2 leader dots (= 4 columns) between key and right-hand text.
    $minRequiredWidth = $checkKey.Length + 4 + $rightWidth

    if ($minRequiredWidth -le $Width) {
        $dotCount = $Width - $checkKey.Length - $rightWidth - 2
        return @(
            (New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text $checkKey -Ink 'ash'),
                (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
                (New-TangoScreenSpan -Text ($checkDetail + ' ') -Ink 'bone'),
                (New-TangoScreenSpan -Text $tagPlain -Ink $tagInk)
            ))
        )
    }

    $dotCount = [Math]::Max(2, $Width - $checkKey.Length - $tagPlain.Length - 2)
    return @(
        (New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text $checkKey -Ink 'ash'),
            (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
            (New-TangoScreenSpan -Text $tagPlain -Ink $tagInk)
        )),
        (New-TangoScreenLine -Text ('  ' + $checkDetail) -Ink 'bone')
    )
}

function Build-FractionClockHowWeKnowBodyLines {
    <#
    What it does:
      Builds the clock-chain hop lines and CHECKS section for the How We Know screen.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing howWeKnow.hops and howWeKnow.checks.
      Width [int] - target terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables bounded to Width.
    Units:
      Width in columns; RTT and uncertainties in milliseconds (ms); ages in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $arrowGlyph = $Script:TangoScreenGlyph.Arrow
    $howWeKnowData = $V2Data.howWeKnow

    $bodyLines = New-Object System.Collections.Generic.List[object]
    $hopsArray = @($howWeKnowData.hops)
    for ($i = 0; $i -lt $hopsArray.Count; $i++) {
        $hopRecord = $hopsArray[$i]
        if ($i -eq 0) {
            # The age is shown only when something was actually read (ageSeconds not null).
            $firstHopAgeTail = if ($null -ne $hopRecord.ageSeconds) { " $midDotGlyph $($hopRecord.ageSeconds) s ago" } else { '' }
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text "$($hopRecord.name) " -Ink 'bone'),
                (New-TangoScreenSpan -Text "$midDotGlyph $($hopRecord.detail) $midDotGlyph $($hopRecord.provenance)$firstHopAgeTail" -Ink 'ash')
            )))
        } elseif ($null -ne $hopRecord.rttStr) {
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text "$arrowGlyph $($hopRecord.name) (stratum $($hopRecord.stratum), rtt $($hopRecord.rttStr) ms, " -Ink 'verdigris'),
                (New-TangoScreenSpan -Text "$plusMinusGlyph $($hopRecord.uncMsStr) ms" -Ink 'plum-text'),
                (New-TangoScreenSpan -Text ')' -Ink 'verdigris'),
                (New-TangoScreenSpan -Text " $midDotGlyph $($hopRecord.provenance) $midDotGlyph $($hopRecord.ageSeconds) s ago" -Ink 'ash')
            )))
        } else {
            if ($hopRecord.verified) {
                $hopNameInk = 'verdigris'
            } else {
                $hopNameInk = 'ash'
            }
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text "$arrowGlyph $($hopRecord.name) " -Ink $hopNameInk),
                (New-TangoScreenSpan -Text "$midDotGlyph $($hopRecord.detail) $midDotGlyph $($hopRecord.provenance)" -Ink 'ash')
            )))
        }
    }

    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $ruleGlyph = $Script:TangoScreenGlyph.Rule
    $checksBannerPrefix = "$ruleGlyph$ruleGlyph CHECKS "
    $checksBannerTail = $ruleGlyph * ([Math]::Max(2, $Width - $checksBannerPrefix.Length))
    $bodyLines.Add((New-TangoScreenLine -Spans @(
        (New-TangoScreenSpan -Text "$ruleGlyph$ruleGlyph " -Ink 'dim'),
        (New-TangoScreenSpan -Text 'CHECKS ' -Ink 'ash'),
        (New-TangoScreenSpan -Text $checksBannerTail -Ink 'dim')
    )))

    foreach ($checkRecord in $howWeKnowData.checks) {
        foreach ($checkLine in (Format-FractionClockScreenCheckLines -Check $checkRecord -Width $Width)) {
            $bodyLines.Add($checkLine)
        }
    }
    return $bodyLines.ToArray()
}

function Build-FractionClockHowWeKnowScreen {
    <#
    What it does:
      Builds the "how we know" Screen definition showing the clock chain and local checks.
    Inputs:
      V2Data [hashtable] - canonical v2 report.
      Width [int] - terminal width in columns (default 100).
      BodyResolver [scriptblock or null] - optional async resolver for live sessions.
    Outputs:
      Screen hashtable with whyItems and footer 'enter opinions taken off   b back   ? why   q done'.
    Units:
      Width in columns; hop ages in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100,
        [scriptblock]$BodyResolver = $null
    )

    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $homeData = $V2Data.home
    $howWeKnowData = $V2Data.howWeKnow

    $whyItems = New-Object System.Collections.Generic.List[object]
    $hopsArray = @($howWeKnowData.hops)
    for ($i = 0; $i -lt $hopsArray.Count; $i++) {
        $hopRecord = $hopsArray[$i]
        if ($i -eq 0) {
            $whyItems.Add([ordered]@{ label = 'this laptop'; reason = 'local hardware clock and OS time source'; source = $hopRecord.source; provenance = $hopRecord.provenance })
        } elseif ($null -ne $hopRecord.rttStr) {
            $whyItems.Add([ordered]@{ label = $hopRecord.name; reason = 'SNTP UDP/123 probe and +- bound to UTC'; source = $hopRecord.source; provenance = $hopRecord.provenance; age = "$($hopRecord.ageSeconds) s ago" })
        } else {
            $whyItems.Add([ordered]@{ label = $hopRecord.name; reason = $hopRecord.detail; source = $hopRecord.source; provenance = $hopRecord.provenance })
        }
    }

    if ($null -ne $BodyResolver) {
        $screenLines = @((New-TangoScreenLine -Resolve $BodyResolver))
    } else {
        $screenLines = Build-FractionClockHowWeKnowBodyLines -V2Data $V2Data -Width $Width
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionString = [string]$V2Data.version
    } else {
        $versionString = Get-FractionClockVersion
    }

    return New-TangoScreen `
        -Id 'how-we-know' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' how we know') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt 'the chain of clocks from this laptop up to UTC, and two local checks' `
        -Lines $screenLines `
        -Footer 'enter opinions taken off   b back   ? why   q done' `
        -WhyItems $whyItems.ToArray()
}

function New-FractionClockDescentValueSpans {
    <#
    What it does:
      Splits a formatted descent reading string into 'bone' text spans and 'plum-text' +- spans.
    Inputs:
      Text [string] - formatted stair value line (may contain '+- <num> [s|d|x 10^9]' or '+- --').
    Outputs:
      Array of ScreenSpan hashtables.
    Units:
      None (display styling).
    #>
    param([Parameter(Mandatory = $true)][string]$Text)

    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    # Highlight '+- --' as well as '+- <decimal>', optional 'x 10^9' (caesium), and optional 's'/'d' unit.
    $uncertaintyPattern = [regex]::Escape($plusMinusGlyph) + '\s+(?:--|[0-9]+(?:\.[0-9]+)?(?:\s+x\s+10\^9)?(?:\s+[sd])?)'
    $regexMatches = [regex]::Matches($Text, $uncertaintyPattern)
    if ($regexMatches.Count -eq 0) {
        return @((New-TangoScreenSpan -Text $Text -Ink 'bone'))
    }

    $spans = New-Object System.Collections.Generic.List[object]
    $cursorIndex = 0
    foreach ($matchItem in $regexMatches) {
        if ($matchItem.Index -gt $cursorIndex) {
            $spans.Add((New-TangoScreenSpan -Text $Text.Substring($cursorIndex, $matchItem.Index - $cursorIndex) -Ink 'bone'))
        }
        $spans.Add((New-TangoScreenSpan -Text $matchItem.Value -Ink 'plum-text'))
        $cursorIndex = $matchItem.Index + $matchItem.Length
    }
    if ($cursorIndex -lt $Text.Length) {
        $spans.Add((New-TangoScreenSpan -Text $Text.Substring($cursorIndex) -Ink 'bone'))
    }
    return $spans.ToArray()
}

function Build-FractionClockDescentBodyLines {
    <#
    What it does:
      Formats the 7-step "opinions taken off" stair (wall -> caesium) with aligned labels,
      dot leaders, right-aligned M/C/S tags, and indented plum-text "- opinion" lines.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing descent.stair.
      Width [int] - fixed terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables strictly within Width columns.
    Units:
      Column widths in characters (label column fixed at 13 chars so 'astronomers' + 2 spaces aligns).
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $descentData = $V2Data.descent
    # 13 chars accommodates the longest label ('astronomers', 11 chars) plus 2 separating spaces.
    $labelColumnWidth = 13
    $bodyLines = New-Object System.Collections.Generic.List[object]

    foreach ($stairRow in @($descentData.stair)) {
        $paddedLabel = ([string]$stairRow.label).PadRight($labelColumnWidth)
        $valueText = [string]$stairRow.text
        $provenanceTag = [string]$stairRow.provenance

        # Reserve 5 columns for ' ' + '..' + ' ' + '<M|C|S>' when fitting label + value + provenance on one row.
        $minSingleLineWidth = $labelColumnWidth + $valueText.Length + 5
        if ($minSingleLineWidth -le $Width) {
            $dotCount = $Width - $labelColumnWidth - $valueText.Length - 3
            $lineSpans = New-Object System.Collections.Generic.List[object]
            $lineSpans.Add((New-TangoScreenSpan -Text $paddedLabel -Ink 'ash'))
            foreach ($valueSpan in (New-FractionClockDescentValueSpans -Text $valueText)) {
                $lineSpans.Add($valueSpan)
            }
            $lineSpans.Add((New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'))
            $lineSpans.Add((New-TangoScreenSpan -Text $provenanceTag -Ink 'ash'))
            $bodyLines.Add((New-TangoScreenLine -Spans $lineSpans.ToArray()))
        } else {
            # On narrow terminals, put provenance on row 1 and indent the value cleanly below it.
            $dotCount = [Math]::Max(2, $Width - $labelColumnWidth - 3)
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text $paddedLabel -Ink 'ash'),
                (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
                (New-TangoScreenSpan -Text $provenanceTag -Ink 'ash')
            )))
            $wrappedSpans = New-Object System.Collections.Generic.List[object]
            $wrappedSpans.Add((New-TangoScreenSpan -Text (' ' * $labelColumnWidth) -Ink 'ash'))
            foreach ($valueSpan in (New-FractionClockDescentValueSpans -Text $valueText)) {
                $wrappedSpans.Add($valueSpan)
            }
            $bodyLines.Add((New-TangoScreenLine -Spans $wrappedSpans.ToArray()))
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$stairRow.opinionAfter)) {
            $opinionLineText = (' ' * $labelColumnWidth) + [string]$stairRow.opinionAfter
            # Use plum-text (#9D6BA4, 4.74:1 on soot) rather than dim (#5C4A42) so readable prose passes contrast lint.
            $bodyLines.Add((New-TangoScreenLine -Text $opinionLineText -Ink 'plum-text'))
        }
    }

    return $bodyLines.ToArray()
}

function Build-FractionClockDescentScreen {
    <#
    What it does:
      Builds the "opinions taken off" Screen definition and its '?' WHY explanations.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing home and descent data.
      Width [int] - terminal width in columns (default 100).
      BodyResolver [scriptblock or null] - optional async resolver for live sessions.
    Outputs:
      Screen hashtable with id 'opinions-taken-off' and footer 'enter the ladder   b back   ? why   q done'.
    Units:
      Width in columns; ages in seconds (s) / days (d).
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100,
        [scriptblock]$BodyResolver = $null
    )

    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $homeData = $V2Data.home
    $descentData = $V2Data.descent
    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionString = [string]$V2Data.version
    } else {
        $versionString = Get-FractionClockVersion
    }

    if ($null -ne $homeData.primaryHost) {
        $utcSourceText = "sntp:$($homeData.primaryHost)"
        $utcAgeText = "$($homeData.ageSeconds) s ago"
    } else {
        $utcSourceText = 'dotnet:DateTime.UtcNow'
        $utcAgeText = '0 s ago'
    }

    if ($null -ne $descentData -and $null -ne $descentData.tai) {
        $taiSourceText = [string]$descentData.tai.source
        $taiAgeText = [string]$descentData.tai.tableAgeText
    } else {
        $taiSourceText = 'IERS Bulletin C'
        $taiAgeText = 'age --'
    }

    $whyItems = @(
        [ordered]@{ label = 'wall'; reason = 'world UTC shifted by local timezone offset'; source = 'dotnet:TimeZoneInfo'; provenance = 'C' },
        [ordered]@{ label = 'world'; reason = 'SNTP-measured UTC (or host UTC when offline)'; source = $utcSourceText; provenance = 'M'; age = $utcAgeText },
        [ordered]@{ label = 'day count'; reason = 'JD and IAU 2000 ERA turns (UT1 = UTC; |DUT1| < 0.9 s added to +-)'; source = 'iau:2000-era'; provenance = 'C' },
        [ordered]@{ label = 'atoms'; reason = 'UTC + integer leap seconds from table'; source = $taiSourceText; provenance = 'S'; age = $taiAgeText },
        [ordered]@{ label = 'astronomers'; reason = 'TT = TAI + 32.184 s exact (defined) and J2000.0 day'; source = 'iau:2000-b1.9'; provenance = 'C' },
        [ordered]@{ label = 'sun-free'; reason = 'IAU 2006 B3 defined TCB from TT (L_B = 1.550519768e-8, T0 = 1977-01-01 00:00:32.184 TAI)'; source = 'iau:2006-b3'; provenance = 'C' },
        [ordered]@{ label = 'caesium'; reason = 'atomic seconds since J2000 x 9 192 631 770 Hz'; source = 'bipm:si-second'; provenance = 'C' }
    )

    if ($null -ne $BodyResolver) {
        $screenLines = @((New-TangoScreenLine -Resolve $BodyResolver))
    } else {
        $screenLines = Build-FractionClockDescentBodyLines -V2Data $V2Data -Width $Width
    }

    return New-TangoScreen `
        -Id 'opinions-taken-off' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' opinions taken off') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt 'one instant, with each human or earthly convention removed in turn' `
        -Lines $screenLines `
        -Footer 'enter the ladder   b back   ? why   q done' `
        -WhyItems $whyItems
}

function Format-FractionClockLadderBarSpans {
    <#
    What it does:
      Formats the 14-column bar/position cell for a single ladder rung: a 12-char horizontal
      track with ember dot for bounded rungs, open-ended dotted bar above handover,
      'which one: -- ' for sub-second rungs, or 'start . --    ' for universe.
    Inputs:
      Rung [hashtable] - rung record from Build-LadderData.
    Outputs:
      Array of ScreenSpan hashtables totaling exactly 14 visible columns.
    Units:
      Positions in terminal columns (12-cell track + 2 trailing spaces).
    #>
    param([Parameter(Mandatory = $true)]$Rung)

    $barGlyph = $Script:TangoScreenGlyph.Bar
    $ruleGlyph = $Script:TangoScreenGlyph.Rule
    $dotGlyph = $Script:TangoScreenGlyph.Dot
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot

    if ($Rung.group -eq 'shorter' -and -not $Rung.hasPosition) {
        # Clarity pass: a unit finer than the +- cannot be placed; draw a dotted (unknowable) track
        # instead of the old 'which one: --' text. Coarser units fall through to the normal track.
        return @((New-TangoScreenSpan -Text (($midDotGlyph * 12) + '  ') -Ink 'dim'))
    }

    if ($Rung.id -eq 'universe') {
        $universeEdge = "start $midDotGlyph --    "
        return @((New-TangoScreenSpan -Text $universeEdge -Ink 'ash'))
    }

    if ($Rung.openEnded) {
        # Open-ended rock rungs above handover: 6 filled cells, ember now dot, 5 dotted cells + 2 spaces = 14 cols.
        $filledRun = $barGlyph * 6
        $dottedTail = ($midDotGlyph * 5) + '  '
        return @(
            (New-TangoScreenSpan -Text $filledRun -Ink 'plum-text'),
            (New-TangoScreenSpan -Text $dotGlyph -Ink 'ember'),
            (New-TangoScreenSpan -Text $dottedTail -Ink 'dim')
        )
    }

    $trackWidth = 12
    if ($Rung.hasPosition -and $null -ne $Rung.fraction) {
        $clampedFraction = [Math]::Max(0.0, [Math]::Min(1.0, [double]$Rung.fraction))
        $markerColumn = [int][Math]::Round($clampedFraction * [double]($trackWidth - 1), 0, [System.MidpointRounding]::AwayFromZero)
        $leftCount = $markerColumn
        $rightCount = ($trackWidth - 1) - $markerColumn
        $spans = New-Object System.Collections.Generic.List[object]
        if ($leftCount -gt 0) {
            $spans.Add((New-TangoScreenSpan -Text ($barGlyph * $leftCount) -Ink 'plum-text'))
        }
        $spans.Add((New-TangoScreenSpan -Text $dotGlyph -Ink 'ember'))
        if ($rightCount -gt 0) {
            $spans.Add((New-TangoScreenSpan -Text ($ruleGlyph * $rightCount) -Ink 'dim'))
        }
        $spans.Add((New-TangoScreenSpan -Text '  ' -Ink 'ash'))
        return $spans.ToArray()
    }

    return @((New-TangoScreenSpan -Text (($ruleGlyph * $trackWidth) + '  ') -Ink 'dim'))
}

function Format-FractionClockLadderRowLines {
    <#
    What it does:
      Formats one ladder rung (and optional indented sub-line) strictly within Width columns:
      rung(12) + bar(14) + value/%(23) + ' ' + prov(1) + ' ' + +/-(17) + ' ' + keeper(ash).
    Inputs:
      Rung [hashtable] - rung record from Build-LadderData.
      Width [int] - target terminal width in columns (default 100).
      IncludeSubLine [bool] - include optional sunrise/new-moon/solstice/alt-decade line.
    Outputs:
      Array of ScreenLine hashtables bounded to Width columns.
    Units:
      Column widths in characters.
    #>
    param(
        [Parameter(Mandatory = $true)]$Rung,
        [int]$Width = 100,
        [bool]$IncludeSubLine = $true
    )

    # Clarity pass: 12 columns so full unit names fit ('millisecond' is 11); value column is 23
    # (max value text is 22 chars) and prov uses 1 space on each side so the fixed prefix is 70
    # columns, leaving 30 columns for keeper ('oldest meteorite grains (U-Pb)' is 30 chars).
    $rungColWidth = 12
    $valueColWidth = 23
    $uncColWidth = 17

    $rungLabel = [string]$Rung.name
    if ($rungLabel.Length -gt ($rungColWidth - 1)) {
        $rungLabel = $rungLabel.Substring(0, $rungColWidth - 1)
    }
    $paddedRung = $rungLabel.PadRight($rungColWidth)

    # The banner above the rock rungs already says there is no end and so no %; no '(--)' per row.
    $rawValueText = [string]$Rung.valueText
    if ($rawValueText.Length -gt $valueColWidth) {
        $rawValueText = $rawValueText.Substring(0, $valueColWidth)
    }
    $paddedValue = $rawValueText.PadRight($valueColWidth)

    $provText = [string]$Rung.provenance
    $uncRawText = [string]$Rung.uncertaintyText
    if ($uncRawText.Length -gt $uncColWidth) {
        $uncRawText = $uncRawText.Substring(0, $uncColWidth)
    }
    $paddedUnc = $uncRawText.PadRight($uncColWidth)

    # Fixed prefix length: 12 + 14 + 23 + 1 + 1 + 1 + 17 + 1 = 70 columns; remaining columns hold keeper.
    $keeperMaxWidth = [Math]::Max(0, $Width - 70)
    $keeperText = [string]$Rung.keeper
    if ($keeperText.Length -gt $keeperMaxWidth) {
        $keeperText = $keeperText.Substring(0, $keeperMaxWidth)
    }

    $rowSpans = New-Object System.Collections.Generic.List[object]
    if ($Rung.id -eq 'second') {
        $rowSpans.Add((New-TangoScreenSpan -Text $paddedRung -Ink 'ember'))
    } else {
        $rowSpans.Add((New-TangoScreenSpan -Text $paddedRung -Ink 'bone'))
    }
    foreach ($barSpan in (Format-FractionClockLadderBarSpans -Rung $Rung)) {
        $rowSpans.Add($barSpan)
    }
    if ($Rung.group -eq 'shorter') {
        $rowSpans.Add((New-TangoScreenSpan -Text $paddedValue -Ink 'bone'))
    } elseif ($Rung.id -eq 'second') {
        $rowSpans.Add((New-TangoScreenSpan -Text $paddedValue -Ink 'ember'))
    } else {
        $rowSpans.Add((New-TangoScreenSpan -Text $paddedValue -Ink 'bone'))
    }
    $rowSpans.Add((New-TangoScreenSpan -Text (' ' + $provText + ' ') -Ink 'ash'))
    $rowSpans.Add((New-TangoScreenSpan -Text ($paddedUnc + ' ') -Ink 'plum-text'))
    if (-not [string]::IsNullOrEmpty($keeperText)) {
        # Use ash (#8A7C73) rather than dim (#5C4A42) so readable keeper text meets 4.5:1 contrast.
        $rowSpans.Add((New-TangoScreenSpan -Text $keeperText -Ink 'ash'))
    }

    $lines = New-Object System.Collections.Generic.List[object]
    $lines.Add((New-TangoScreenLine -Spans $rowSpans.ToArray()))

    if ($IncludeSubLine -and -not [string]::IsNullOrWhiteSpace([string]$Rung.detailNote)) {
        $showSub = $false
        # The period's 'no uncertainty given' now sits in its +- column, so it has no sub-line.
        if ($Rung.id -in @('day', 'month', 'year', 'decade', 'universe')) {
            $showSub = $true
        }
        if ($showSub) {
            $subIndent = ' ' * $rungColWidth
            $subText = $subIndent + [string]$Rung.detailNote
            if ($subText.Length -gt $Width) {
                $subText = $subText.Substring(0, $Width)
            }
            $lines.Add((New-TangoScreenLine -Text $subText -Ink 'ash'))
        }
    }

    if ($IncludeSubLine -and $Rung.id -eq 'year' -and -not [string]::IsNullOrWhiteSpace([string]$Rung.keeperNote)) {
        $subIndent = ' ' * $rungColWidth
        $maxKeeperWidth = [Math]::Max(16, $Width - $rungColWidth)
        foreach ($keeperChunk in @(Split-TangoWrapLines -Text ([string]$Rung.keeperNote) -MaxWidth $maxKeeperWidth)) {
            $lines.Add((New-TangoScreenLine -Text ($subIndent + $keeperChunk) -Ink 'ash'))
        }
    }

    return $lines.ToArray()
}

function Build-FractionClockLadderHomeBodyLines {
    <#
    What it does:
      Builds the ladder home body showing ONLY the second rung.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing ladder.secondRung.
      Width [int] - target terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables.
    Units:
      Width in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    return Format-FractionClockLadderRowLines -Rung $V2Data.ladder.secondRung -Width $Width -IncludeSubLine $false
}

function Build-FractionClockLadderShorterBodyLines {
    <#
    What it does:
      Builds the "shorter" view body: yocto at the top, milli just above the second, and
      the second at the bottom row (no calendar or cosmic rungs).
    Inputs:
      V2Data [hashtable] - canonical v2 report containing ladder.shorterRungs and secondRung.
      Width [int] - target terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables.
    Units:
      Width in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $bodyLines = New-Object System.Collections.Generic.List[object]
    foreach ($shorterRung in @($V2Data.ladder.shorterRungs)) {
        foreach ($rowLine in (Format-FractionClockLadderRowLines -Rung $shorterRung -Width $Width -IncludeSubLine $false)) {
            $bodyLines.Add($rowLine)
        }
    }
    foreach ($secondLine in (Format-FractionClockLadderRowLines -Rung $V2Data.ladder.secondRung -Width $Width -IncludeSubLine $false)) {
        $bodyLines.Add($secondLine)
    }
    return $bodyLines.ToArray()
}

function Build-FractionClockLadderLongerBodyLines {
    <#
    What it does:
      Builds the "longer" view body: the second at the top row, minute .. millennium below,
      handover line, and Meghalayan .. universe at the bottom (no sub-second rungs).
    Inputs:
      V2Data [hashtable] - canonical v2 report containing ladder.secondRung, longerRungs, handover.
      Width [int] - target terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables.
    Units:
      Width in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $ruleGlyph = $Script:TangoScreenGlyph.Rule
    $ladderData = $V2Data.ladder
    $bodyLines = New-Object System.Collections.Generic.List[object]

    foreach ($secondLine in (Format-FractionClockLadderRowLines -Rung $ladderData.secondRung -Width $Width -IncludeSubLine $false)) {
        $bodyLines.Add($secondLine)
    }

    foreach ($longerRung in @($ladderData.longerRungs)) {
        if ($longerRung.id -eq $ladderData.handover.beforeRungId) {
            $handoverLabel = "$ruleGlyph$ruleGlyph $($ladderData.handover.description) "
            # Never force a 2-char tail when fewer than 2 columns remain, or the divider wraps an orphan rule glyph.
            $tailLength = $Width - $handoverLabel.Length
            if ($handoverLabel.Length -ge $Width) {
                $handoverText = $handoverLabel.Substring(0, $Width)
                $bodyLines.Add((New-TangoScreenLine -Text $handoverText -Ink 'plum-text'))
            } else {
                $bodyLines.Add((New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text "$ruleGlyph$ruleGlyph " -Ink 'dim'),
                    (New-TangoScreenSpan -Text "$($ladderData.handover.description) " -Ink 'plum-text'),
                    (New-TangoScreenSpan -Text ($ruleGlyph * $tailLength) -Ink 'dim')
                )))
            }
        }
        foreach ($rowLine in (Format-FractionClockLadderRowLines -Rung $longerRung -Width $Width -IncludeSubLine $true)) {
            $bodyLines.Add($rowLine)
        }
    }

    return $bodyLines.ToArray()
}

function Build-FractionClockAllOfTimeLines {
    <#
    What it does:
      Builds the single-line log ruler from 1 ys (10^-24 s) to the universe's age (13.787 Ga),
      with '--' outside both bounds (left of Z boson lifetime, older than universe) and marks
      at live +- and 1 s.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing ladder.allOfTime.
      Width [int] - target terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables bounded to Width columns.
    Units:
      Logarithmic seconds (log10 s) mapped to terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $allTime = $V2Data.ladder.allOfTime
    $ruleGlyph = $Script:TangoScreenGlyph.Rule
    $trueMarkGlyph = $Script:TangoScreenGlyph.TrueMark
    $dotGlyph = $Script:TangoScreenGlyph.Dot

    $leftGuard = '-- '
    $rightGuard = ' --'
    $indent = '  '
    $rulerSpan = [Math]::Max(30, $Width - $indent.Length - $leftGuard.Length - $rightGuard.Length - 4)

    $oneSecondCol = [int][Math]::Round([double]$allTime.oneSecondNormalized * [double]($rulerSpan - 1), 0, [System.MidpointRounding]::AwayFromZero)
    $oneSecondCol = [Math]::Max(0, [Math]::Min($rulerSpan - 1, $oneSecondCol))

    $liveUncCol = $null
    if ($null -ne $allTime.liveUncNormalized) {
        $liveUncCol = [int][Math]::Round([double]$allTime.liveUncNormalized * [double]($rulerSpan - 1), 0, [System.MidpointRounding]::AwayFromZero)
        $liveUncCol = [Math]::Max(0, [Math]::Min($rulerSpan - 1, $liveUncCol))
    }

    # Build ruler cells: base rule, verdigris 1 s tick, ember live +- dot.
    $cells = New-Object object[] $rulerSpan
    for ($i = 0; $i -lt $rulerSpan; $i++) {
        $cells[$i] = @{ ch = $ruleGlyph; ink = 'dim' }
    }
    $cells[$oneSecondCol] = @{ ch = $trueMarkGlyph; ink = 'verdigris' }
    if ($null -ne $liveUncCol) {
        $cells[$liveUncCol] = @{ ch = $dotGlyph; ink = 'ember' }
    }

    $trackSpans = New-Object System.Collections.Generic.List[object]
    $trackSpans.Add((New-TangoScreenSpan -Text $indent -Ink 'ash'))
    $trackSpans.Add((New-TangoScreenSpan -Text $leftGuard -Ink 'ash'))
    $trackSpans.Add((New-TangoScreenSpan -Text $trueMarkGlyph -Ink 'verdigris'))

    $currentInk = [string]$cells[0].ink
    $currentText = [string]$cells[0].ch
    for ($i = 1; $i -lt $rulerSpan; $i++) {
        $nextInk = [string]$cells[$i].ink
        if ($nextInk -eq $currentInk) {
            $currentText += [string]$cells[$i].ch
        } else {
            $trackSpans.Add((New-TangoScreenSpan -Text $currentText -Ink $currentInk))
            $currentInk = $nextInk
            $currentText = [string]$cells[$i].ch
        }
    }
    $trackSpans.Add((New-TangoScreenSpan -Text $currentText -Ink $currentInk))
    $trackSpans.Add((New-TangoScreenSpan -Text $trueMarkGlyph -Ink 'verdigris'))
    $trackSpans.Add((New-TangoScreenSpan -Text $rightGuard -Ink 'ash'))

    # Endpoint scale row: '1 ys' under left edge, '1 s' under 1 s tick, '13.787 Ga' under right edge.
    $totalScaleWidth = $indent.Length + $leftGuard.Length + 1 + $rulerSpan + 1 + $rightGuard.Length
    $scaleChars = New-Object char[] $totalScaleWidth
    for ($i = 0; $i -lt $totalScaleWidth; $i++) {
        $scaleChars[$i] = [char]' '
    }
    $leftTickOffset = $indent.Length + $leftGuard.Length
    $rightTickOffset = $leftTickOffset + 1 + $rulerSpan
    $oneSecOffset = $leftTickOffset + 1 + $oneSecondCol

    $leftScaleLabel = '1 ys'
    for ($i = 0; $i -lt $leftScaleLabel.Length -and ($leftTickOffset + $i) -lt $totalScaleWidth; $i++) {
        $scaleChars[$leftTickOffset + $i] = $leftScaleLabel[$i]
    }
    $midScaleLabel = '1 s'
    $midStart = [Math]::Max($leftTickOffset + $leftScaleLabel.Length + 1, $oneSecOffset - 1)
    for ($i = 0; $i -lt $midScaleLabel.Length -and ($midStart + $i) -lt $totalScaleWidth; $i++) {
        $scaleChars[$midStart + $i] = $midScaleLabel[$i]
    }
    $rightScaleLabel = '13.787 Ga'
    $rightStart = [Math]::Max($midStart + $midScaleLabel.Length + 1, $rightTickOffset - $rightScaleLabel.Length + 1)
    for ($i = 0; $i -lt $rightScaleLabel.Length -and ($rightStart + $i) -lt $totalScaleWidth; $i++) {
        $scaleChars[$rightStart + $i] = $rightScaleLabel[$i]
    }

    $lines = New-Object System.Collections.Generic.List[object]
    $lines.Add((New-TangoScreenLine -Text ((-join $scaleChars).TrimEnd()) -Ink 'ash'))
    $lines.Add((New-TangoScreenLine -Spans $trackSpans.ToArray()))

    if ($null -ne $liveUncCol) {
        $uncOffset = $leftTickOffset + 1 + $liveUncCol
        $uncMarkerText = [string]$allTime.liveUncText
        $uncStart = [Math]::Max($leftTickOffset, [Math]::Min($Width - $uncMarkerText.Length, $uncOffset - [int][Math]::Floor($uncMarkerText.Length / 2)))
        $lines.Add((New-TangoScreenLine -Text ((' ' * $uncStart) + $uncMarkerText) -Ink 'ember'))
    }

    $lines.Add((New-TangoScreenLine -Text ''))
    $lines.Add((New-TangoScreenLine -Spans @(
        (New-TangoScreenSpan -Text '  shorter than 1 ys ' -Ink 'ash'),
        (New-TangoScreenSpan -Text '-- ' -Ink 'bone'),
        (New-TangoScreenSpan -Text "(not drawn; $($allTime.leftBoundReason); PDG 2024)" -Ink 'ash')
    )))
    $lines.Add((New-TangoScreenLine -Spans @(
        (New-TangoScreenSpan -Text ('  your ' + $Script:TangoScreenGlyph.PlusMinus + '            ') -Ink 'ash'),
        (New-TangoScreenSpan -Text ([string]$allTime.liveUncText) -Ink 'ember')
    )))
    $lines.Add((New-TangoScreenLine -Spans @(
        (New-TangoScreenSpan -Text '  one second        ' -Ink 'ash'),
        (New-TangoScreenSpan -Text '1 s ' -Ink 'verdigris'),
        (New-TangoScreenSpan -Text '(10^0 s: the middle of the scale, not the middle of time)' -Ink 'ash')
    )))
    $lines.Add((New-TangoScreenLine -Spans @(
        (New-TangoScreenSpan -Text '  over 13.787 Ga    ' -Ink 'ash'),
        (New-TangoScreenSpan -Text '-- ' -Ink 'bone'),
        (New-TangoScreenSpan -Text "($($allTime.rightBoundReason))" -Ink 'ash')
    )))

    return $lines.ToArray()
}

function Build-FractionClockLadderPlainBodyLines {
    <#
    What it does:
      Builds the -Plain projection for the ladder: labelled shorter list, then labelled
      longer list, then labelled all-of-time log ruler.
    Inputs:
      V2Data [hashtable] - canonical v2 report.
      Width [int] - fixed column width (default 100).
    Outputs:
      Array of ScreenLine hashtables bounded to Width columns.
    Units:
      Width in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $ruleGlyph = $Script:TangoScreenGlyph.Rule
    $bodyLines = New-Object System.Collections.Generic.List[object]

    $shorterTitle = "$ruleGlyph$ruleGlyph SHORTER THAN A SECOND "
    $bodyLines.Add((New-TangoScreenLine -Text ($shorterTitle + ($ruleGlyph * [Math]::Max(2, $Width - $shorterTitle.Length))) -Ink 'ash'))
    foreach ($line in (Build-FractionClockLadderShorterBodyLines -V2Data $V2Data -Width $Width)) {
        $bodyLines.Add($line)
    }

    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $longerTitle = "$ruleGlyph$ruleGlyph LONGER THAN A SECOND "
    $bodyLines.Add((New-TangoScreenLine -Text ($longerTitle + ($ruleGlyph * [Math]::Max(2, $Width - $longerTitle.Length))) -Ink 'ash'))
    foreach ($line in (Build-FractionClockLadderLongerBodyLines -V2Data $V2Data -Width $Width)) {
        $bodyLines.Add($line)
    }

    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $allTitle = "$ruleGlyph$ruleGlyph ALL OF TIME (1 ys TO 13.787 Ga) "
    $bodyLines.Add((New-TangoScreenLine -Text ($allTitle + ($ruleGlyph * [Math]::Max(2, $Width - $allTitle.Length))) -Ink 'ash'))
    foreach ($line in (Build-FractionClockAllOfTimeLines -V2Data $V2Data -Width $Width)) {
        $bodyLines.Add($line)
    }

    return $bodyLines.ToArray()
}

function Show-FractionClockLadderTransition {
    <#
    What it does:
      Plays a brief (~300 ms, 5-step) stepped fall/rise animation of the second's row
      leaving a brief plum residue mark on its previous row. Skipped in -Plain, -NoAnim,
      and redirected output.
    Inputs:
      Direction [string] - 'shorter' (fall down) or 'longer' (rise up).
      SecondRowText [string] - plain text of the second row to step across rows.
      Width [int] - console width in columns (default 100).
      Plain [switch] - skip animation completely.
      NoAnim [switch] - emit zero sleep (instant).
      ForceRender [switch] - allow testing frame sequence when stdout is redirected.
      FrameWriter [scriptblock or null] - test sink receiving step records (row, text).
    Outputs:
      Ordered hashtable: shown [bool], skipped [bool], elapsedMs [int64 ms], direction.
    Units:
      Frame duration and elapsedMs in milliseconds (ms); positions in terminal rows.
    #>
    param(
        [Parameter(Mandatory = $true)][ValidateSet('shorter', 'longer')][string]$Direction,
        [string]$SecondRowText = 'second',
        [int]$Width = 100,
        [switch]$Plain,
        [switch]$NoAnim,
        [switch]$ForceRender,
        [scriptblock]$FrameWriter = $null
    )

    if ($Plain) {
        return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0; direction = $Direction }
    }
    if (-not $ForceRender) {
        try {
            if ([Console]::IsOutputRedirected) {
                return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0; direction = $Direction }
            }
        } catch {
            return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0; direction = $Direction }
        }
    }
    if ($NoAnim -and $null -eq $FrameWriter) {
        return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0; direction = $Direction }
    }

    $transitionStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
    if ($ForceRender -and $null -ne $FrameWriter) {
        $canReadConsole = $false
    } else {
        $canReadConsole = Test-TangoConsoleInputAvailable
    }
    $pacingEnabled = (-not $NoAnim)

    $escapeChar = [char]27
    # 5 stepped rows x 60 ms = 300 ms total; fall steps 4->12 (down), rise steps 12->4 (up).
    $rowSequence = if ($Direction -eq 'shorter') { @(4, 6, 8, 10, 12) } else { @(12, 10, 8, 6, 4) }
    $clippedRow = if ($SecondRowText.Length -gt $Width) { $SecondRowText.Substring(0, $Width) } else { $SecondRowText }
    $residueMark = ([string][char]0x2500) * [Math]::Min(24, $Width)
    $wasSkipped = $false
    $previousRow = $null

    foreach ($rowPos in $rowSequence) {
        if ($null -ne $FrameWriter) {
            & $FrameWriter ([ordered]@{ row = $rowPos; text = $clippedRow; direction = $Direction })
        } else {
            if ($null -ne $previousRow) {
                $residueStyled = Format-TangoInk -Text $residueMark -Ink 'plum-text' -ColorEnabled:$colorEnabled
                [Console]::Write("$escapeChar[${previousRow};1H$residueStyled" + (' ' * [Math]::Max(0, $Width - $residueMark.Length)))
            }
            $activeStyled = Format-TangoInk -Text $clippedRow -Ink 'ember' -ColorEnabled:$colorEnabled
            [Console]::Write("$escapeChar[${rowPos};1H$activeStyled")
        }
        $previousRow = $rowPos
        if ($pacingEnabled) {
            $keyPressed = Wait-TangoPaceOrSkip -PaceMs 60 -CanReadConsole $canReadConsole
            if ($keyPressed) {
                $wasSkipped = $true
                break
            }
        }
    }

    $transitionStopwatch.Stop()
    return [ordered]@{
        shown     = $true
        skipped   = $wasSkipped
        elapsedMs = [int64]$transitionStopwatch.ElapsedMilliseconds
        direction = $Direction
    }
}

function Build-FractionClockLadderScreen {
    <#
    What it does:
      Builds the interactive "the ladder" Screen (home shows ONLY the second) along with its
      three exclusive sub-views ('shorter', 'longer', 'all') and fall/rise transition hook.
      Each view has its own 'what you are looking at' line and view-accurate footer.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing ladder data.
      Width [int] - target terminal width in columns (default 100).
      BodyResolver [scriptblock or null] - optional async resolver when live SNTP runs in background.
    Outputs:
      Screen hashtable with id 'the-ladder', subViews ('shorter', 'longer', 'all'), and onTransition.
    Units:
      Width in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100,
        [scriptblock]$BodyResolver = $null
    )

    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $homeData = $V2Data.home
    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionString = [string]$V2Data.version
    } else {
        $versionString = Get-FractionClockVersion
    }

    $ladderWhyItems = @(
        [ordered]@{ label = 'shorter rungs'; reason = 'unit counts fitting inside live +- uncertainty'; source = 'si-prefix'; provenance = 'C' },
        [ordered]@{ label = 'calendar rungs'; reason = 'wall-clock elapsed from local midnight, plus NOAA sun and Meeus moon/solstice'; source = 'noaa+meeus'; provenance = 'C' },
        [ordered]@{ label = 'rock & cosmos'; reason = 'geologic boundaries (b2k/Ma), CAI solar age, and Planck 2018 universe age'; source = 'shared/data/ladder-rungs.json'; provenance = 'S' },
        [ordered]@{ label = 'all of time'; reason = 'log10 ruler 1 ys .. 13.787 Ga; left of Z boson and older than universe are --'; source = 'pdg2024+planck2018'; provenance = 'S' }
    )

    $shorterLines = Build-FractionClockLadderShorterBodyLines -V2Data $V2Data -Width $Width
    $longerLines = Build-FractionClockLadderLongerBodyLines -V2Data $V2Data -Width $Width
    $allLines = Build-FractionClockAllOfTimeLines -V2Data $V2Data -Width $Width
    $deepPageScreens = Build-FractionClockAllDeepPages -V2Data $V2Data -Width $Width

    $shorterScreen = New-TangoScreen `
        -Id 'the-ladder-shorter' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' the ladder ' + $midDotGlyph + ' shorter') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt 'sub-second timescales above your live uncertainty (milli just above the second, yocto at the top)' `
        -Lines $shorterLines `
        -Footer 'up/down select   enter deep page   a all of time   b back   ? why   q done' `
        -WhyItems $ladderWhyItems `
        -AllowFix $false `
        -SelectableRungIds @('yocto', 'zepto', 'atto', 'femto', 'pico', 'nano', 'micro', 'milli', 'second') `
        -DefaultSelectedRungId 'second'

    $longerScreen = New-TangoScreen `
        -Id 'the-ladder-longer' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' the ladder ' + $midDotGlyph + ' longer') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt 'timescales from the second up to the universe (calendar, rock, and cosmos)' `
        -Lines $longerLines `
        -Footer 'up/down select   enter deep page   a all of time   b back   ? why   q done' `
        -WhyItems $ladderWhyItems `
        -AllowFix $false `
        -SelectableRungIds @('second', 'minute', 'hour', 'day', 'week', 'month', 'year', 'decade', 'century', 'millennium', 'age', 'epoch', 'period', 'era', 'eon', 'gigayear', 'universe') `
        -DefaultSelectedRungId 'second'

    $allScreen = New-TangoScreen `
        -Id 'the-ladder-all' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' all of time') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt "all of time on one log ruler from 1 ys to the universe's age" `
        -Lines $allLines `
        -Footer 'b back   ? why   q done' `
        -WhyItems $ladderWhyItems `
        -AllowFix $false

    if ($null -ne $BodyResolver) {
        $homeLadderLines = @((New-TangoScreenLine -Resolve $BodyResolver))
    } else {
        $homeLadderLines = Build-FractionClockLadderHomeBodyLines -V2Data $V2Data -Width $Width
    }

    $secondHomeLines = @(Build-FractionClockLadderHomeBodyLines -V2Data $V2Data -Width $Width)
    $secondRowPlain = @(Format-TangoScreenLine -Line $secondHomeLines[0] -Width $Width)[0]
    $transitionCallback = {
        param($directionName, $plainFlag, $noAnimFlag)
        $null = Show-FractionClockLadderTransition `
            -Direction $directionName `
            -SecondRowText $secondRowPlain `
            -Width $Width `
            -Plain:([bool]$plainFlag) `
            -NoAnim:([bool]$noAnimFlag)
    }.GetNewClosure()

    $subViewsMap = [ordered]@{
        shorter = $shorterScreen
        longer  = $longerScreen
        all     = $allScreen
    }

    return New-TangoScreen `
        -Id 'the-ladder' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' the ladder') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt 'the second where now sits; enter for its deep page, down/[ for shorter, up/] for longer, or a for all of time' `
        -Lines $homeLadderLines `
        -Footer 'enter deep page   down/[ shorter   up/] longer   a all of time   b back   ? why   q done' `
        -WhyItems $ladderWhyItems `
        -SubViews $subViewsMap `
        -OnTransition $transitionCallback `
        -AllowFix $false `
        -DeepPages $deepPageScreens
}

function Build-FractionClockLadderPlainScreen {
    <#
    What it does:
      Builds the -Plain ladder Screen printing the labelled shorter list, then the labelled
      longer list, then the labelled all-of-time ruler.
    Inputs:
      V2Data [hashtable] - canonical v2 report containing ladder data.
      Width [int] - fixed terminal width in columns (default 100).
    Outputs:
      Screen hashtable ready for Render-TangoScreen -Plain.
    Units:
      Width in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )

    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $homeData = $V2Data.home
    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionString = [string]$V2Data.version
    } else {
        $versionString = Get-FractionClockVersion
    }

    $plainLines = Build-FractionClockLadderPlainBodyLines -V2Data $V2Data -Width $Width
    return New-TangoScreen `
        -Id 'the-ladder-plain' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' the ladder') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt '25 time units, yoctosecond to universe, and where now sits in each' `
        -Lines $plainLines `
        -Footer 'b back   q done' `
        -AllowFix $false
}

function Build-FractionClockFixScreen {
    <#
    What it does:
      Builds the read-only "fix it" Screen explaining how the user can run w32tm /resync
      or chronyc makestep themselves without ever modifying system time.
    Inputs:
      V2Data [hashtable] - canonical v2 report supplying version and header localTime.
    Outputs:
      Screen hashtable with id 'fix-it' and footer 'b back   q done'.
    Units:
      None.
    #>
    param([Parameter(Mandatory = $true)]$V2Data)

    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    $homeData = $V2Data.home
    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionString = [string]$V2Data.version
    } else {
        $versionString = Get-FractionClockVersion
    }

    $adviceLines = @(
        (New-TangoScreenLine -Text 'fraction clock is strictly read-only and never alters your system clock.' -Ink 'bone'),
        (New-TangoScreenLine -Text ''),
        (New-TangoScreenLine -Text 'on windows, w32tm /resync requires an administrator terminal:' -Ink 'ash'),
        (New-TangoScreenLine -Text '  1. open windows terminal or command prompt as administrator' -Ink 'bone'),
        (New-TangoScreenLine -Text '  2. run: w32tm /resync' -Ink 'ember'),
        (New-TangoScreenLine -Text '  or open settings > time & language > date & time > sync now' -Ink 'ash'),
        (New-TangoScreenLine -Text ''),
        (New-TangoScreenLine -Text 'on linux (raspberry pi), ask first and run:' -Ink 'ash'),
        (New-TangoScreenLine -Text '  sudo chronyc makestep   (or: sudo timedatectl set-ntp true)' -Ink 'bone'),
        (New-TangoScreenLine -Text ''),
        (New-TangoScreenLine -Text 'nothing has been changed; ask before running any resync command.' -Ink 'ash')
    )

    return New-TangoScreen `
        -Id 'fix-it' `
        -Title ("fraction clock $versionString " + $midDotGlyph + ' fix it') `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt 'how to resync your laptop clock safely (read-only advice only)' `
        -Lines $adviceLines `
        -Footer 'b back   q done'
}

function Show-FractionClockLogoDrop {
    <#
    What it does:
      Renders the brief (~1 s), skippable opening t>s logo drop on soot ground. Never runs
      under -Plain or redirected console output.
    Inputs:
      Version [string] - app semver shown beneath the t>s mark.
      Width [int] - console width in columns (default 100).
      Height [int] - console height in rows (default 34).
      Plain [switch] - disable logo drop completely.
      NoAnim [switch] - emit all frames immediately with zero sleep.
      ForceRender [switch] - allow testing frame sequence when stdout is redirected.
      FrameWriter [scriptblock or null] - test sink capturing plain frame strings.
    Outputs:
      Ordered hashtable: shown [bool], skipped [bool], elapsedMs [int64 ms].
    Units:
      Width/Height in columns/rows; frame pacing and elapsedMs in milliseconds (ms).
    #>
    param(
        [string]$Version = '',
        [int]$Width = 100,
        [int]$Height = 34,
        [switch]$Plain,
        [switch]$NoAnim,
        [switch]$ForceRender,
        [scriptblock]$FrameWriter = $null
    )

    if ($Plain) {
        return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0 }
    }
    if (-not $ForceRender) {
        try {
            if ([Console]::IsOutputRedirected) {
                return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0 }
            }
        } catch {
            return [ordered]@{ shown = $false; skipped = $false; elapsedMs = 0 }
        }
    }

    $logoStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
    if ($ForceRender -and $null -ne $FrameWriter) {
        $canReadConsole = $false
    } else {
        $canReadConsole = Test-TangoConsoleInputAvailable
    }
    $pacingEnabled = (-not $NoAnim)

    $escapeChar = [char]27
    $triangleGlyph = [string][char]0x25B8
    $midDotGlyph = $Script:TangoScreenGlyph.MidDot
    if ([string]::IsNullOrWhiteSpace($Version)) {
        $subtitleText = "tangoSHELL $midDotGlyph fraction clock"
    } else {
        $subtitleText = "tangoSHELL $midDotGlyph fraction clock $Version"
    }

    $safeWidth = [Math]::Max(24, $Width)
    $safeHeight = [Math]::Max(8, $Height)
    $logoRow = [Math]::Max(1, [int][Math]::Floor($safeHeight / 2) - 1)
    $logoCol = [Math]::Max(1, [int][Math]::Floor(($safeWidth - 3) / 2) + 1)
    $subtitleRow = $logoRow + 2
    $subtitleCol = [Math]::Max(1, [int][Math]::Floor(($safeWidth - $subtitleText.Length) / 2) + 1)

    $emitFrame = {
        param([int]$Row, [int]$Col, [string]$StyledText, [string]$PlainText)
        if ($null -ne $FrameWriter) {
            & $FrameWriter $PlainText
            return
        }
        if ($colorEnabled) {
            [Console]::Write("$escapeChar[${Row};${Col}H$StyledText")
        } else {
            [Console]::Write("$escapeChar[${Row};${Col}H$PlainText")
        }
    }

    $tEmber = Format-TangoInk -Text 't' -Ink 'ember' -ColorEnabled:$colorEnabled
    $triEmber = Format-TangoInk -Text $triangleGlyph -Ink 'ember' -ColorEnabled:$colorEnabled
    $triDim = Format-TangoInk -Text $triangleGlyph -Ink 'dim' -ColorEnabled:$colorEnabled
    $sEmber = Format-TangoInk -Text 's' -Ink 'ember' -ColorEnabled:$colorEnabled
    $subtitleAsh = Format-TangoInk -Text $subtitleText -Ink 'ash' -ColorEnabled:$colorEnabled

    if ($null -eq $FrameWriter) {
        if ($colorEnabled) {
            # Paint full-screen soot ground (#0E0B0A = RGB 14, 11, 10) and hide cursor during the drop.
            $bgSootEscape = "$escapeChar[48;2;14;11;10m"
            [Console]::Write("$bgSootEscape$escapeChar[2J$escapeChar[H$escapeChar[?25l")
        } else {
            [Console]::Write("$escapeChar[2J$escapeChar[H")
        }
    }

    $wasSkipped = $false
    try {
        # Six-step 1030 ms cadence: t -> t> -> t>s -> single tick pulse -> t>s -> subtitle hold.
        $animationSteps = @(
            @{ row = $logoRow; col = $logoCol; styled = $tEmber; plain = 't'; ms = 150 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $triEmber); plain = ('t' + $triangleGlyph); ms = 150 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $triEmber + $sEmber); plain = ('t' + $triangleGlyph + 's'); ms = 150 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $triDim + $sEmber); plain = ('t' + $triangleGlyph + 's (tick)'); ms = 100 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $triEmber + $sEmber); plain = ('t' + $triangleGlyph + 's'); ms = 80 },
            @{ row = $subtitleRow; col = $subtitleCol; styled = $subtitleAsh; plain = $subtitleText; ms = 400 }
        )

        foreach ($frameStep in $animationSteps) {
            & $emitFrame $frameStep.row $frameStep.col $frameStep.styled $frameStep.plain
            if ($pacingEnabled) {
                $keyPressed = Wait-TangoPaceOrSkip -PaceMs $frameStep.ms -CanReadConsole $canReadConsole
                if ($keyPressed) {
                    $wasSkipped = $true
                    break
                }
            }
        }
    } finally {
        if ($null -eq $FrameWriter) {
            if ($colorEnabled) {
                [Console]::Write("$escapeChar[0m$escapeChar[?25h")
            }
            try {
                [Console]::Clear()
            } catch {
                # Ignore console clear failures on non-interactive handles.
            }
        }
    }

    $logoStopwatch.Stop()
    return [ordered]@{
        shown     = $true
        skipped   = $wasSkipped
        elapsedMs = [int64]$logoStopwatch.ElapsedMilliseconds
    }
}
