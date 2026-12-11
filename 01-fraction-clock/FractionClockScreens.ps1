# 01-fraction-clock/FractionClockScreens.ps1
# TangoSHELL v2 screens for 01-fraction-clock: Home (with offset ruler), How We Know, and read-only Fix-it.
# Strictly read-only and 7-bit ASCII; compatible with Windows PowerShell 5.1 and PowerShell 7.

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoShell.ps1')
}
if (-not (Get-Command New-TangoScreen -ErrorAction SilentlyContinue)) {
    $repoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $repoRoot 'shared') 'TangoScreen.ps1')
}

$Script:FractionClockScreensDir = $PSScriptRoot

function Get-FractionClockVersion {
    <# Reads the single-source semver string from 01-fraction-clock/VERSION (or '--' if absent). #>
    $verPath = Join-Path $Script:FractionClockScreensDir 'VERSION'
    if (-not (Test-Path -LiteralPath $verPath)) { return '--' }
    $raw = [System.IO.File]::ReadAllText($verPath, [System.Text.Encoding]::ASCII).Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) { return '--' }
    return $raw
}

function Select-FractionClockRulerHalfSpan {
    <# Picks the smallest 1-2-5 half-span in seconds >= (|OffsetSec| + UncertaintySec) / 0.80, floor 0.05 s. #>
    param(
        [double]$OffsetSec,
        [double]$UncertaintySec = 0.0
    )
    $need = ([Math]::Abs($OffsetSec) + [Math]::Max(0.0, $UncertaintySec)) / 0.80
    if ($need -le 0.05) { return 0.05 }

    $decade = 0.01
    while ($decade -le 1e12) {
        foreach ($m in @(1.0, 2.0, 5.0)) {
            $cand = $m * $decade
            if ($cand -ge 0.05 -and $cand -ge $need) {
                return $cand
            }
        }
        $decade *= 10.0
    }
    return $need
}

function Format-FractionClockRulerScaleLabel {
    <# Formats a 1-2-5 ruler endpoint label cleanly in seconds (e.g. -0.5 s, +0.5 s, -2 s). #>
    param([double]$Seconds)
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Seconds -eq 0.0) { return '0' }
    $sign = if ($Seconds -lt 0.0) { '-' } else { '+' }
    $abs = [Math]::Abs($Seconds)
    if ($abs -ge 1.0) {
        $rounded = [Math]::Round($abs, 2, [System.MidpointRounding]::AwayFromZero)
        return "$sign$($rounded.ToString('0.##', $inv)) s"
    }
    $rounded = [Math]::Round($abs, 3, [System.MidpointRounding]::AwayFromZero)
    return "$sign$($rounded.ToString('0.###', $inv)) s"
}

function Build-FractionClockRuler {
    <# Builds the ~51-cell horizontal offset ruler with true-time mark, laptop dot, +- bar, and collision-safe labels. #>
    param(
        $OffsetSec = $null,
        $UncertaintySec = $null,
        [int]$RulerWidth = 51,
        [string]$OfflineReason = 'offline',
        [int]$Indent = 4
    )
    if ($RulerWidth -lt 15) { $RulerWidth = 15 }
    if (($RulerWidth % 2) -eq 0) { $RulerWidth++ }
    $centerCol = [int][Math]::Floor($RulerWidth / 2)
    $pad = ' ' * $Indent

    $gRule = $Script:TangoScreenGlyph.Rule
    $gBar = $Script:TangoScreenGlyph.Bar
    $gTrue = $Script:TangoScreenGlyph.TrueMark
    $gDot = $Script:TangoScreenGlyph.Dot

    if ($null -eq $OffsetSec) {
        $leftDash = $gRule * $centerCol
        $rightDash = $gRule * ($RulerWidth - 1 - $centerCol)
        $trackSpans = @(
            (New-TangoScreenSpan -Text $pad -Ink 'ash'),
            (New-TangoScreenSpan -Text $leftDash -Ink 'dim'),
            (New-TangoScreenSpan -Text $gTrue -Ink 'verdigris'),
            (New-TangoScreenSpan -Text $rightDash -Ink 'dim')
        )
        $scaleChars = New-Object char[] $RulerWidth
        for ($i = 0; $i -lt $RulerWidth; $i++) { $scaleChars[$i] = [char]' ' }
        $scaleChars[$centerCol] = [char]'0'
        $scaleLine = New-TangoScreenLine -Text ($pad + (-join $scaleChars)) -Ink 'ash'

        $lblChars = New-Object char[] ($RulerWidth + 32)
        for ($i = 0; $i -lt $lblChars.Length; $i++) { $lblChars[$i] = [char]' ' }
        $trueLbl = 'true time'
        $tStart = [Math]::Max(0, $centerCol - [int][Math]::Floor($trueLbl.Length / 2))
        for ($i = 0; $i -lt $trueLbl.Length; $i++) { $lblChars[$tStart + $i] = $trueLbl[$i] }
        $missNote = "-- ($OfflineReason)"
        $labelSpans = @(
            (New-TangoScreenSpan -Text ($pad + (-join $lblChars).TrimEnd() + '   ') -Ink 'verdigris'),
            (New-TangoScreenSpan -Text $missNote -Ink 'ash')
        )
        return [ordered]@{
            width       = $RulerWidth
            halfSpanSec = $null
            centerCol   = $centerCol
            laptopCol   = $null
            barStartCol = $null
            barEndCol   = $null
            hasReading  = $false
            lines       = @(
                $scaleLine,
                (New-TangoScreenLine -Spans $trackSpans),
                (New-TangoScreenLine -Spans $labelSpans)
            )
        }
    }

    $off = [double]$OffsetSec
    $unc = if ($null -ne $UncertaintySec -and [double]$UncertaintySec -gt 0.0) { [double]$UncertaintySec } else { 0.0 }
    $halfSpan = Select-FractionClockRulerHalfSpan -OffsetSec $off -UncertaintySec $unc

    # Positive offsetMs in SntpClient means server - laptop > 0 (laptop is behind/slow -> left of true time).
    $signedShift = (-1.0 * $off / $halfSpan) * [double]$centerCol
    $laptopCol = [int][Math]::Round([double]$centerCol + $signedShift)
    if ($laptopCol -lt 0) { $laptopCol = 0 }
    if ($laptopCol -gt ($RulerWidth - 1)) { $laptopCol = $RulerWidth - 1 }

    $barHalf = [int][Math]::Round(($unc / $halfSpan) * [double]$centerCol)
    $barStart = [Math]::Max(0, $laptopCol - $barHalf)
    $barEnd = [Math]::Min($RulerWidth - 1, $laptopCol + $barHalf)

    $leftLabel = Format-FractionClockRulerScaleLabel -Seconds (-1.0 * $halfSpan)
    $rightLabel = Format-FractionClockRulerScaleLabel -Seconds $halfSpan
    $scaleLineStr = New-Object char[] $RulerWidth
    for ($i = 0; $i -lt $RulerWidth; $i++) { $scaleLineStr[$i] = [char]' ' }
    for ($i = 0; $i -lt $leftLabel.Length -and $i -lt $RulerWidth; $i++) { $scaleLineStr[$i] = $leftLabel[$i] }
    $scaleLineStr[$centerCol] = [char]'0'
    $rPos = [Math]::Max(0, $RulerWidth - $rightLabel.Length)
    for ($i = 0; $i -lt $rightLabel.Length -and ($rPos + $i) -lt $RulerWidth; $i++) { $scaleLineStr[$rPos + $i] = $rightLabel[$i] }
    $scaleLine = New-TangoScreenLine -Text ($pad + (-join $scaleLineStr)) -Ink 'ash'

    $cells = New-Object object[] $RulerWidth
    for ($i = 0; $i -lt $RulerWidth; $i++) {
        $cells[$i] = @{ ch = $gRule; ink = 'dim' }
    }
    for ($i = $barStart; $i -le $barEnd; $i++) {
        $cells[$i] = @{ ch = $gBar; ink = 'plum-text' }
    }
    $cells[$centerCol] = @{ ch = $gTrue; ink = 'verdigris' }
    $cells[$laptopCol] = @{ ch = $gDot; ink = 'ember' }

    $trackSpans = New-Object System.Collections.Generic.List[object]
    $trackSpans.Add((New-TangoScreenSpan -Text $pad -Ink 'ash'))
    $curInk = [string]$cells[0].ink
    $curBuf = [string]$cells[0].ch
    for ($i = 1; $i -lt $RulerWidth; $i++) {
        $ci = [string]$cells[$i].ink
        if ($ci -eq $curInk) {
            $curBuf += [string]$cells[$i].ch
        } else {
            $trackSpans.Add((New-TangoScreenSpan -Text $curBuf -Ink $curInk))
            $curInk = $ci
            $curBuf = [string]$cells[$i].ch
        }
    }
    $trackSpans.Add((New-TangoScreenSpan -Text $curBuf -Ink $curInk))

    $youLbl = 'you'
    $trueLbl = 'true time'
    $youStart = [Math]::Max(0, [Math]::Min($RulerWidth - $youLbl.Length, $laptopCol - [int][Math]::Floor($youLbl.Length / 2)))
    $youEnd = $youStart + $youLbl.Length - 1
    $trueStart = [Math]::Max(0, [Math]::Min($RulerWidth - $trueLbl.Length, $centerCol - [int][Math]::Floor($trueLbl.Length / 2)))
    $trueEnd = $trueStart + $trueLbl.Length - 1

    $labelLines = New-Object System.Collections.Generic.List[object]
    $disjoint = ($youEnd + 1 -lt $trueStart) -or ($trueEnd + 1 -lt $youStart)
    if ($disjoint) {
        $lSpans = New-Object System.Collections.Generic.List[object]
        $lSpans.Add((New-TangoScreenSpan -Text $pad -Ink 'ash'))
        if ($youStart -lt $trueStart) {
            if ($youStart -gt 0) { $lSpans.Add((New-TangoScreenSpan -Text (' ' * $youStart) -Ink 'ash')) }
            $lSpans.Add((New-TangoScreenSpan -Text $youLbl -Ink 'ember'))
            $midGap = $trueStart - ($youEnd + 1)
            if ($midGap -gt 0) { $lSpans.Add((New-TangoScreenSpan -Text (' ' * $midGap) -Ink 'ash')) }
            $lSpans.Add((New-TangoScreenSpan -Text $trueLbl -Ink 'verdigris'))
        } else {
            if ($trueStart -gt 0) { $lSpans.Add((New-TangoScreenSpan -Text (' ' * $trueStart) -Ink 'ash')) }
            $lSpans.Add((New-TangoScreenSpan -Text $trueLbl -Ink 'verdigris'))
            $midGap = $youStart - ($trueEnd + 1)
            if ($midGap -gt 0) { $lSpans.Add((New-TangoScreenSpan -Text (' ' * $midGap) -Ink 'ash')) }
            $lSpans.Add((New-TangoScreenSpan -Text $youLbl -Ink 'ember'))
        }
        $labelLines.Add((New-TangoScreenLine -Spans $lSpans.ToArray()))
    } else {
        $labelLines.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text ($pad + (' ' * $youStart)) -Ink 'ash'),
            (New-TangoScreenSpan -Text $youLbl -Ink 'ember')
        )))
        $labelLines.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text ($pad + (' ' * $trueStart)) -Ink 'ash'),
            (New-TangoScreenSpan -Text $trueLbl -Ink 'verdigris')
        )))
    }

    $allLines = New-Object System.Collections.Generic.List[object]
    $allLines.Add($scaleLine)
    $allLines.Add((New-TangoScreenLine -Spans $trackSpans.ToArray()))
    foreach ($ll in $labelLines) { $allLines.Add($ll) }

    return [ordered]@{
        width       = $RulerWidth
        halfSpanSec = $halfSpan
        centerCol   = $centerCol
        laptopCol   = $laptopCol
        barStartCol = $barStart
        barEndCol   = $barEnd
        hasReading  = $true
        lines       = $allLines.ToArray()
    }
}

function Get-FractionClockV2Reading {
    param($Readings, [string]$Key)
    if ($null -eq $Readings) { return $null }
    foreach ($r in $Readings) {
        if ($r.key -eq $Key) { return $r }
    }
    return $null
}

function Get-FractionClockV2ProbeUncMs {
    param([Parameter(Mandatory = $true)]$Probe)
    $shortQuantumMs = 1000.0 / 65536.0
    $delayQuant = if ($null -ne $Probe.delayQuantumMs -and [double]$Probe.delayQuantumMs -gt 0.0) {
        [double]$Probe.delayQuantumMs
    } else {
        $shortQuantumMs
    }
    return [Math]::Max([double]$Probe.uncToUtcMs, [Math]::Max($delayQuant / 2.0, $shortQuantumMs))
}

function Select-FractionClockV2PrimaryProbe {
    param($Probes)
    if ($null -eq $Probes) { return $null }
    $best = $null
    $bestUnc = [double]::PositiveInfinity
    $bestStratum = [int]::MaxValue
    foreach ($p in $Probes) {
        if ($null -eq $p -or $p.status -ne 'ok') { continue }
        $u = Get-FractionClockV2ProbeUncMs -Probe $p
        $st = if ($null -ne $p.stratum) { [int]$p.stratum } else { [int]::MaxValue }
        if ($null -eq $best -or ($u -lt $bestUnc) -or ($u -eq $bestUnc -and $st -lt $bestStratum)) {
            $best = $p
            $bestUnc = $u
            $bestStratum = $st
        }
    }
    return $best
}

function Format-FractionClockV2SyncSummary {
    <# Formats the single grey crystal/sync line for Home screen without hiding disagreement. #>
    param(
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult
    )
    $w32LastSync = Get-FractionClockV2Reading -Readings $W32TimeResult.readings -Key 'last sync'
    $diaryLastSync = Get-FractionClockV2Reading -Readings $SyncDiaryResult.readings -Key 'last sync event'

    if ($null -ne $w32LastSync -and $null -ne $w32LastSync.value) {
        $text = "set $($w32LastSync.value) - running on its own crystal since"
        return [ordered]@{ text = $text; value = [string]$w32LastSync.value; reason = '' }
    }
    if ($null -ne $diaryLastSync -and $null -ne $diaryLastSync.value -and [bool]$W32TimeResult.isWindows) {
        $w32Why = if ($null -ne $w32LastSync -and -not [string]::IsNullOrWhiteSpace([string]$w32LastSync.reason)) { [string]$w32LastSync.reason } else { 'unknown' }
        $evId = if ($null -ne $SyncDiaryResult.lastSyncEventId) { [string]$SyncDiaryResult.lastSyncEventId } else { '?' }
        $text = "set $($diaryLastSync.value) (diary id $evId; w32tm $w32Why) - running on its own crystal since"
        return [ordered]@{ text = $text; value = [string]$diaryLastSync.value; reason = '' }
    }
    if (-not [bool]$W32TimeResult.isWindows) {
        return [ordered]@{ text = 'last sync -- (windows only)'; value = $null; reason = 'windows only' }
    }
    if ($null -ne $diaryLastSync -and -not [string]::IsNullOrWhiteSpace([string]$diaryLastSync.reason) -and ([string]$diaryLastSync.reason -notmatch '^no sync event in last')) {
        $r = [string]$diaryLastSync.reason
        return [ordered]@{ text = "last sync -- ($r) - running on its own crystal"; value = $null; reason = $r }
    }
    return [ordered]@{ text = 'last sync -- (never in 90 days) - running on its own crystal'; value = $null; reason = 'never in 90 days' }
}

function Build-FractionClockV2Data {
    <# Builds the canonical v2 JSON truth object plus screen metadata from collector results. #>
    param(
        [Parameter(Mandatory = $true)]$HostClockResult,
        [Parameter(Mandatory = $true)]$W32TimeResult,
        [Parameter(Mandatory = $true)]$SyncDiaryResult,
        [Parameter(Mandatory = $true)]$SntpResult,
        [switch]$Offline,
        [switch]$Strict,
        $GeneratedAtUtc = $null
    )
    $obs = if ($null -ne $GeneratedAtUtc) {
        ([DateTime]$GeneratedAtUtc).ToUniversalTime()
    } elseif ($null -ne $HostClockResult.utcNow) {
        ([DateTime]$HostClockResult.utcNow).ToUniversalTime()
    } else {
        [DateTime]::UtcNow
    }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $pm = $Script:TangoScreenGlyph.PlusMinus
    $midDot = $Script:TangoScreenGlyph.MidDot

    $localReading = Get-FractionClockV2Reading -Readings $HostClockResult.readings -Key 'local time'
    $localTimeStr = if ($null -ne $localReading -and $null -ne $localReading.value) { [string]$localReading.value } else { '--' }

    $primaryProbe = if ($Offline) { $null } else { Select-FractionClockV2PrimaryProbe -Probes $SntpResult.probes }
    $offlineReason = if ($Offline) { 'offline' } else { 'no server answered' }

    $offsetSec = $null
    $uncSec = $null
    $absStr = $null
    $uncStr = $null
    $direction = $null
    $primaryHost = $null
    $answerText = ''
    $ageSec = 0

    if ($null -ne $primaryProbe) {
        $offsetSec = [double]$primaryProbe.offsetMs / 1000.0
        $uncMs = Get-FractionClockV2ProbeUncMs -Probe $primaryProbe
        $uncSec = $uncMs / 1000.0
        $absStr = Format-TangoPrecisionValue -Value ([Math]::Abs($offsetSec)) -Uncertainty $uncSec
        $uncStr = Format-TangoPrecisionValue -Value $uncSec -Uncertainty $uncSec
        $roundedAbs = 0.0
        [void][double]::TryParse($absStr, [System.Globalization.NumberStyles]::Float, $inv, [ref]$roundedAbs)
        if ($roundedAbs -eq 0.0) {
            $direction = 'off'
        } elseif ($offsetSec -gt 0.0) {
            $direction = 'slow'
        } else {
            $direction = 'fast'
        }
        $primaryHost = [string]$primaryProbe.host
        $pObs = if ($null -ne $primaryProbe.observedAtUtc) { ([DateTime]$primaryProbe.observedAtUtc).ToUniversalTime() } else { $obs }
        $ageSec = [int][Math]::Max(0, [Math]::Floor(($obs - $pObs).TotalSeconds))
        $answerText = "your laptop is $absStr s $direction $pm $uncStr s  M $midDot $ageSec s ago $midDot via $primaryHost"
    } else {
        $answerText = "your laptop is -- ($offlineReason)  M"
    }

    $ruler = Build-FractionClockRuler -OffsetSec $offsetSec -UncertaintySec $uncSec -RulerWidth 51 -OfflineReason $offlineReason
    $syncSummary = Format-FractionClockV2SyncSummary -W32TimeResult $W32TimeResult -SyncDiaryResult $SyncDiaryResult

    # Readings for JSON sections (must satisfy TangoLint)
    $homeReadings = New-Object System.Collections.Generic.List[object]
    $homeReadings.Add($localReading)
    if ($null -ne $primaryProbe) {
        $homeReadings.Add((New-TangoReading `
            -Key 'clock offset' `
            -Value $offsetSec `
            -Unit 's' `
            -Uncertainty $uncSec `
            -Provenance 'M' `
            -Source "sntp:$primaryHost" `
            -ObservedAtUtc $primaryProbe.observedAtUtc `
            -ValiditySeconds 10 `
            -Note $direction))
    } else {
        $homeReadings.Add((New-TangoReading `
            -Key 'clock offset' `
            -Value $null `
            -Provenance 'M' `
            -Source 'sntp:udp/123' `
            -ObservedAtUtc $obs `
            -Reason $offlineReason))
    }
    $homeReadings.Add((New-TangoReading `
        -Key 'last sync' `
        -Value $syncSummary.value `
        -Provenance 'S' `
        -Source 'w32time+eventlog' `
        -ObservedAtUtc $obs `
        -Reason $syncSummary.reason))

    # How-we-know chain hops
    $activeSrc = Get-FractionClockV2Reading -Readings $W32TimeResult.readings -Key 'active source'
    $laptopSrcText = if ($null -ne $activeSrc -and $null -ne $activeSrc.value) {
        [string]$activeSrc.value
    } elseif ($null -ne $activeSrc -and -not [string]::IsNullOrWhiteSpace([string]$activeSrc.reason)) {
        "-- ($($activeSrc.reason))"
    } else {
        '-- (unknown)'
    }

    $hops = New-Object System.Collections.Generic.List[object]
    $hops.Add([ordered]@{
        name       = 'this laptop'
        detail     = $laptopSrcText
        provenance = 'M'
        source     = 'host-clock+w32time'
        ageSeconds = 0
        verified   = $false
    })

    $knowReadings = New-Object System.Collections.Generic.List[object]
    $knowReadings.Add((New-TangoReading `
        -Key 'hop 0 (laptop)' `
        -Value $laptopSrcText `
        -Provenance 'M' `
        -Source 'host-clock+w32time' `
        -ObservedAtUtc $obs `
        -ValiditySeconds 10))

    if ($null -ne $primaryProbe) {
        $rttMs = [double]$primaryProbe.delayMs
        $uncMs = Get-FractionClockV2ProbeUncMs -Probe $primaryProbe
        $rttStr = ([int64][Math]::Round($rttMs, 0, [System.MidpointRounding]::AwayFromZero)).ToString('0', $inv)
        $uncMsStr = Format-TangoPrecisionValue -Value $uncMs -Uncertainty $uncMs
        $hops.Add([ordered]@{
            name         = $primaryHost
            stratum      = [int]$primaryProbe.stratum
            refId        = [string]$primaryProbe.refId
            rttMs        = $rttMs
            rttStr       = $rttStr
            uncMs        = $uncMs
            uncMsStr     = $uncMsStr
            provenance   = 'M'
            source       = "sntp:$primaryHost"
            ageSeconds   = $ageSec
            verified     = $true
        })
        $knowReadings.Add((New-TangoReading `
            -Key "hop 1 ($primaryHost)" `
            -Value "stratum $($primaryProbe.stratum), rtt $rttStr ms, $pm $uncMsStr ms" `
            -Provenance 'M' `
            -Source "sntp:$primaryHost" `
            -ObservedAtUtc $primaryProbe.observedAtUtc `
            -ValiditySeconds 10))

        # Include intermediate chain hops if chain climbed beyond primaryProbe
        $topHop = $primaryProbe
        $chainStopReason = 'chain stopped before stratum 1'
        if ($null -ne $SntpResult.chains) {
            foreach ($ch in $SntpResult.chains) {
                if ($ch.startHost -eq $primaryHost) {
                    if (-not [string]::IsNullOrWhiteSpace([string]$ch.stopReason)) {
                        $chainStopReason = [string]$ch.stopReason
                    }
                    if ($null -ne $ch.hops -and $ch.hops.Count -gt 0) {
                        $topHop = $ch.hops[$ch.hops.Count - 1]
                        for ($hi = 1; $hi -lt $ch.hops.Count; $hi++) {
                            $chHop = $ch.hops[$hi]
                            $hops.Add([ordered]@{
                                name       = [string]$chHop.host
                                stratum    = $chHop.stratum
                                refId      = [string]$chHop.refId
                                provenance = 'S'
                                source     = "sntp-chain:$primaryHost"
                                ageSeconds = $ageSec
                                verified   = $true
                            })
                            $knowReadings.Add((New-TangoReading `
                                -Key "hop $($hi + 1) ($($chHop.host))" `
                                -Value "stratum $($chHop.stratum), refid $($chHop.refId)" `
                                -Provenance 'S' `
                                -Source "sntp-chain:$primaryHost" `
                                -ObservedAtUtc $chHop.observedAtUtc `
                                -ValiditySeconds 10))
                        }
                    }
                    break
                }
            }
        }

        if ($topHop.stratum -eq 1) {
            $topRef = [string]$topHop.refId
            $refLabel = if ($topRef -eq 'NIST' -or [string]::IsNullOrWhiteSpace($topRef)) { 'UTC(NIST)' } else { $topRef }
            $refNote = if ($refLabel -eq 'UTC(NIST)') { 'primary atomic clock reference' } else { 'stratum 1 primary reference' }
            $hops.Add([ordered]@{
                name       = $refLabel
                detail     = $refNote
                provenance = 'S'
                source     = 'nist:utc-nist'
                verified   = $true
            })
            $knowReadings.Add((New-TangoReading `
                -Key "reference ($refLabel)" `
                -Value $refNote `
                -Provenance 'S' `
                -Source 'nist:utc-nist' `
                -ObservedAtUtc $obs))
        } else {
            $hops.Add([ordered]@{
                name       = 'primary reference'
                detail     = "-- ($chainStopReason)"
                provenance = 'S'
                source     = "sntp-chain:$primaryHost"
                verified   = $false
            })
            $knowReadings.Add((New-TangoReading `
                -Key 'reference' `
                -Value $null `
                -Provenance 'S' `
                -Source "sntp-chain:$primaryHost" `
                -ObservedAtUtc $obs `
                -Reason $chainStopReason))
        }
    } else {
        $hops.Add([ordered]@{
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
            -ObservedAtUtc $obs `
            -Reason $offlineReason))
        $hops.Add([ordered]@{
            name       = 'UTC(NIST)'
            detail     = "not reached ($offlineReason)"
            provenance = 'S'
            source     = 'nist:utc-nist'
            verified   = $false
        })
    }

    $utcDesc = 'from about 450 clocks in about 80 labs, computed near Paris a month later'
    $hops.Add([ordered]@{
        name       = 'UTC'
        detail     = $utcDesc
        provenance = 'S'
        source     = 'bipm:circular-t'
        verified   = ($null -ne $primaryProbe)
    })
    $knowReadings.Add((New-TangoReading `
        -Key 'UTC' `
        -Value $utcDesc `
        -Provenance 'S' `
        -Source 'bipm:circular-t' `
        -ObservedAtUtc $obs))

    # Checks (Kerberos + w32time)
    $checks = New-Object System.Collections.Generic.List[object]
    $checks.Add((Build-FractionClockKerberosCheck -PrimaryProbe $primaryProbe -Offline ([bool]$Offline) -NowUtc $obs))
    if (-not [bool]$W32TimeResult.isWindows) {
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail '-- (windows only)' -Provenance 'S' -Source 'w32time' -ObservedAtUtc $obs))
    } elseif ($W32TimeResult.serviceRunning -eq $false) {
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'FAIL' -Detail 'w32time service not running' -Provenance 'M' -Source 'service:w32time' -ObservedAtUtc $obs))
    } elseif ([bool]$W32TimeResult.isSynced) {
        $srcLabel = if ($W32TimeResult.activeSource) { [string]$W32TimeResult.activeSource } else { 'synchronized' }
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'OK' -Detail "synced ($srcLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $obs))
    } else {
        $srcLabel = if ($W32TimeResult.activeSource) { [string]$W32TimeResult.activeSource } else { 'unsynchronized' }
        $checks.Add((New-TangoCheck -Key 'w32time sync' -Status 'WARN' -Detail "not synced ($srcLabel)" -Provenance 'S' -Source 'w32tm:/query/status' -ObservedAtUtc $obs))
    }

    $sections = @(
        (New-TangoSection -Id 'home' -Label 'HOME' -Readings $homeReadings.ToArray()),
        (New-TangoSection -Id 'how-we-know' -Label 'HOW WE KNOW' -Readings $knowReadings.ToArray())
    )

    $report = New-TangoReport `
        -Instrument '01-fraction-clock' `
        -Sections $sections `
        -Checks $checks.ToArray() `
        -Strict:$Strict `
        -GeneratedAtUtc $obs
    $report['app'] = 'fraction clock'
    $report['schemaVersion'] = 2
    $report['version'] = (Get-FractionClockVersion)
    $report['home'] = [ordered]@{
        localTime      = $localTimeStr
        answerText     = $answerText
        offsetSec      = $offsetSec
        uncertaintySec = $uncSec
        absStr         = $absStr
        uncStr         = $uncStr
        direction      = $direction
        primaryHost    = $primaryHost
        ageSeconds     = $ageSec
        offlineReason  = $offlineReason
        ruler          = [ordered]@{
            width       = $ruler.width
            halfSpanSec = $ruler.halfSpanSec
            centerCol   = $ruler.centerCol
            laptopCol   = $ruler.laptopCol
            barStartCol = $ruler.barStartCol
            barEndCol   = $ruler.barEndCol
            hasReading  = $ruler.hasReading
        }
        syncLine       = $syncSummary.text
        syncReason     = $syncSummary.reason
    }
    $report['howWeKnow'] = [ordered]@{
        hops   = $hops.ToArray()
        checks = $checks.ToArray()
    }
    return $report
}

function Build-FractionClockHomeBodyLines {
    <# Builds the answer, ruler, and sync lines for the Home screen from V2Data. #>
    param([Parameter(Mandatory = $true)]$V2Data)
    $pm = $Script:TangoScreenGlyph.PlusMinus
    $midDot = $Script:TangoScreenGlyph.MidDot
    $h = $V2Data.home
    $ruler = Build-FractionClockRuler -OffsetSec $h.offsetSec -UncertaintySec $h.uncertaintySec -RulerWidth 51 -OfflineReason ([string]$h.offlineReason)

    $out = New-Object System.Collections.Generic.List[object]
    if ($null -ne $h.offsetSec) {
        $spans = @(
            (New-TangoScreenSpan -Text "your laptop is $($h.absStr) s $($h.direction) " -Ink 'ember'),
            (New-TangoScreenSpan -Text "$pm $($h.uncStr) s" -Ink 'plum-text'),
            (New-TangoScreenSpan -Text "  M $midDot $($h.ageSeconds) s ago $midDot via $($h.primaryHost)" -Ink 'ash')
        )
        $out.Add((New-TangoScreenLine -Spans $spans))
    } else {
        $out.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text "your laptop is -- ($($h.offlineReason))  M" -Ink 'ash')
        )))
    }
    $out.Add((New-TangoScreenLine -Text ''))
    foreach ($rl in $ruler.lines) { $out.Add($rl) }
    $out.Add((New-TangoScreenLine -Text ''))
    $out.Add((New-TangoScreenLine -Text "$($h.syncLine) $midDot S" -Ink 'ash'))
    return $out.ToArray()
}

function Build-FractionClockHomeScreen {
    <# Builds the Home screen object from Build-FractionClockV2Data (or a lazy SNTP resolver for live pacing). #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [scriptblock]$AnswerResolver = $null,
        [string]$PendingServer = 'time.nist.gov'
    )
    $h = $V2Data.home

    $whatLine = if ($null -ne $h.primaryHost) {
        'your laptop clock compared with an atomic time server over the network'
    } elseif ($h.offlineReason -eq 'offline') {
        'your laptop clock (offline mode; no network query sent)'
    } else {
        'your laptop clock compared with network time servers (none answered)'
    }

    $bodyLines = New-Object System.Collections.Generic.List[object]
    if ($null -ne $AnswerResolver) {
        $bodyLines.Add((New-TangoScreenLine `
            -PendingText "asking $PendingServer ..." `
            -Resolve $AnswerResolver))
    } else {
        foreach ($ln in (Build-FractionClockHomeBodyLines -V2Data $V2Data)) {
            $bodyLines.Add($ln)
        }
    }

    $srcLabel = if ($null -ne $h.primaryHost) { "sntp:$($h.primaryHost)" } else { 'sntp:udp/123' }
    $whyItems = @(
        [ordered]@{ label = 'answer'; reason = 'SNTP round-trip offset against UTC'; source = $srcLabel; provenance = 'M'; age = "$($h.ageSeconds) s ago" },
        [ordered]@{ label = 'ruler'; reason = 'offset and +- bound plotted on a 1-2-5 scale around true time'; source = $srcLabel; provenance = 'C' },
        [ordered]@{ label = 'sync line'; reason = 'last system clock synchronization record'; source = 'w32time + eventlog'; provenance = 'S' }
    )

    $ver = if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) { [string]$V2Data.version } else { Get-FractionClockVersion }
    return New-TangoScreen `
        -Id 'home' `
        -Title "fraction clock $ver" `
        -LocalTime ([string]$h.localTime) `
        -WhatYouAreLookingAt $whatLine `
        -Lines $bodyLines.ToArray() `
        -Footer 'enter how we know   f fix it   ? why   q done' `
        -WhyItems $whyItems
}

function Format-FractionClockScreenCheckLines {
    <# Converts a tangoSHELL check record into ScreenLine objects with status tag colour only in brackets. #>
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
    $key = [string]$Check.key
    $detail = [string]$Check.detail
    $rightWidth = $detail.Length + 1 + $tagPlain.Length
    $minNeed = $key.Length + 4 + $rightWidth
    if ($minNeed -le $Width) {
        $dotCount = $Width - $key.Length - $rightWidth - 2
        return @(
            (New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text $key -Ink 'ash'),
                (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
                (New-TangoScreenSpan -Text ($detail + ' ') -Ink 'bone'),
                (New-TangoScreenSpan -Text $tagPlain -Ink $tagInk)
            ))
        )
    }
    $dotCount = [Math]::Max(2, $Width - $key.Length - $tagPlain.Length - 2)
    return @(
        (New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text $key -Ink 'ash'),
            (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
            (New-TangoScreenSpan -Text $tagPlain -Ink $tagInk)
        )),
        (New-TangoScreenLine -Text ('  ' + $detail) -Ink 'bone')
    )
}

function Build-FractionClockHowWeKnowBodyLines {
    <# Builds the chain-hop and checks body lines for the How We Know screen from V2Data. #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100
    )
    $pm = $Script:TangoScreenGlyph.PlusMinus
    $midDot = $Script:TangoScreenGlyph.MidDot
    $arrow = $Script:TangoScreenGlyph.Arrow
    $hk = $V2Data.howWeKnow

    $bodyLines = New-Object System.Collections.Generic.List[object]
    $hops = @($hk.hops)
    for ($i = 0; $i -lt $hops.Count; $i++) {
        $hop = $hops[$i]
        if ($i -eq 0) {
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text "$($hop.name) " -Ink 'bone'),
                (New-TangoScreenSpan -Text "$midDot $($hop.detail) $midDot $($hop.provenance) $midDot $($hop.ageSeconds) s ago" -Ink 'ash')
            )))
        } elseif ($null -ne $hop.rttStr) {
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text "$arrow $($hop.name) (stratum $($hop.stratum), rtt $($hop.rttStr) ms, " -Ink 'verdigris'),
                (New-TangoScreenSpan -Text "$pm $($hop.uncMsStr) ms" -Ink 'plum-text'),
                (New-TangoScreenSpan -Text ')' -Ink 'verdigris'),
                (New-TangoScreenSpan -Text " $midDot $($hop.provenance) $midDot $($hop.ageSeconds) s ago" -Ink 'ash')
            )))
        } else {
            $nameInk = if ($hop.verified) { 'verdigris' } else { 'ash' }
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text "$arrow $($hop.name) " -Ink $nameInk),
                (New-TangoScreenSpan -Text "$midDot $($hop.detail) $midDot $($hop.provenance)" -Ink 'ash')
            )))
        }
    }

    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $d = $Script:TangoScreenGlyph.Rule
    $chkBannerPrefix = "$d$d CHECKS "
    $chkBannerTail = $d * ([Math]::Max(2, $Width - $chkBannerPrefix.Length))
    $bodyLines.Add((New-TangoScreenLine -Spans @(
        (New-TangoScreenSpan -Text "$d$d " -Ink 'dim'),
        (New-TangoScreenSpan -Text 'CHECKS ' -Ink 'ash'),
        (New-TangoScreenSpan -Text $chkBannerTail -Ink 'dim')
    )))

    foreach ($chk in $hk.checks) {
        foreach ($cl in (Format-FractionClockScreenCheckLines -Check $chk -Width $Width)) {
            $bodyLines.Add($cl)
        }
    }
    return $bodyLines.ToArray()
}

function Build-FractionClockHowWeKnowScreen {
    <# Builds the "how we know" screen: clock chain one hop per line plus local checks. #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100,
        [scriptblock]$BodyResolver = $null
    )
    $midDot = $Script:TangoScreenGlyph.MidDot
    $h = $V2Data.home
    $hk = $V2Data.howWeKnow

    $whyItems = New-Object System.Collections.Generic.List[object]
    $hops = @($hk.hops)
    for ($i = 0; $i -lt $hops.Count; $i++) {
        $hop = $hops[$i]
        if ($i -eq 0) {
            $whyItems.Add([ordered]@{ label = 'this laptop'; reason = 'local hardware clock and OS time source'; source = $hop.source; provenance = $hop.provenance })
        } elseif ($null -ne $hop.rttStr) {
            $whyItems.Add([ordered]@{ label = $hop.name; reason = 'SNTP UDP/123 probe and +- bound to UTC'; source = $hop.source; provenance = $hop.provenance; age = "$($hop.ageSeconds) s ago" })
        } else {
            $whyItems.Add([ordered]@{ label = $hop.name; reason = $hop.detail; source = $hop.source; provenance = $hop.provenance })
        }
    }

    $lines = if ($null -ne $BodyResolver) {
        @((New-TangoScreenLine -Resolve $BodyResolver))
    } else {
        Build-FractionClockHowWeKnowBodyLines -V2Data $V2Data -Width $Width
    }

    $ver = if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) { [string]$V2Data.version } else { Get-FractionClockVersion }
    return New-TangoScreen `
        -Id 'how-we-know' `
        -Title ("fraction clock $ver " + $midDot + ' how we know') `
        -LocalTime ([string]$h.localTime) `
        -WhatYouAreLookingAt 'the chain of clocks from this laptop up to UTC, and two local checks' `
        -Lines $lines `
        -Footer 'b back   ? why   q done' `
        -WhyItems $whyItems.ToArray()
}

function Build-FractionClockFixScreen {
    <# Builds the read-only "fix it" explanation screen; never executes w32tm /resync. #>
    param([Parameter(Mandatory = $true)]$V2Data)
    $midDot = $Script:TangoScreenGlyph.MidDot
    $h = $V2Data.home
    $ver = if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) { [string]$V2Data.version } else { Get-FractionClockVersion }
    $lines = @(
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
        -Title ("fraction clock $ver " + $midDot + ' fix it') `
        -LocalTime ([string]$h.localTime) `
        -WhatYouAreLookingAt 'how to resync your laptop clock safely (read-only advice only)' `
        -Lines $lines `
        -Footer 'b back   q done'
}

function Show-FractionClockLogoDrop {
    <# Brief (~1 s) skippable opening t>s logo drop; never shown under -Plain or redirected output. #>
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

    $sw = [System.Diagnostics.Stopwatch]::StartNew()
    $color = Test-TangoColorEnabled -Plain:$Plain
    $canRead = if ($ForceRender -and $null -ne $FrameWriter) { $false } else { Test-TangoConsoleInputAvailable }
    $pacing = (-not $NoAnim)

    $esc = [char]27
    $tri = [string][char]0x25B8
    $midDot = $Script:TangoScreenGlyph.MidDot
    $sub = if ([string]::IsNullOrWhiteSpace($Version)) { "tangoSHELL $midDot fraction clock" } else { "tangoSHELL $midDot fraction clock $Version" }

    $w = [Math]::Max(24, $Width)
    $h = [Math]::Max(8, $Height)
    $logoRow = [Math]::Max(1, [int][Math]::Floor($h / 2) - 1)
    $logoCol = [Math]::Max(1, [int][Math]::Floor(($w - 3) / 2) + 1)
    $subRow = $logoRow + 2
    $subCol = [Math]::Max(1, [int][Math]::Floor(($w - $sub.Length) / 2) + 1)

    $emitFrame = {
        param([int]$Row, [int]$Col, [string]$StyledText, [string]$PlainText)
        if ($null -ne $FrameWriter) {
            & $FrameWriter $PlainText
            return
        }
        if ($color) {
            [Console]::Write("$esc[${Row};${Col}H$StyledText")
        } else {
            [Console]::Write("$esc[${Row};${Col}H$PlainText")
        }
    }

    $tEmber = Format-TangoInk -Text 't' -Ink 'ember' -ColorEnabled:$color
    $aEmber = Format-TangoInk -Text $tri -Ink 'ember' -ColorEnabled:$color
    $aDim = Format-TangoInk -Text $tri -Ink 'dim' -ColorEnabled:$color
    $sEmber = Format-TangoInk -Text 's' -Ink 'ember' -ColorEnabled:$color
    $subAsh = Format-TangoInk -Text $sub -Ink 'ash' -ColorEnabled:$color

    if ($null -eq $FrameWriter) {
        if ($color) {
            $bgSoot = "$esc[48;2;14;11;10m"
            [Console]::Write("$bgSoot$esc[2J$esc[H$esc[?25l")
        } else {
            [Console]::Write("$esc[2J$esc[H")
        }
    }

    $skipped = $false
    try {
        $steps = @(
            @{ row = $logoRow; col = $logoCol; styled = $tEmber; plain = 't'; ms = 150 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $aEmber); plain = ('t' + $tri); ms = 150 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $aEmber + $sEmber); plain = ('t' + $tri + 's'); ms = 150 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $aDim + $sEmber); plain = ('t' + $tri + 's (tick)'); ms = 100 },
            @{ row = $logoRow; col = $logoCol; styled = ($tEmber + $aEmber + $sEmber); plain = ('t' + $tri + 's'); ms = 80 },
            @{ row = $subRow; col = $subCol; styled = $subAsh; plain = $sub; ms = 400 }
        )

        foreach ($st in $steps) {
            & $emitFrame $st.row $st.col $st.styled $st.plain
            if ($pacing) {
                $hit = Wait-TangoPaceOrSkip -PaceMs $st.ms -CanReadConsole $canRead
                if ($hit) {
                    $skipped = $true
                    break
                }
            }
        }
    } finally {
        if ($null -eq $FrameWriter) {
            if ($color) {
                [Console]::Write("$esc[0m$esc[?25h")
            }
            try { [Console]::Clear() } catch {}
        }
    }

    $sw.Stop()
    return [ordered]@{
        shown     = $true
        skipped   = $skipped
        elapsedMs = [int64]$sw.ElapsedMilliseconds
    }
}
