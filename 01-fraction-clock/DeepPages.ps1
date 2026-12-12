<#
Script: 01-fraction-clock/DeepPages.ps1
What it does:
  Loads the 26 UTF-8 deep-page specification JSON files under 01-fraction-clock/data/rungs/,
  recomputes every live 'now' field from Ladder.ps1 and V2Data, formats the 'now, written out'
  24-decimal-place second display and anno Domini lines, and builds 100-column tangoSHELL
  deep-page Screen definitions for all 25 ladder rungs.
Inputs:
  Rung ID ('yocto'..'universe'), canonical V2Data hashtable from Build-FractionClockV2Data,
  optional DataDir override for offline tests, and terminal Width (columns).
Outputs:
  Ordered deep-page model hashtables and New-TangoScreen objects bounded to <= Width columns.
Units:
  Positions normalized to [0..1]; uncertainties in seconds (s), minutes (min), years (yr),
  Ma, or Ga; terminal widths in columns (chars); ages in seconds (s).
Compatibility:
  Strictly read-only and 7-bit ASCII source; Windows PowerShell 5.1 and PowerShell 7.
#>

if (-not (Get-Command New-TangoScreen -ErrorAction SilentlyContinue)) {
    $deepPagesRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $deepPagesRepoRoot 'shared') 'TangoScreen.ps1')
}
if (-not (Get-Command Build-LadderData -ErrorAction SilentlyContinue)) {
    $deepPagesRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $deepPagesRepoRoot 'shared') 'Ladder.ps1')
}

$Script:DeepPagesDefaultDataDir = Join-Path (Join-Path $PSScriptRoot 'data') 'rungs'

# Unicode drawing glyphs for deep-page rulers and labels, built strictly from 7-bit ASCII code points.
$Script:DeepPageGlyph = @{
    MidDot    = [string][char]0x00B7
    PlusMinus = [string][char]0x00B1
    Rule      = [string][char]0x2500
    Tick      = [string][char]0x2502
    NowDot    = [string][char]0x25CF
    BandShade = [string][char]0x2592
}

# Ordered 25 ladder rung IDs from shortest (yocto) to longest (universe), matching left/right stepping.
$Script:DeepPageLadderOrder = @(
    'yocto', 'zepto', 'atto', 'femto', 'pico', 'nano', 'micro', 'milli',
    'second',
    'minute', 'hour', 'day', 'week', 'month', 'year', 'decade', 'century', 'millennium',
    'age', 'epoch', 'period', 'era', 'eon', 'gigayear', 'universe'
)

# Map each ladder rung ID to its deep-page JSON file inside 01-fraction-clock/data/rungs/.
$Script:DeepPageRungFileMap = [ordered]@{
    yocto      = 'yoctosecond.json'
    zepto      = 'zeptosecond.json'
    atto       = 'attosecond.json'
    femto      = 'femtosecond.json'
    pico       = 'picosecond.json'
    nano       = 'nanosecond.json'
    micro      = 'microsecond.json'
    milli      = 'millisecond.json'
    second     = 'second.json'
    minute     = 'minute.json'
    hour       = 'hour.json'
    day        = 'day.json'
    week       = 'week.json'
    month      = 'month.json'
    year       = 'year.json'
    decade     = 'decade.json'
    century    = 'century.json'
    millennium = 'millennium.json'
    age        = 'geologic-age.json'
    epoch      = 'epoch.json'
    period     = 'period.json'
    era        = 'era.json'
    eon        = 'eon.json'
    gigayear   = 'gigayear.json'
    universe   = 'universe.json'
}

# Exact sub-second unit definitions used for live scaling on shorter deep pages.
# Source: BIPM SI Brochure, 9th edition (2019), section 3 (SI prefixes).
$Script:DeepPageSubSecondSpecs = @{
    yocto = [ordered]@{ symbol = 'ys'; exponent = 24; unitSeconds = 1e-24; fullName = 'yoctosecond' }
    zepto = [ordered]@{ symbol = 'zs'; exponent = 21; unitSeconds = 1e-21; fullName = 'zeptosecond' }
    atto  = [ordered]@{ symbol = 'as'; exponent = 18; unitSeconds = 1e-18; fullName = 'attosecond' }
    femto = [ordered]@{ symbol = 'fs'; exponent = 15; unitSeconds = 1e-15; fullName = 'femtosecond' }
    pico  = [ordered]@{ symbol = 'ps'; exponent = 12; unitSeconds = 1e-12; fullName = 'picosecond' }
    nano  = [ordered]@{ symbol = 'ns'; exponent = 9;  unitSeconds = 1e-9;  fullName = 'nanosecond' }
    micro = [ordered]@{ symbol = 'us'; exponent = 6;  unitSeconds = 1e-6;  fullName = 'microsecond' }
    milli = [ordered]@{ symbol = 'ms'; exponent = 3;  unitSeconds = 1e-3;  fullName = 'millisecond' }
}

function Get-FractionClockDeepPageOrder {
    <#
    What it does:
      Returns the ordered array of 25 ladder rung IDs from yocto to universe.
    Inputs:
      None.
    Outputs:
      [string[]] ordered rung IDs.
    Units:
      None.
    #>
    return @($Script:DeepPageLadderOrder)
}

function Resolve-FractionClockRungId {
    <#
    What it does:
      Normalizes a CLI -Rung argument (ladder ID such as 'age' or 'milli', or JSON stem
      such as 'geologic-age' or 'millisecond') into the canonical ladder rung ID.
    Inputs:
      RungName [string] - user-supplied rung identifier.
    Outputs:
      [string] canonical rung ID, or $null if unrecognized.
    Units:
      None.
    #>
    param([string]$RungName)

    if ([string]::IsNullOrWhiteSpace($RungName)) {
        return $null
    }
    $normalizedInput = $RungName.Trim().ToLowerInvariant()
    if ($Script:DeepPageRungFileMap.Contains($normalizedInput)) {
        return $normalizedInput
    }
    foreach ($candidateId in $Script:DeepPageLadderOrder) {
        $fileName = [string]$Script:DeepPageRungFileMap[$candidateId]
        $stemName = [System.IO.Path]::GetFileNameWithoutExtension($fileName).ToLowerInvariant()
        if ($normalizedInput -eq $stemName) {
            return $candidateId
        }
    }
    return $null
}

function Get-FractionClockRungJsonData {
    <#
    What it does:
      Reads and parses one UTF-8 rung specification JSON file without relying on default
      Windows PowerShell 5.1 ANSI codepage decoding.
    Inputs:
      FileName [string] - JSON file name inside DataDir (e.g. 'second.json').
      DataDir [string] - optional override directory containing the rung JSON files.
    Outputs:
      Deserialized PSCustomObject representing the JSON document.
    Units:
      None.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$FileName,
        [string]$DataDir = ''
    )

    $resolvedDir = if ([string]::IsNullOrWhiteSpace($DataDir)) {
        $Script:DeepPagesDefaultDataDir
    } else {
        $DataDir
    }
    $fullPath = Join-Path $resolvedDir $FileName
    if (-not (Test-Path -LiteralPath $fullPath)) {
        throw "Deep page data file not found: $fullPath"
    }
    # Read explicitly as UTF-8 so non-ASCII glyphs (middle dot, plus-minus, Greek letters) survive PS 5.1.
    $rawJsonText = [System.IO.File]::ReadAllText($fullPath, [System.Text.Encoding]::UTF8)
    return ($rawJsonText | ConvertFrom-Json)
}

function ConvertFrom-FractionClockRulerObject {
    <#
    What it does:
      Copies a deserialized ruler or zoom PSCustomObject into a mutable ordered hashtable
      so live recomputation can update bounds, markers, bands, and now safely.
    Inputs:
      RulerObj [object or null] - deserialized JSON ruler object.
    Outputs:
      Ordered mutable hashtable, or $null when RulerObj is null.
    Units:
      Normalized positions in [0..1].
    #>
    param($RulerObj)

    if ($null -eq $RulerObj) {
        return $null
    }

    $markerList = New-Object System.Collections.Generic.List[object]
    if ($null -ne $RulerObj.markers) {
        foreach ($markerItem in $RulerObj.markers) {
            $markerRow = if ($null -ne $markerItem.row) { [int]$markerItem.row } else { 1 }
            $markerList.Add([ordered]@{
                pos   = [double]$markerItem.pos
                label = [string]$markerItem.label
                row   = $markerRow
            })
        }
    }

    $bandList = New-Object System.Collections.Generic.List[object]
    if ($null -ne $RulerObj.bands) {
        foreach ($bandItem in $RulerObj.bands) {
            $bandList.Add([ordered]@{
                from  = [double]$bandItem.from
                to    = [double]$bandItem.to
                label = [string]$bandItem.label
            })
        }
    }

    $rulerTitle = ''
    if ($null -ne $RulerObj.PSObject.Properties['title']) {
        $rulerTitle = [string]$RulerObj.title
    }
    $nowFraction = $null
    if ($null -ne $RulerObj.now) {
        $nowFraction = [double]$RulerObj.now
    }

    return [ordered]@{
        title    = $rulerTitle
        left     = [string]$RulerObj.left
        right    = [string]$RulerObj.right
        open_end = [bool]$RulerObj.open_end
        scale    = [string]$RulerObj.scale
        now      = $nowFraction
        markers  = $markerList.ToArray()
        bands    = $bandList.ToArray()
    }
}

function Format-FractionClockOrdinal {
    <#
    What it does:
      Formats a positive integer as a lowercase English ordinal (e.g. 3 -> '3rd', 21 -> '21st').
    Inputs:
      Number [int] - positive integer ordinal value.
    Outputs:
      [string] formatted ordinal string.
    Units:
      Dimensionless count.
    #>
    param([int]$Number)

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $modHundred = [Math]::Abs($Number) % 100
    if ($modHundred -ge 11 -and $modHundred -le 13) {
        return ($Number.ToString('0', $invariantCulture) + 'th')
    }
    $modTen = [Math]::Abs($Number) % 10
    switch ($modTen) {
        1 { return ($Number.ToString('0', $invariantCulture) + 'st') }
        2 { return ($Number.ToString('0', $invariantCulture) + 'nd') }
        3 { return ($Number.ToString('0', $invariantCulture) + 'rd') }
        default { return ($Number.ToString('0', $invariantCulture) + 'th') }
    }
}

function Format-FractionClockRatioPhrase {
    <#
    What it does:
      Expresses UncertaintySec as a plain ratio ('1 in <count>') relative to UnitSeconds
      for the 'off_line' reading on calendar and sub-second rungs.
    Inputs:
      UncertaintySec [double] - positive live +- uncertainty in seconds (s).
      UnitSeconds [double] - duration of the current rung in seconds (s).
    Outputs:
      [string] formatted ratio phrase (e.g. '1 in 1.6 billion' or '1 in 3 000').
    Units:
      Seconds (s).
    #>
    param(
        [double]$UncertaintySec,
        [double]$UnitSeconds
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    if ($UncertaintySec -le 0.0 -or $UnitSeconds -le 0.0) {
        return '--'
    }
    $ratioValue = $UnitSeconds / $UncertaintySec
    if ($ratioValue -ge 1.0e12) {
        $trillions = [Math]::Round($ratioValue / 1.0e12, 1, [System.MidpointRounding]::AwayFromZero)
        return "1 in $($trillions.ToString('0.#', $invariantCulture)) trillion"
    }
    if ($ratioValue -ge 1.0e9) {
        $billions = [Math]::Round($ratioValue / 1.0e9, 1, [System.MidpointRounding]::AwayFromZero)
        return "1 in $($billions.ToString('0.#', $invariantCulture)) billion"
    }
    if ($ratioValue -ge 1.0e6) {
        $millions = [Math]::Round($ratioValue / 1.0e6, 0, [System.MidpointRounding]::AwayFromZero)
        return "1 in $($millions.ToString('0', $invariantCulture)) million"
    }
    $roundedRatio = [Math]::Round($ratioValue, 0, [System.MidpointRounding]::AwayFromZero)
    $groupedRatio = Format-TimeScaleGroupedNumber -Value $roundedRatio -Decimals 0
    return "1 in $groupedRatio"
}

function Format-FractionClockSciFactor {
    <#
    What it does:
      Formats a positive floating-point ratio or factor in plain ASCII scientific form
      (e.g. '3.2 x 10^16' or '1.1 x 10^-17') for deep-page off_line and you_here comparisons.
    Inputs:
      Value [double] - positive non-zero number to format.
    Outputs:
      [string] scientific-notation string or '0' when Value is 0.
    Units:
      Dimensionless ratio.
    #>
    param([double]$Value)

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $absValue = [Math]::Abs($Value)
    if ($absValue -eq 0.0) {
        return '0'
    }
    $exponentPower = [int][Math]::Floor([Math]::Log10($absValue))
    $mantissaVal = $absValue / [Math]::Pow(10.0, [double]$exponentPower)
    $roundedMantissa = [Math]::Round($mantissaVal, 1, [System.MidpointRounding]::AwayFromZero)
    if ($roundedMantissa -ge 10.0) {
        $roundedMantissa = 1.0
        $exponentPower++
    }
    return "$($roundedMantissa.ToString('0.#', $invariantCulture)) x 10^$exponentPower"
}

function Format-FractionClockUnitValue {
    <#
    What it does:
      Formats a positive duration in seconds expressed in a sub-second unit (exponent 3..24)
      as a readable grouped number or 'm x 10^k' scientific string.
    Inputs:
      Seconds [double] - duration in seconds (s).
      Exponent [int] - SI prefix exponent (3 for ms .. 24 for ys).
      UnitSymbol [string] - ASCII unit symbol ('ms', 'us', ... 'ys').
    Outputs:
      [string] formatted value with unit.
    Units:
      Sub-second SI units.
    #>
    param(
        [double]$Seconds,
        [int]$Exponent,
        [string]$UnitSymbol
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $scaledValue = [Math]::Abs($Seconds) * [Math]::Pow(10.0, [double]$Exponent)
    if ($scaledValue -eq 0.0) {
        return "0 $UnitSymbol"
    }
    if ($scaledValue -lt 1000.0) {
        if ($scaledValue -ge 10.0) {
            return "$([Math]::Round($scaledValue, 0, [System.MidpointRounding]::AwayFromZero).ToString('0', $invariantCulture)) $UnitSymbol"
        }
        return "$([Math]::Round($scaledValue, 1, [System.MidpointRounding]::AwayFromZero).ToString('0.#', $invariantCulture)) $UnitSymbol"
    }
    if ($scaledValue -lt 1.0e7) {
        $groupedWhole = Format-TimeScaleGroupedNumber -Value $scaledValue -Decimals 0
        return "$groupedWhole $UnitSymbol"
    }
    return (Format-LadderCountInUncertainty -UncertaintySec ([Math]::Abs($Seconds)) -Exponent $Exponent -UnitSymbol $UnitSymbol)
}

function Format-FractionClockNowWrittenOut {
    <#
    What it does:
      Builds the 'now, written out' live UTC readout for the second deep page:
      the AD (anno Domini) date line, the UTC time written to 24 decimal places with every
      digit past live +- masked as '-' (triplets of 3 chars, '---' beyond +-), and the
      column-aligned 'ms  us  ns  ps  fs  as  zs  ys' unit row directly beneath.
    Inputs:
      Utc [DateTime] - live UTC timestamp (with SNTP offset applied when online).
      UncertaintySec [double or null] - live +- bound in seconds (s), or $null offline.
      UncertaintyReason [string] - reason string displayed when UncertaintySec is $null.
    Outputs:
      Ordered hashtable with dateLine, knownDecimals, fractionDisplay, knownPrefix,
      unknownSuffix, unitRow, keyLine, and uncertaintyDisplay.
    Units:
      24 fractional decimal places down to 1 yoctosecond (10^-24 s).
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        $UncertaintySec = $null,
        [string]$UncertaintyReason = 'offline'
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $plusMinusGlyph = $Script:DeepPageGlyph.PlusMinus
    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc

    $hasLiveUnc = ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0)
    $knownDecimals = 0
    if ($hasLiveUnc -and [double]$UncertaintySec -lt 1.0) {
        # Never claim more fractional digits than both live +- and .NET 100 ns tick precision (7 decimals).
        $knownDecimals = Get-TimeScaleDecimalPlaces -Uncertainty ([double]$UncertaintySec) -MaxDecimals 7
    }

    # Round ticks to knownDecimals first so carries (e.g. .996 -> next second) stay consistent across date/time.
    $stepTicks = [int64][Math]::Pow(10.0, [double](7 - $knownDecimals))
    $subSecondTicks = $utcDateTime.Ticks % 10000000L
    $roundedSubTicks = [int64](([Math]::Round([double]$subSecondTicks / [double]$stepTicks, 0, [System.MidpointRounding]::AwayFromZero)) * [double]$stepTicks)
    $wholeSecondUtc = $utcDateTime.AddTicks(-1L * $subSecondTicks)
    if ($roundedSubTicks -ge 10000000L) {
        $wholeSecondUtc = $wholeSecondUtc.AddSeconds(1)
        $roundedSubTicks -= 10000000L
    }

    $sevenTickDigits = $roundedSubTicks.ToString('D7', $invariantCulture)
    # Build 24 fractional positions: known digits up to knownDecimals, '-' for every uncertain place down to 10^-24 s.
    $positionChars = New-Object char[] 24
    for ($posIndex = 0; $posIndex -lt 24; $posIndex++) {
        if ($posIndex -lt $knownDecimals -and $posIndex -lt $sevenTickDigits.Length) {
            $positionChars[$posIndex] = $sevenTickDigits[$posIndex]
        } else {
            $positionChars[$posIndex] = [char]'-'
        }
    }

    # Group into 8 triplets (ms, us, ns, ps, fs, as, zs, ys) separated by single spaces.
    # Record where known digits stop so the ember/ash split aligns with the spaced triplets.
    $tripletBuilder = New-Object System.Text.StringBuilder
    $knownTextBuilder = New-Object System.Text.StringBuilder
    $unknownTextBuilder = New-Object System.Text.StringBuilder
    for ($groupIndex = 0; $groupIndex -lt 8; $groupIndex++) {
        if ($groupIndex -gt 0) {
            [void]$tripletBuilder.Append(' ')
            if (($groupIndex * 3) -lt $knownDecimals) {
                [void]$knownTextBuilder.Append(' ')
            } else {
                [void]$unknownTextBuilder.Append(' ')
            }
        }
        for ($innerIndex = 0; $innerIndex -lt 3; $innerIndex++) {
            $flatPos = ($groupIndex * 3) + $innerIndex
            $cellChar = $positionChars[$flatPos]
            [void]$tripletBuilder.Append($cellChar)
            if ($flatPos -lt $knownDecimals) {
                [void]$knownTextBuilder.Append($cellChar)
            } else {
                [void]$unknownTextBuilder.Append($cellChar)
            }
        }
    }

    $dateLineText = "  $($wholeSecondUtc.ToString('yyyy-MM-dd', $invariantCulture)) AD (anno Domini)"
    $hmsPrefix = "  $($wholeSecondUtc.ToString('HH:mm:ss', $invariantCulture))."
    # '  HH:mm:ss.' is 11 chars wide, so 11 leading spaces align 'ms' directly under the first triplet.
    $unitRowText = (' ' * $hmsPrefix.Length) + 'ms  us  ns  ps  fs  as  zs  ys'

    if ($hasLiveUnc) {
        $uncSecText = Format-TimeScaleDecimal -Value ([double]$UncertaintySec) -Uncertainty ([double]$UncertaintySec) -MaxDecimals 6
        $uncBadgeText = "$plusMinusGlyph $uncSecText s"
        $keyNoteText = "  digits past live $plusMinusGlyph shown as -- (24 decimal places = 1 ys)"
    } else {
        $uncBadgeText = "$plusMinusGlyph -- ($UncertaintyReason)"
        $keyNoteText = "  digits past live $plusMinusGlyph shown as -- ($UncertaintyReason; 24 decimal places = 1 ys)"
    }

    return [ordered]@{
        dateLine           = $dateLineText
        hmsPrefix          = $hmsPrefix
        knownDecimals      = $knownDecimals
        knownPrefix        = $knownTextBuilder.ToString()
        unknownSuffix      = $unknownTextBuilder.ToString()
        fractionDisplay    = $tripletBuilder.ToString()
        unitRow            = $unitRowText
        uncertaintyDisplay = $uncBadgeText
        keyLine            = $keyNoteText
    }
}

function Build-FractionClockDeepRungModel {
    <#
    What it does:
      Loads one rung JSON specification, deep-copies its ruler/zoom/lists, and recomputes
      every computed 'now' field live from V2Data (home, ladder, descent) while enforcing
      AD/BC phrasing, 'start . --' on universe, universe-zoom.json attachment, and offline --.
    Inputs:
      RungId [string] - canonical ladder rung ID ('yocto'..'universe').
      V2Data [hashtable] - canonical v2 report built by Build-FractionClockV2Data.
      DataDir [string] - optional override directory containing the rung JSON files.
    Outputs:
      Ordered deep-page model hashtable ready for screen rendering and -Json inspection.
    Units:
      Normalized positions in [0..1]; uncertainties in seconds (s) or unit-specific bounds.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$RungId,
        [Parameter(Mandatory = $true)]$V2Data,
        [string]$DataDir = ''
    )

    if (-not $Script:DeepPageRungFileMap.Contains($RungId)) {
        throw "Unknown ladder rung id: $RungId"
    }

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $midDotGlyph = $Script:DeepPageGlyph.MidDot
    $plusMinusGlyph = $Script:DeepPageGlyph.PlusMinus

    $jsonFileName = [string]$Script:DeepPageRungFileMap[$RungId]
    $rawSpec = Get-FractionClockRungJsonData -FileName $jsonFileName -DataDir $DataDir

    $homeData = $V2Data.home
    $ladderData = $V2Data.ladder
    $ladderRung = $null
    foreach ($candidateRung in @($ladderData.allRungs)) {
        if ($candidateRung.id -eq $RungId) {
            $ladderRung = $candidateRung
            break
        }
    }
    if ($null -eq $ladderRung) {
        throw "Ladder rung '$RungId' missing from V2Data.ladder.allRungs."
    }

    $utcNow = if ($null -ne $ladderData.utcNow) {
        ConvertTo-TimeScaleUtcDateTime -Value $ladderData.utcNow
    } else {
        [DateTime]::UtcNow
    }
    $localWall = if ($null -ne $ladderData.localWallDateTime) {
        [DateTime]$ladderData.localWallDateTime
    } else {
        $utcNow
    }
    $localOffsetMinutes = if ($null -ne $ladderData.localUtcOffsetMinutes) { [int]$ladderData.localUtcOffsetMinutes } else { 0 }
    $localOffset = [TimeSpan]::FromMinutes($localOffsetMinutes)

    $hasLiveUnc = ($null -ne $homeData.uncertaintySec -and -not ($homeData.uncertaintySec -is [string]) -and [double]$homeData.uncertaintySec -gt 0.0)
    $liveUncSec = if ($hasLiveUnc) { [double]$homeData.uncertaintySec } else { $null }
    $offlineReason = if (-not [string]::IsNullOrWhiteSpace([string]$homeData.offlineReason)) {
        [string]$homeData.offlineReason
    } else {
        'offline'
    }
    $liveOffsetSec = if ($null -ne $homeData.offsetSec) { [double]$homeData.offsetSec } else { $null }

    $titleText = [string]$rawSpec.title
    $headlineText = [string]$rawSpec.headline
    $headlineAccent = [string]$rawSpec.headline_accent
    $sublineText = [string]$rawSpec.subline
    $offLineText = [string]$rawSpec.off_line
    $whyText = [string]$rawSpec.why
    $provenanceLabel = [string]$rawSpec.labels

    $rulerModel = ConvertFrom-FractionClockRulerObject -RulerObj $rawSpec.ruler
    $zoomModel = ConvertFrom-FractionClockRulerObject -RulerObj $rawSpec.zoom

    $factsList = New-Object System.Collections.Generic.List[string]
    foreach ($factItem in @($rawSpec.facts)) {
        $factsList.Add([string]$factItem)
    }

    $forScaleList = New-Object System.Collections.Generic.List[object]
    if ($null -ne $rawSpec.for_scale) {
        foreach ($scaleItem in @($rawSpec.for_scale)) {
            $forScaleList.Add([ordered]@{
                label = [string]$scaleItem.label
                value = [string]$scaleItem.value
            })
        }
    }

    $youHereList = New-Object System.Collections.Generic.List[object]
    if ($null -ne $rawSpec.you_here) {
        foreach ($youItem in @($rawSpec.you_here)) {
            $youHereList.Add([ordered]@{
                label = [string]$youItem.label
                value = [string]$youItem.value
            })
        }
    }

    $nowWrittenOut = $null
    $keeperLine = ''
    $annoDominiFacts = @()

    # Recompute every rung's live 'now' values from Ladder.ps1 / V2Data so no snapshot text is echoed stale.
    if ($Script:DeepPageSubSecondSpecs.ContainsKey($RungId)) {
        $unitMeta = $Script:DeepPageSubSecondSpecs[$RungId]
        $unitSymbol = [string]$unitMeta.symbol
        $unitExponent = [int]$unitMeta.exponent
        $unitSeconds = [double]$unitMeta.unitSeconds
        $unitFullName = [string]$unitMeta.fullName

        if ($hasLiveUnc) {
            $countInUncText = Format-FractionClockUnitValue -Seconds $liveUncSec -Exponent $unitExponent -UnitSymbol $unitSymbol
            $uncSecText = [string]$homeData.uncStr
            if ($RungId -in @('milli', 'micro')) {
                $headlineText = "which $($unitFullName): --"
                $headlineAccent = "$countInUncText fit in your $plusMinusGlyph $uncSecText s"
                $utcKnownText = $utcNow.ToString('HH:mm:ss', $invariantCulture)
                $sublineText = "$utcKnownText UTC $plusMinusGlyph $countInUncText $midDotGlyph the window `"now`" sits in is ~2 x $countInUncText wide"
                $rulerModel.left = "-$countInUncText"
                $rulerModel.right = "+$countInUncText"
                if ($RungId -eq 'milli') {
                    $rulerModel.bands = @([ordered]@{ from = 0.0; to = 1.0; label = "$plusMinusGlyph $countInUncText" })
                    $rulerModel.markers = @(
                        [ordered]@{ pos = 0.0; label = "-$countInUncText"; row = 1 },
                        [ordered]@{ pos = 0.5; label = 'reading'; row = 1 },
                        [ordered]@{ pos = 0.891; label = '1 win tick'; row = 2 },
                        [ordered]@{ pos = 0.917; label = '1 frame 60 hz'; row = 1 }
                    )
                    if ($null -ne $zoomModel) {
                        $milliUnc = $liveUncSec * 1000.0
                        $milliZoomPos = [Math]::Max(0.0, [Math]::Min(1.0, [Math]::Log10([Math]::Max(0.1, $milliUnc) / 0.1) / 3.0))
                        $filteredZoomMarkers = New-Object System.Collections.Generic.List[object]
                        foreach ($zoomMarker in @($zoomModel.markers)) {
                            if ($zoomMarker.label -notmatch 'your') {
                                $filteredZoomMarkers.Add($zoomMarker)
                            }
                        }
                        $filteredZoomMarkers.Add([ordered]@{ pos = $milliZoomPos; label = "your $plusMinusGlyph $countInUncText"; row = 2 })
                        $zoomModel.markers = $filteredZoomMarkers.ToArray()
                    }
                    # Recompute PSR J1748-2446ad spin turns (1.40 ms/turn) inside live +-.
                    $pulsarTurns = [int][Math]::Round(($liveUncSec * 1000.0) / 1.40, 0, [System.MidpointRounding]::AwayFromZero)
                    if ($factsList.Count -gt 0) {
                        $factsList[0] = "fastest known pulsar spins 716 times a second, one turn in 1.40 ms: $pulsarTurns turns in your $plusMinusGlyph"
                    }
                } elseif ($RungId -eq 'micro') {
                    $rulerModel.markers = @(
                        [ordered]@{ pos = 0.0; label = "-$countInUncText"; row = 1 },
                        [ordered]@{ pos = 0.5; label = 'reading'; row = 1 },
                        [ordered]@{ pos = 1.0; label = "+$countInUncText"; row = 1 },
                        [ordered]@{ pos = 0.5; label = 'hft +-100 us'; row = 2 }
                    )
                    if ($null -ne $zoomModel) {
                        $microUncVal = $liveUncSec * 1.0e6
                        $zoomModel.title = "inside your $plusMinusGlyph (log, 1 us to $countInUncText)"
                        $zoomModel.left = '1 us'
                        $zoomModel.right = $countInUncText
                        if ($microUncVal -gt 1.0) {
                            $logSpanMicro = [Math]::Log10($microUncVal)
                            $microZoomDefs = @(
                                @{ valUs = 2.197; label = 'muon 2.197'; row = 1 },
                                @{ valUs = 14.142; label = 'ear 10-20'; row = 2 },
                                @{ valUs = 26.0; label = 'grid 26'; row = 1 },
                                @{ valUs = 100.0; label = 'hft 100'; row = 2 }
                            )
                            $microZoomList = New-Object System.Collections.Generic.List[object]
                            foreach ($mDef in $microZoomDefs) {
                                if ($mDef.valUs -le $microUncVal) {
                                    $microZoomList.Add([ordered]@{
                                        pos   = [Math]::Max(0.0, [Math]::Min(1.0, ([Math]::Log10($mDef.valUs) / $logSpanMicro)))
                                        label = $mDef.label
                                        row   = $mDef.row
                                    })
                                }
                            }
                            $zoomModel.markers = $microZoomList.ToArray()
                        }
                    }
                }
            } elseif ($RungId -eq 'nano') {
                $headlineText = "$countInUncText inside your $plusMinusGlyph"
                $nanosecondInSec = ([double]($utcNow.Ticks % 10000000L)) * 100.0
                $roundedNsText = Format-TimeScaleGroupedNumber -Value $nanosecondInSec -Decimals 0
                $secStr = $utcNow.Second.ToString('D2', $invariantCulture)
                $sublineText = "log ruler, 1 ns to 1 s $midDotGlyph dot is live $plusMinusGlyph $uncSecText s $midDotGlyph now ~$roundedNsText ns into :$secStr"
                # Map live +- uncertainty logarithmically from 1 ns (0.0) to 1 s (1.0).
                $nanoLogPos = [Math]::Log10([Math]::Max(1e-9, $liveUncSec) / 1e-9) / 9.0
                $rulerModel.now = [Math]::Max(0.0, [Math]::Min(1.0, $nanoLogPos))
                $offLogPos = [Math]::Max(0.0, [Math]::Min(1.0, [Math]::Log10([Math]::Max(1e-9, [Math]::Abs($liveOffsetSec)) / 1e-9) / 9.0))
                $updatedNanoMarkers = New-Object System.Collections.Generic.List[object]
                foreach ($nanoMarker in @($rulerModel.markers)) {
                    if ($nanoMarker.label -match '^off ') {
                        $updatedNanoMarkers.Add([ordered]@{ pos = $offLogPos; label = "off $($homeData.absStr) s"; row = $nanoMarker.row })
                    } else {
                        $updatedNanoMarkers.Add($nanoMarker)
                    }
                }
                $rulerModel.markers = $updatedNanoMarkers.ToArray()
            } else {
                $headlineText = "$countInUncText inside your $plusMinusGlyph $uncSecText s"
                $headlineAccent = 'where now sits: --'
                if ($RungId -eq 'atto') {
                    $rulerModel.right = "$plusMinusGlyph $uncSecText s"
                    $sublineText = "1 as = 10^-18 s $midDotGlyph log ruler from 1 as to the laptop's $plusMinusGlyph $uncSecText s"
                } elseif ($RungId -eq 'yocto') {
                    $offLineText = "your laptop's $plusMinusGlyph $uncSecText s is $countInUncText"
                } elseif ($RungId -eq 'zepto') {
                    $sublineText = "1 zs = 10^-21 s $midDotGlyph record 247 zs (2020) $midDotGlyph your $plusMinusGlyph $uncSecText s holds $countInUncText"
                    $offLineText = "your $plusMinusGlyph $uncSecText s is $countInUncText; one caesium wave is 1.088 x 10^11 zs, exact"
                } elseif ($RungId -eq 'femto') {
                    $offLineText = "your laptop's $plusMinusGlyph $uncSecText s holds $countInUncText, so where now sits here is --"
                    $femtoLogPos = [Math]::Max(0.0, [Math]::Min(1.0, ([Math]::Log10([Math]::Max(1e-15, $liveUncSec)) + 15.0) / 15.0))
                    $updatedFemtoMarkers = New-Object System.Collections.Generic.List[object]
                    foreach ($femtoMarker in @($rulerModel.markers)) {
                        if ($femtoMarker.label -match 'your') {
                            $updatedFemtoMarkers.Add([ordered]@{ pos = $femtoLogPos; label = "your $plusMinusGlyph $uncSecText s"; row = $femtoMarker.row })
                        } else {
                            $updatedFemtoMarkers.Add($femtoMarker)
                        }
                    }
                    $rulerModel.markers = $updatedFemtoMarkers.ToArray()
                } elseif ($RungId -eq 'pico') {
                    $offLineText = "your laptop's $plusMinusGlyph $uncSecText s holds $countInUncText; time labs agree to ~1 000-2 000 ps"
                    $picoLogPos = [Math]::Max(0.0, [Math]::Min(1.0, ([Math]::Log10([Math]::Max(1e-12, $liveUncSec)) + 12.0) / 12.0))
                    $updatedPicoMarkers = New-Object System.Collections.Generic.List[object]
                    foreach ($picoMarker in @($rulerModel.markers)) {
                        if ($picoMarker.label -match 'your') {
                            $updatedPicoMarkers.Add([ordered]@{ pos = $picoLogPos; label = "your $plusMinusGlyph $uncSecText s"; row = $picoMarker.row })
                        } else {
                            $updatedPicoMarkers.Add($picoMarker)
                        }
                    }
                    $rulerModel.markers = $updatedPicoMarkers.ToArray()
                }
            }

            if ($RungId -eq 'nano') {
                $offLineText = "the best national clocks stay within a few ns of UTC (BIPM Circular T); your laptop: $countInUncText"
            } elseif ($RungId -eq 'micro') {
                $offLineText = "gps is held within 1 us of utc; your laptop $plusMinusGlyph $countInUncText"
            } elseif ($RungId -eq 'milli') {
                $offLineText = "your $plusMinusGlyph $countInUncText is about one windows clock tick (15.625 ms)"
            }

            foreach ($youRow in $youHereList) {
                if ($youRow.label -match 'laptop.*offset|how slow|your .*slow') {
                    $offsetInUnit = Format-FractionClockUnitValue -Seconds ([Math]::Abs($liveOffsetSec)) -Exponent $unitExponent -UnitSymbol $unitSymbol
                    $youRow.label = "your laptop's offset"
                    $youRow.value = "$offsetInUnit $($homeData.direction) $plusMinusGlyph $countInUncText"
                } elseif ($youRow.label -match [regex]::Escape($plusMinusGlyph)) {
                    $youRow.label = "your laptop's $plusMinusGlyph"
                    $youRow.value = $countInUncText
                }
            }
        } else {
            $headlineText = "which $($unitFullName): --"
            $headlineAccent = "-- ($offlineReason)"
            $sublineText = "1 $unitSymbol = 10^-$unitExponent s $midDotGlyph live clock uncertainty is -- ($offlineReason)"
            $rulerModel.now = $null
            if ($RungId -in @('milli', 'micro')) {
                $rulerModel.left = '--'
                $rulerModel.right = '--'
                $rulerModel.bands = @()
                $rulerModel.markers = @([ordered]@{ pos = 0.5; label = 'reading --'; row = 1 })
                if ($RungId -eq 'milli' -and $null -ne $zoomModel) {
                    $zoomModel.markers = @($zoomModel.markers | Where-Object { $_.label -notmatch 'your' })
                }
                if ($RungId -eq 'micro' -and $null -ne $zoomModel) {
                    $zoomModel.title = "sub-millisecond scale (log, 1 us to 1 000 us; laptop $plusMinusGlyph --)"
                    $zoomModel.left = '1 us'
                    $zoomModel.right = '1 000 us'
                    $zoomModel.markers = @(
                        [ordered]@{ pos = ([Math]::Log10(2.197) / 3.0); label = 'muon 2.197'; row = 1 },
                        [ordered]@{ pos = ([Math]::Log10(14.142) / 3.0); label = 'ear 10-20'; row = 2 },
                        [ordered]@{ pos = ([Math]::Log10(26.0) / 3.0); label = 'grid 26'; row = 1 },
                        [ordered]@{ pos = ([Math]::Log10(100.0) / 3.0); label = 'hft 100'; row = 2 }
                    )
                }
                if ($RungId -eq 'milli' -and $factsList.Count -gt 0) {
                    $factsList[0] = 'fastest known pulsar spins 716 times a second, one turn in 1.40 ms (PSR J1748-2446ad)'
                }
            } elseif ($RungId -eq 'atto') {
                $rulerModel.right = "$plusMinusGlyph --"
            } elseif ($RungId -in @('femto', 'pico')) {
                $rulerModel.markers = @($rulerModel.markers | Where-Object { $_.label -notmatch 'your' })
            } elseif ($RungId -eq 'nano') {
                $rulerModel.markers = @($rulerModel.markers | Where-Object { $_.label -notmatch '^off ' })
            }
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason), so how many $unitSymbol fit here is --"
            foreach ($youRow in $youHereList) {
                if ($youRow.label -match 'laptop|how slow|your .*slow|offset') {
                    $youRow.label = "your laptop's offset"
                    $youRow.value = "-- ($offlineReason)"
                } elseif ($youRow.label -match [regex]::Escape($plusMinusGlyph)) {
                    $youRow.label = "your laptop's $plusMinusGlyph"
                    $youRow.value = "-- ($offlineReason)"
                }
            }
        }
    } elseif ($RungId -eq 'second') {
        $nowWrittenOut = Format-FractionClockNowWrittenOut -Utc $utcNow -UncertaintySec $liveUncSec -UncertaintyReason $offlineReason
        $headlineText = 'now, written out'
        $secTwoDigits = $utcNow.Second.ToString('D2', $invariantCulture)
        $nextSecTwoDigits = (($utcNow.Second + 1) % 60).ToString('D2', $invariantCulture)
        $rulerModel.left = ":$secTwoDigits.0"
        $rulerModel.right = ":$nextSecTwoDigits.0"

        if ($hasLiveUnc) {
            $headlineAccent = "$($ladderRung.percentText) through $plusMinusGlyph $($homeData.uncStr) s"
            # Caesium waves elapsed in this second = fraction * 9 192 631 770 Hz (in billions, matched to live +-).
            $caesiumBillions = Format-TimeScaleDecimal -Value ([double]$ladderRung.fraction * 9.192631770) -Uncertainty ($liveUncSec * 9.192631770) -MaxDecimals 2
            $sublineText = "$($utcNow.ToString('HH:mm:ss', $invariantCulture)) UTC $midDotGlyph $caesiumBillions billion caesium waves in $midDotGlyph 9 192 631 770 Hz (1967)"
            $rulerModel.now = [double]$ladderRung.fraction
            $bandFrom = [Math]::Max(0.0, [double]$ladderRung.fraction - $liveUncSec)
            $bandTo = [Math]::Min(1.0, [double]$ladderRung.fraction + $liveUncSec)
            $rulerModel.bands = @([ordered]@{ from = $bandFrom; to = $bandTo; label = "$plusMinusGlyph $($homeData.uncStr) s" })
            $uncPercent = Format-LadderPercent -Percent ($liveUncSec * 100.0) -UncertaintyPercent ($liveUncSec * 100.0) -TargetDecimals 1
            $offLineText = "your laptop's $plusMinusGlyph $($homeData.uncStr) s is $uncPercent of this second, the only rung where it shows"
        } else {
            $headlineAccent = "-- ($offlineReason)"
            $sublineText = "$($utcNow.ToString('HH:mm:ss', $invariantCulture)) UTC $midDotGlyph caesium waves in: -- ($offlineReason) $midDotGlyph 9 192 631 770 Hz (1967)"
            $rulerModel.now = $null
            $rulerModel.bands = @()
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason)"
        }
    } elseif ($RungId -eq 'minute') {
        $minuteStartLocal = New-Object DateTime($localWall.Year, $localWall.Month, $localWall.Day, $localWall.Hour, $localWall.Minute, 0, $localWall.Kind)
        $minuteEndLocal = $minuteStartLocal.AddMinutes(1)
        $minuteSec = [double]$localWall.Second + ([double]($localWall.Ticks % 10000000L) / 10000000.0)
        $secText = if ($hasLiveUnc) { Format-TimeScaleDecimal -Value $minuteSec -Uncertainty $liveUncSec -MaxDecimals 2 } else { ([int]$localWall.Second).ToString('0', $invariantCulture) }
        $headlineText = "$secText s into this minute"
        $headlineAccent = "$($ladderRung.percentText) through"
        $rulerModel.left = $minuteStartLocal.ToString('h:mm:ss tt', $invariantCulture)
        $rulerModel.right = $minuteEndLocal.ToString('h:mm:ss tt', $invariantCulture)
        $rulerModel.now = [double]$ladderRung.fraction
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds 60.0
            $offLineText = "your laptop is off by $ratioText of this minute ($plusMinusGlyph $($homeData.uncStr) s of 60 s)"
            if ($factsList.Count -gt 1) {
                # 15 arcsec per second of Earth rotation; equatorial circumference ~40 075 017 m / 1 296 000 arcsec = 30.922 m/arcsec.
                $absOffSec = [Math]::Abs($liveOffsetSec)
                $arcsecOffset = $absOffSec * 15.0
                $metersOffset = $arcsecOffset * (40075017.0 / 1296000.0)
                $arcsecText = ([Math]::Round($arcsecOffset, 1, [System.MidpointRounding]::AwayFromZero)).ToString('0.#', $invariantCulture)
                $metersText = Format-TimeScaleGroupedNumber -Value $metersOffset -Decimals 0
                $factsList[1] = "1 min of time = 15' of longitude; your $($homeData.absStr) s = $($arcsecText)`" = ~$metersText m at the equator"
            }
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against this 60 s minute"
            if ($factsList.Count -gt 1) {
                $factsList[1] = "1 min of time = 15' of longitude; 1 s = 15`" (~464 m at the equator); laptop offset -- ($offlineReason)"
            }
        }
    } elseif ($RungId -eq 'hour') {
        $hourStartLocal = New-Object DateTime($localWall.Year, $localWall.Month, $localWall.Day, $localWall.Hour, 0, 0, $localWall.Kind)
        $hourEndLocal = $hourStartLocal.AddHours(1)
        $hourLabel = $hourStartLocal.ToString('h tt', $invariantCulture)
        $elapsedMin = $localWall.Minute
        $elapsedSec = [double]$localWall.Second + ([double]($localWall.Ticks % 10000000L) / 10000000.0)
        $secText = if ($hasLiveUnc) { Format-TimeScaleDecimal -Value $elapsedSec -Uncertainty $liveUncSec -MaxDecimals 2 } else { ([int]$localWall.Second).ToString('0', $invariantCulture) }
        $remainingSpan = $hourEndLocal - $localWall
        $remMinutes = [int][Math]::Floor($remainingSpan.TotalMinutes)
        $remSeconds = $remainingSpan.TotalSeconds - ($remMinutes * 60.0)
        $remSecText = if ($hasLiveUnc) { Format-TimeScaleDecimal -Value $remSeconds -Uncertainty $liveUncSec -MaxDecimals 2 } else { ([int][Math]::Floor($remSeconds)).ToString('0', $invariantCulture) }

        $headlineText = "$elapsedMin min $secText s into the $hourLabel hour"
        $headlineAccent = "$($ladderRung.percentText) through"
        $sublineText = "$remMinutes min $remSecText s left in this hour $midDotGlyph local wall clock"
        $rulerModel.left = $hourStartLocal.ToString('h:mm tt', $invariantCulture)
        $rulerModel.right = $hourEndLocal.ToString('h:mm tt', $invariantCulture)
        $rulerModel.now = [double]$ladderRung.fraction
        if ($null -ne $zoomModel) {
            # Seasonal day/night hour is only bounded if local time falls inside today's NOAA daylight span.
            $solarInfo = $ladderData.sunriseSunset
            if ($null -ne $solarInfo -and $solarInfo.valid -and $localWall -ge $solarInfo.sunriseLocal -and $localWall -le $solarInfo.sunsetLocal) {
                $daylightMinutes = ($solarInfo.sunsetLocal - $solarInfo.sunriseLocal).TotalMinutes
                $seasonalHourMinutes = $daylightMinutes / 12.0
                $elapsedDaylightMin = ($localWall - $solarInfo.sunriseLocal).TotalMinutes
                $seasonalHourIndex = [int][Math]::Floor($elapsedDaylightMin / $seasonalHourMinutes) + 1
                $seasonalHourFrac = ($elapsedDaylightMin / $seasonalHourMinutes) - [Math]::Floor($elapsedDaylightMin / $seasonalHourMinutes)
                $hourStartSeason = $solarInfo.sunriseLocal.AddMinutes(($seasonalHourIndex - 1) * $seasonalHourMinutes)
                $hourEndSeason = $hourStartSeason.AddMinutes($seasonalHourMinutes)
                $zoomModel.title = "seasonal hour $seasonalHourIndex of 12, kansas city $plusMinusGlyph 2 min"
                $zoomModel.left = $hourStartSeason.ToString('h:mm tt', $invariantCulture)
                $zoomModel.right = $hourEndSeason.ToString('h:mm tt', $invariantCulture)
                $zoomModel.now = $seasonalHourFrac
                $zoomModel.markers = @(
                    [ordered]@{ pos = 0.0; label = "hour $seasonalHourIndex of 12"; row = 1 },
                    [ordered]@{ pos = 1.0; label = "$([Math]::Round($seasonalHourMinutes, 1).ToString('0.0', $invariantCulture)) min long"; row = 1 }
                )
            } else {
                $zoomModel.title = 'seasonal daylight hour (kansas city stand-in)'
                $zoomModel.left = 'sunrise'
                $zoomModel.right = 'sunset'
                $zoomModel.now = $null
            }
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds 3600.0
            $offLineText = "your reading's $plusMinusGlyph $($homeData.uncStr) s is $ratioText of this hour"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against this 3 600 s hour"
        }
        if ($factsList.Count -gt 0) {
            # 360 deg / (sidereal month 27.321 661 d x 24 h) = 0.549 deg per hour (mean; Meeus ch. 49).
            # The old wording "roughly its own width" was dropped: the Moon's width varies 0.49-0.57 deg.
            $factsList[0] = 'the Moon moves 0.549 deg per hour against the stars on average (360 deg / sidereal month 27.322 d)'
        }
        if ($factsList.Count -gt 1) {
            # Earth-Jupiter distance spans about 588 to 968 million km (NASA Jupiter fact sheet);
            # / c = 32.7 to 53.8 min. The dated "40.5 min on 11 dec 2026" was a snapshot, so it is gone.
            $factsList[1] = "jupiter's light takes 33 to 54 min to reach earth, depending on where both planets are"
        }
    } elseif ($RungId -eq 'day') {
        $headlineText = "$($localWall.Hour) h $($localWall.Minute) m in"
        $headlineAccent = "$($ladderRung.percentText) of the way round"
        $solarInfo = $ladderData.sunriseSunset
        $rulerModel.now = [double]$ladderRung.fraction
        if ($null -ne $solarInfo -and $solarInfo.valid) {
            $sunriseLabel = ([DateTime]$solarInfo.sunriseLocal).ToString('h:mm tt', $invariantCulture)
            $sunsetLabel = ([DateTime]$solarInfo.sunsetLocal).ToString('h:mm tt', $invariantCulture)
            $sublineText = "sunrise $sunriseLabel $midDotGlyph sunset $sunsetLabel $midDotGlyph both $plusMinusGlyph 2 min $midDotGlyph place: kansas city (stand-in)"
            $daylightSpan = ([DateTime]$solarInfo.sunsetLocal) - ([DateTime]$solarInfo.sunriseLocal)
            $daylightH = [int][Math]::Floor($daylightSpan.TotalHours)
            $daylightM = $daylightSpan.Minutes
            $dayStartMidnight = $localWall.Date
            $sunriseFrac = (([DateTime]$solarInfo.sunriseLocal) - $dayStartMidnight).TotalSeconds / 86400.0
            $sunsetFrac = (([DateTime]$solarInfo.sunsetLocal) - $dayStartMidnight).TotalSeconds / 86400.0
            $rulerModel.markers = @(
                [ordered]@{ pos = [Math]::Max(0.0, [Math]::Min(1.0, $sunriseFrac)); label = "sunrise $($solarInfo.sunriseText)"; row = 1 },
                [ordered]@{ pos = 0.5; label = 'clock noon'; row = 2 },
                [ordered]@{ pos = [Math]::Max(0.0, [Math]::Min(1.0, $sunsetFrac)); label = "sunset $($solarInfo.sunsetText)"; row = 1 }
            )
            $rulerModel.bands = @([ordered]@{ from = $sunriseFrac; to = $sunsetFrac; label = 'daylight' })
            if ($null -ne $zoomModel) {
                $zoomModel.title = "today's daylight $midDotGlyph $daylightH h $daylightM m $plusMinusGlyph 2 min"
                $zoomModel.left = $sunriseLabel
                $zoomModel.right = $sunsetLabel
                if ($localWall -ge $solarInfo.sunriseLocal -and $localWall -le $solarInfo.sunsetLocal -and $daylightSpan.TotalSeconds -gt 0.0) {
                    $zoomModel.now = ($localWall - ([DateTime]$solarInfo.sunriseLocal)).TotalSeconds / $daylightSpan.TotalSeconds
                } else {
                    $zoomModel.now = $null
                }
            }
        } else {
            $sublineText = "sunrise/sunset -- ($($solarInfo.reason); kansas city stand-in)"
            if ($null -ne $zoomModel) { $zoomModel.now = $null }
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds 86400.0
            $offLineText = "your laptop's $plusMinusGlyph $($homeData.uncStr) s is $ratioText of a day"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against an 86 400 s day"
        }
        if ($factsList.Count -gt 1) {
            # Compute live apparent solar time at Kansas City (-94.5786 deg) using NOAA fractional-year equation of time.
            $stdMeridianDeg = ([double]$localOffsetMinutes / 60.0) * 15.0
            $lonCorrectionMin = 4.0 * ([double]$ladderData.solarStandIn.longitudeDeg - $stdMeridianDeg)
            $gammaRad = (2.0 * [Math]::PI / 365.0) * ([double]($localWall.DayOfYear - 1) + (([double]$localWall.Hour - 12.0) / 24.0))
            $eotMinutes = 229.18 * (0.000075 + (0.001868 * [Math]::Cos($gammaRad)) - (0.032077 * [Math]::Sin($gammaRad)) - (0.014615 * [Math]::Cos(2.0 * $gammaRad)) - (0.040849 * [Math]::Sin(2.0 * $gammaRad)))
            $sundialLocal = $localWall.AddMinutes($lonCorrectionMin + $eotMinutes)
            $sundialStr = $sundialLocal.ToString('h:mm tt', $invariantCulture).ToLowerInvariant()
            $lonRounded = ([Math]::Round($lonCorrectionMin, 1, [System.MidpointRounding]::AwayFromZero)).ToString('0.#', $invariantCulture)
            $eotRounded = ([Math]::Round($eotMinutes, 1, [System.MidpointRounding]::AwayFromZero)).ToString('+0.#;-0.#;0', $invariantCulture)
            $factsList[1] = "a sundial at kansas city reads $sundialStr ($lonRounded min zone line, $eotRounded min orbit)"
        }
    } elseif ($RungId -eq 'week') {
        $isoWeek = $ladderData.isoWeek
        $dayNameLower = $localWall.ToString('dddd', $invariantCulture).ToLowerInvariant()
        $sunDayNumber = [int]$localWall.DayOfWeek + 1
        $sunStartLocal = $localWall.Date.AddDays(-1 * [int]$localWall.DayOfWeek)
        $sunPct = Format-LadderPercent -Percent ((($localWall - $sunStartLocal).TotalSeconds / 604800.0) * 100.0) -UncertaintyPercent $null -TargetDecimals 0
        $headlineText = "$dayNameLower $midDotGlyph $($isoWeek.label)"
        $headlineAccent = "$($ladderRung.percentText) through"
        $uncNote = if ($hasLiveUnc) { "$plusMinusGlyph $($homeData.uncStr) s" } else { "$plusMinusGlyph -- ($offlineReason)" }
        $sublineText = "iso week, monday start $midDotGlyph from sunday: day $sunDayNumber of 7, $sunPct $midDotGlyph $uncNote"
        $rulerModel.left = ([DateTime]$isoWeek.weekStartLocal).ToString('ddd d MMM', $invariantCulture).ToLowerInvariant()
        $rulerModel.right = ([DateTime]$isoWeek.weekEndLocal).ToString('ddd d MMM', $invariantCulture).ToLowerInvariant()
        $rulerModel.now = [double]$ladderRung.fraction
        if ($null -ne $zoomModel) {
            $dec28Info = Get-LadderIsoWeekInfo -LocalDateTime (New-Object DateTime($isoWeek.isoYear, 12, 28, 12, 0, 0))
            $isoWeeksInYear = $dec28Info.isoWeek
            $zoomModel.title = "iso $($isoWeek.isoYear) $midDotGlyph $isoWeeksInYear weeks"
            $zoomModel.right = "w$isoWeeksInYear ends"
            $zoomModel.now = ([double]($isoWeek.isoWeek - 1) + [double]$ladderRung.fraction) / [double]$isoWeeksInYear
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds 604800.0
            $offLineText = "your laptop's $plusMinusGlyph $($homeData.uncStr) s is $ratioText of this week"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against this 7-day week"
        }
        if ($factsList.Count -gt 2 -and $null -ne $V2Data.descent -and $null -ne $V2Data.descent.tai -and $V2Data.descent.tai.valid) {
            # GPS time epoch is 1980-01-06T00:00:00Z; GPS = TAI - 19 s exactly.
            $gpsEpochUtc = New-Object DateTime(1980, 1, 6, 0, 0, 0, [DateTimeKind]::Utc)
            $gpsMinusUtcSec = [double]$V2Data.descent.tai.taiMinusUtcSeconds - 19.0
            $gpsDateTime = $utcNow.AddSeconds($gpsMinusUtcSec)
            $totalGpsSeconds = ($gpsDateTime - $gpsEpochUtc).TotalSeconds
            $gpsWeekNum = [int][Math]::Floor($totalGpsSeconds / 604800.0)
            $gpsTowSec = $totalGpsSeconds - ([double]$gpsWeekNum * 604800.0)
            $gpsWeekMod = $gpsWeekNum % 1024
            if ($hasLiveUnc) {
                $gpsTowText = Format-TimeScaleGroupedNumber -Value $gpsTowSec -Decimals 2
                $gpsUncText = "$plusMinusGlyph $($homeData.uncStr) s"
            } else {
                $gpsTowText = Format-TimeScaleGroupedNumber -Value ([Math]::Floor($gpsTowSec)) -Decimals 0
                $gpsUncText = "$plusMinusGlyph -- $offlineReason"
            }
            $factsList[2] = "gps keeps its own week: $gpsWeekNum, $gpsTowText s in ($gpsUncText); broadcast as $gpsWeekMod"
        }
    } elseif ($RungId -eq 'month') {
        $lunarInfo = $ladderData.lunar
        $lastNmLocal = [DateTime]::SpecifyKind(([DateTime]$lunarInfo.lastNewMoonUtc).Add($localOffset), [DateTimeKind]::Unspecified)
        $nextNmLocal = [DateTime]::SpecifyKind(([DateTime]$lunarInfo.nextNewMoonUtc).Add($localOffset), [DateTimeKind]::Unspecified)
        $lunationSpan = $nextNmLocal - $lastNmLocal
        $lunDays = [int][Math]::Floor($lunationSpan.TotalDays)
        $lunHours = $lunationSpan.Hours
        $lunMins = $lunationSpan.Minutes
        $headlineText = "moon $($ladderRung.lunarAgeText -replace ' d$','') days old"
        $headlineAccent = "$($ladderRung.percentText) through"
        $lastNmText = $lastNmLocal.ToString('ddd d MMM h:mm tt', $invariantCulture).ToLowerInvariant()
        $nextNmText = $nextNmLocal.ToString('ddd d MMM h:mm tt', $invariantCulture).ToLowerInvariant()
        $sublineText = "new moon $lastNmText $midDotGlyph next $nextNmText $midDotGlyph $lunDays d $lunHours h $lunMins min"
        $rulerModel.left = $lastNmLocal.ToString('ddd d MMM', $invariantCulture).ToLowerInvariant()
        $rulerModel.right = $nextNmLocal.ToString('ddd d MMM', $invariantCulture).ToLowerInvariant()
        $rulerModel.now = [double]$ladderRung.fraction
        if ($null -ne $zoomModel) {
            $calMonthStart = New-Object DateTime($localWall.Year, $localWall.Month, 1, 0, 0, 0, $localWall.Kind)
            $calMonthEnd = $calMonthStart.AddMonths(1)
            $daysInCalMonth = [DateTime]::DaysInMonth($localWall.Year, $localWall.Month)
            $zoomModel.left = $calMonthStart.ToString('MMM d', $invariantCulture).ToLowerInvariant()
            $zoomModel.right = "$($calMonthStart.ToString('MMM', $invariantCulture).ToLowerInvariant()) $daysInCalMonth"
            $zoomModel.now = ($localWall - $calMonthStart).TotalSeconds / ($calMonthEnd - $calMonthStart).TotalSeconds
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds ([double]$ladderRung.unitSeconds)
            $offLineText = "your laptop's $plusMinusGlyph $($homeData.uncStr) s is $ratioText of this month $midDotGlyph Moon $plusMinusGlyph 2 min"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) $midDotGlyph Moon's algorithm $plusMinusGlyph 2 min"
        }
        if ($factsList.Count -gt 0) {
            # The apogee/perigee dates below were looked up for December 2026 only, so show them only then.
            # In any other month show the range instead of a stale date.
            if ($localWall.Year -eq 2026 -and $localWall.Month -eq 12) {
                $factsList[0] = "on 11 dec 2026 at 12:45 am CST the Moon was its farthest of 2026; 24 dec, its closest ($plusMinusGlyph 5 min)"
            } else {
                # Source: NASA Moon fact sheet (perigee/apogee extremes) and Meeus ch. 49 (anomalistic month).
                $factsList[0] = 'the Moon swings between about 356 400 and 406 700 km from earth, once every 27.555 d (anomalistic month)'
                # Fact 2 talks about "that full moon" (24 dec 2026); replace it outside December 2026.
                if ($factsList.Count -gt 1) {
                    $factsList[1] = 'a full moon near perigee looks about 14 % wider than one near apogee (406 700 / 356 400 km)'
                }
            }
        }
    } elseif ($RungId -eq 'year') {
        $solsticeInfo = $ladderData.solstice
        $solsticeLocal = [DateTime]::SpecifyKind(([DateTime]$solsticeInfo.solsticeUtc).Add($localOffset), [DateTimeKind]::Unspecified)
        $solsticeText = $solsticeLocal.ToString('ddd d MMM h:mm tt', $invariantCulture).ToLowerInvariant()
        $yearStartLocal = New-Object DateTime($localWall.Year, 1, 1, 0, 0, 0, $localWall.Kind)
        $nextYearLocal = New-Object DateTime(($localWall.Year + 1), 1, 1, 0, 0, 0, $localWall.Kind)

        $headlineText = "day $($ladderRung.dayOfYear) of $($ladderRung.daysInYear)"
        $headlineAccent = "$($ladderRung.percentText) through"
        $sublineText = "next $($solsticeInfo.kind) $solsticeText (local, $plusMinusGlyph 2 min)"
        $rulerModel.left = $yearStartLocal.ToString('ddd d MMM', $invariantCulture).ToLowerInvariant()
        $rulerModel.right = $nextYearLocal.ToString('ddd d MMM', $invariantCulture).ToLowerInvariant()
        $rulerModel.now = [double]$ladderRung.fraction
        # Required anno Domini keeper line for year row and year deep page.
        $keeperLine = [string]$ladderRung.keeperNote
        if ($null -ne $zoomModel) {
            $winStart = New-Object DateTime($localWall.Year, 12, 1, 0, 0, 0, $localWall.Kind)
            $winEnd = New-Object DateTime(($localWall.Year + 1), 1, 7, 0, 0, 0, $localWall.Kind)
            if ($localWall -ge $winStart -and $localWall -le $winEnd) {
                $zoomModel.now = ($localWall - $winStart).TotalSeconds / ($winEnd - $winStart).TotalSeconds
            } else {
                $zoomModel.now = $null
            }
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds ([double]$ladderRung.unitSeconds)
            $offLineText = "your laptop is off by $ratioText of this year $midDotGlyph the sky's own $plusMinusGlyph is ~2 min"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) $midDotGlyph the sky's own $plusMinusGlyph is ~2 min"
        }
        # Fact 1 names winter 2026-27 and says "earth moves fastest now": true only from the
        # december 2026 solstice to the march 2027 equinox; outside that, state the season lengths instead.
        if ($factsList.Count -gt 0) {
            $winterStartLocal = New-Object DateTime(2026, 12, 1, 0, 0, 0, $localWall.Kind)
            $winterEndLocal = New-Object DateTime(2027, 3, 21, 0, 0, 0, $localWall.Kind)
            if ($localWall -lt $winterStartLocal -or $localWall -ge $winterEndLocal) {
                # Source: Meeus ch. 27 season lengths near 2000 (northern hemisphere): winter 88.99 d,
                # summer 93.65 d (Meeus, Astronomical Algorithms, table 27.D era values, rounded).
                $factsList[0] = 'northern winter is the shortest season (about 89.0 d) and summer the longest (about 93.7 d): earth is fastest in january'
            }
        }
        if ($factsList.Count -gt 1) {
            # The old line gave the speed and distance for 11 dec 2026 only (a snapshot).
            # Source: NASA Earth fact sheet, orbital velocity min 29.29 km/s, max 30.29 km/s.
            $factsList[1] = "earth's orbital speed runs from 29.29 km/s (aphelion, early july) to 30.29 km/s (perihelion, early january)"
        }
    } elseif ($RungId -eq 'decade') {
        $decadeStartYear = [int][Math]::Floor($localWall.Year / 10.0) * 10
        $decadeEndYear = $decadeStartYear + 10
        $decadeStartLocal = New-Object DateTime($decadeStartYear, 1, 1, 0, 0, 0, $localWall.Kind)
        $decadeEndLocal = New-Object DateTime($decadeEndYear, 1, 1, 0, 0, 0, $localWall.Kind)
        $decadeDayNum = [int][Math]::Floor(($localWall - $decadeStartLocal).TotalDays) + 1
        $decadeTotalDays = [int][Math]::Round(($decadeEndLocal - $decadeStartLocal).TotalDays)
        $yearInDecade = ($localWall.Year - $decadeStartYear) + 1

        $headlineText = "year $yearInDecade of the $($decadeStartYear)s"
        $headlineAccent = "$($ladderRung.percentText) through"
        $sublineText = "day $(Format-TimeScaleGroupedNumber -Value $decadeDayNum -Decimals 0) of $(Format-TimeScaleGroupedNumber -Value $decadeTotalDays -Decimals 0) $midDotGlyph counting from $($ladderData.decadeAlt.label) (no year 0) it is $($ladderData.decadeAlt.percentText)"
        $rulerModel.left = "1 jan $decadeStartYear"
        $rulerModel.right = "1 jan $decadeEndYear"
        $rulerModel.now = [double]$ladderRung.fraction
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds ([double]$ladderRung.unitSeconds)
            $offLineText = "your laptop is off by $ratioText of this decade ($plusMinusGlyph $($homeData.uncStr) s)"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against this decade"
        }
    } elseif ($RungId -eq 'century') {
        $centuryNumber = [int][Math]::Floor(($localWall.Year - 1) / 100.0) + 1
        $centuryStartYear = (($centuryNumber - 1) * 100) + 1
        $centuryEndYear = $centuryStartYear + 99
        $centuryStartLocal = New-Object DateTime($centuryStartYear, 1, 1, 0, 0, 0, $localWall.Kind)
        $centuryEndLocal = New-Object DateTime(($centuryStartYear + 100), 1, 1, 0, 0, 0, $localWall.Kind)
        $centuryDayNum = [int][Math]::Floor(($localWall - $centuryStartLocal).TotalDays) + 1
        $centuryTotalDays = [int][Math]::Round(($centuryEndLocal - $centuryStartLocal).TotalDays)
        $centOrdinal = Format-FractionClockOrdinal -Number $centuryNumber

        $headlineText = "$centOrdinal century, day $(Format-TimeScaleGroupedNumber -Value $centuryDayNum -Decimals 0) of $(Format-TimeScaleGroupedNumber -Value $centuryTotalDays -Decimals 0)"
        $headlineAccent = "$($ladderRung.percentText) through"
        $uncNote = if ($hasLiveUnc) { "$plusMinusGlyph $($homeData.uncStr) s" } else { "$plusMinusGlyph -- ($offlineReason)" }
        $sublineText = "1 jan $centuryStartYear to 31 dec $centuryEndYear, from local midnight $midDotGlyph laptop reading $uncNote"
        $rulerModel.left = "1 jan $centuryStartYear"
        $rulerModel.right = "1 jan $($centuryStartYear + 100)"
        $rulerModel.now = [double]$ladderRung.fraction
        if ($null -ne $zoomModel) {
            $zoomModel.left = "1 jan $centuryStartYear"
            $zoomModel.right = "1 jan $($centuryStartYear + 100)"
            $zoomModel.now = [double]$ladderRung.fraction
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds ([double]$ladderRung.unitSeconds)
            $offLineText = "your laptop is off by $ratioText of this century"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against this century"
        }
        # The day count since J2000.0 lives in descent.j2000Day (descent.tt holds only the TT instant);
        # reading it from descent.tt gave $null, which cast to 0 and printed T = ~0.0000.
        $descentJ2000Result = if ($null -ne $V2Data.descent) { $V2Data.descent.j2000Day } else { $null }
        if ($factsList.Count -gt 1 -and $null -ne $descentJ2000Result -and $descentJ2000Result.valid) {
            # Julian centuries T = days since J2000.0 TT / 36525 (IAU; IERS Conventions 2010, section 5).
            $julianCenturiesT = [double]$descentJ2000Result.j2000Day / 36525.0
            if ($hasLiveUnc) {
                $tUnc = $liveUncSec / (36525.0 * 86400.0)
                $tValText = Format-TimeScaleDecimal -Value $julianCenturiesT -Uncertainty $tUnc -MaxDecimals 12
                $tUncText = Format-FractionClockSciFactor -Value $tUnc
                $factsList[1] = "astronomers' time argument now: T = $tValText julian centuries since J2000.0, $plusMinusGlyph $tUncText"
            } else {
                $tWholeText = ([Math]::Round($julianCenturiesT, 4, [System.MidpointRounding]::AwayFromZero)).ToString('0.0000', $invariantCulture)
                $factsList[1] = "astronomers' time argument now: T = ~$tWholeText julian centuries since J2000.0 ($plusMinusGlyph -- $offlineReason)"
            }
        }
        $annoDominiFacts = @(
            [ordered]@{
                text           = "AD 1 $midDotGlyph the Nativity $midDotGlyph the count's anchor; historians place the birth about 6-4 BC, which is this anchor's $plusMinusGlyph"
                provenance     = 'C'
                provenanceNote = 'defined count'
            },
            [ordered]@{
                text           = "AD 30 or 33 $midDotGlyph the Crucifixion and the Resurrection, under Pontius Pilate"
                provenance     = 'S'
                provenanceNote = 'historians, two dates because the sources allow both'
            }
        )
    } elseif ($RungId -eq 'millennium') {
        $millNumber = [int][Math]::Floor(($localWall.Year - 1) / 1000.0) + 1
        $millStartYear = (($millNumber - 1) * 1000) + 1
        $millEndYear = $millStartYear + 999
        $millStartLocal = New-Object DateTime($millStartYear, 1, 1, 0, 0, 0, $localWall.Kind)
        $millEndLocal = New-Object DateTime(($millStartYear + 1000), 1, 1, 0, 0, 0, $localWall.Kind)
        $millDaysIn = ($localWall - $millStartLocal).TotalDays
        $millTotalDays = [int][Math]::Round(($millEndLocal - $millStartLocal).TotalDays)
        $millOrdinal = Format-FractionClockOrdinal -Number $millNumber

        $headlineText = "the $millOrdinal millennium, $millStartYear-$millEndYear"
        $headlineAccent = "$($ladderRung.percentText) through"
        $sublineText = "$(Format-TimeScaleGroupedNumber -Value $millDaysIn -Decimals 2) days in $midDotGlyph $(Format-TimeScaleGroupedNumber -Value $millTotalDays -Decimals 0) days long by the gregorian rule $midDotGlyph no year 0"
        $rulerModel.left = "1 jan $millStartYear"
        $rulerModel.right = "31 dec $millEndYear"
        $rulerModel.now = [double]$ladderRung.fraction
        if ($null -ne $zoomModel) {
            $zoomModel.title = "what's been measured so far, $millStartYear-$($localWall.Year)"
            $zoomModel.left = "$millStartYear"
            $zoomModel.right = 'now'
            $zoomModel.now = 1.0
        }
        if ($hasLiveUnc) {
            $ratioText = Format-FractionClockRatioPhrase -UncertaintySec $liveUncSec -UnitSeconds ([double]$ladderRung.unitSeconds)
            $offLineText = "your laptop's $plusMinusGlyph $($homeData.uncStr) s is $ratioText of this millennium"
        } else {
            $offLineText = "your laptop's $plusMinusGlyph is -- ($offlineReason) against this millennium"
        }
        $annoDominiFacts = @(
            [ordered]@{
                text           = "AD 1 $midDotGlyph the Nativity $midDotGlyph the count's anchor; historians place the birth about 6-4 BC, which is this anchor's $plusMinusGlyph"
                provenance     = 'C'
                provenanceNote = 'defined count'
            },
            [ordered]@{
                text           = "AD 30 or 33 $midDotGlyph the Crucifixion and the Resurrection, under Pontius Pilate"
                provenance     = 'S'
                provenanceNote = 'historians, two dates because the sources allow both'
            }
        )
    } elseif ($RungId -eq 'age') {
        $headlineText = "meghalayan $midDotGlyph $($ladderRung.yearsInText) years in"
        $headlineAccent = 'through --'
        if ($hasLiveUnc) {
            $offLineText = "above the handover: the rocks' $plusMinusGlyph is 30 yr, vs your laptop's $plusMinusGlyph $($homeData.uncStr) s"
        } else {
            $offLineText = "above the handover: the rocks' $plusMinusGlyph is 30 yr (laptop $plusMinusGlyph is -- $offlineReason)"
        }
    } elseif ($RungId -eq 'epoch') {
        $headlineText = "holocene, $($ladderRung.yearsInText) years in"
        $headlineAccent = 'through --'
        if ($hasLiveUnc) {
            $offLineText = "the ice's $plusMinusGlyph is 99 years, 0.84 % of the epoch; laptop $plusMinusGlyph $($homeData.uncStr) s no longer counts"
        } else {
            $offLineText = "the ice's $plusMinusGlyph is 99 years (laptop $plusMinusGlyph is -- $offlineReason)"
        }
    } elseif ($RungId -eq 'period') {
        if ($hasLiveUnc) {
            $offLineText = "$plusMinusGlyph from the rocks: none printed for the 2.58 Ma base $midDotGlyph laptop $plusMinusGlyph $($homeData.uncStr) s"
        } else {
            $offLineText = "$plusMinusGlyph from the rocks: none printed for the 2.58 Ma base $midDotGlyph laptop $plusMinusGlyph -- ($offlineReason)"
        }
        if ($factsList.Count -gt 0) {
            $haysPubDate = New-Object DateTime(1976, 12, 10, 0, 0, 0)
            $yearsSinceHays = $localWall.Year - $haysPubDate.Year
            $anniversaryThisYear = $haysPubDate.AddYears($yearsSinceHays)
            if ($localWall.Date -lt $anniversaryThisYear) {
                $yearsSinceHays--
                $anniversaryThisYear = $haysPubDate.AddYears($yearsSinceHays)
            }
            $extraDaysHays = [int][Math]::Floor(($localWall.Date - $anniversaryThisYear).TotalDays)
            $dayUnitLabel = if ($extraDaysHays -eq 1) { '1 day' } else { "$extraDaysHays days" }
            $factsList[0] = "orbit periods measured in seafloor cores: science, 10 dec 1976, $yearsSinceHays years and $dayUnitLabel ago"
        }
    } elseif ($RungId -eq 'era') {
        $eraSeconds = [double]$ladderRung.unitSeconds
        if ($hasLiveUnc) {
            $shareText = Format-FractionClockSciFactor -Value ([Math]::Abs($liveOffsetSec) / $eraSeconds)
            $offLineText = "the rocks are off by $plusMinusGlyph 43 000 years $midDotGlyph laptop $($homeData.absStr) s is $shareText of the era"
        } else {
            $offLineText = "the rocks are off by $plusMinusGlyph 43 000 years $midDotGlyph laptop $plusMinusGlyph is -- ($offlineReason)"
        }
    } elseif ($RungId -eq 'eon') {
        $eonUncSeconds = 0.2e6 * 31557600.0
        if ($hasLiveUnc) {
            $factorText = Format-FractionClockSciFactor -Value ($eonUncSeconds / $liveUncSec)
            $offLineText = "the rocks' $plusMinusGlyph 0.2 Myr is $factorText times your laptop's $plusMinusGlyph $($homeData.uncStr) s"
        } else {
            $offLineText = "the rocks' $plusMinusGlyph 0.2 Myr is above the handover $midDotGlyph laptop $plusMinusGlyph is -- ($offlineReason)"
        }
    } elseif ($RungId -eq 'gigayear') {
        $headlineAccent = "$($ladderRung.percentText) through its 5th"
        $gigayearSeconds = [double]$ladderRung.unitSeconds
        if ($hasLiveUnc) {
            $shareText = Format-FractionClockSciFactor -Value ([Math]::Abs($liveOffsetSec) / $gigayearSeconds)
            $offLineText = "the meteorites' $plusMinusGlyph 0.16 Myr is 0.016 % of a Gyr; laptop's $($homeData.absStr) s is $shareText"
            foreach ($youRow in $youHereList) {
                if ($youRow.label -match 'laptop') {
                    $youRow.label = "laptop's $($homeData.absStr) s $($homeData.direction) as a share"
                    $youRow.value = "$shareText Gyr"
                }
            }
        } else {
            $offLineText = "the meteorites' $plusMinusGlyph 0.16 Myr is 0.016 % of a Gyr; laptop $plusMinusGlyph is -- ($offlineReason)"
            foreach ($youRow in $youHereList) {
                if ($youRow.label -match 'laptop') {
                    $youRow.label = "laptop's offset as a share"
                    $youRow.value = "-- ($offlineReason)"
                }
            }
        }
    } elseif ($RungId -eq 'universe') {
        # Requirement: universe page's left edge reads 'start . --' and attaches universe-zoom.json.
        $rulerModel.left = "start $midDotGlyph --"
        $rulerModel.right = '--'
        $rulerModel.open_end = $true
        $universeZoomRaw = Get-FractionClockRungJsonData -FileName 'universe-zoom.json' -DataDir $DataDir
        $zoomModel = ConvertFrom-FractionClockRulerObject -RulerObj $universeZoomRaw.ruler
        $zoomModel['title'] = [string]$universeZoomRaw.title
        $zoomModel['headline'] = [string]$universeZoomRaw.headline
        $zoomModel['headline_accent'] = [string]$universeZoomRaw.headline_accent
        $zoomModel['subline'] = [string]$universeZoomRaw.subline
        $zoomModel['off_line'] = [string]$universeZoomRaw.off_line
        if ($hasLiveUnc) {
            $universeUncSeconds = 20.0e6 * 31557600.0
            $factorText = Format-FractionClockSciFactor -Value ($universeUncSeconds / $liveUncSec)
            $offLineText = "the oldest light's $plusMinusGlyph is 20 million years, $factorText times your laptop's $plusMinusGlyph $($homeData.uncStr) s"
        } else {
            $offLineText = "the oldest light's $plusMinusGlyph is 20 million years; laptop $plusMinusGlyph is -- ($offlineReason)"
        }
    }

    return [ordered]@{
        rung               = $RungId
        jsonFile           = $jsonFileName
        title              = $titleText
        headline           = $headlineText
        headline_accent    = $headlineAccent
        subline            = $sublineText
        keeperLine         = $keeperLine
        nowWrittenOut      = $nowWrittenOut
        ruler              = $rulerModel
        zoom               = $zoomModel
        off_line           = $offLineText
        for_scale          = $forScaleList.ToArray()
        you_here           = $youHereList.ToArray()
        facts              = $factsList.ToArray()
        annoDominiFacts    = $annoDominiFacts
        why                = $whyText
        provenance         = $provenanceLabel
        source             = [string]$ladderRung.source
        ageSeconds         = [int]$ladderData.ageSeconds
    }
}

function Build-FractionClockDeepRulerLines {
    <#
    What it does:
      Renders one deep-page ruler (or zoom ruler) with numbered tick indices (1..N) above
      the track, collision-free row-1/row-2 placement, shaded bands, ember 'now' dot,
      optional dotted open-end tail, endpoint labels, and a wrapped numbered key below.
    Inputs:
      Ruler [hashtable] - normalized ruler model from ConvertFrom-FractionClockRulerObject.
      Width [int] - target terminal width in columns (default 100).
      SectionLabel [string] - optional zoom heading printed above the ruler.
    Outputs:
      Array of ScreenLine hashtables strictly <= Width visible columns.
    Units:
      Column positions in terminal chars; normalized positions in [0..1].
    #>
    param(
        [Parameter(Mandatory = $true)]$Ruler,
        [int]$Width = 100,
        [string]$SectionLabel = ''
    )

    $midDotGlyph = $Script:DeepPageGlyph.MidDot
    $ruleGlyph = $Script:DeepPageGlyph.Rule
    $tickGlyph = $Script:DeepPageGlyph.Tick
    $nowDotGlyph = $Script:DeepPageGlyph.NowDot
    $bandGlyph = $Script:DeepPageGlyph.BandShade

    $indent = '  '
    # Keep track width comfortably inside 100 columns (72 columns + 2 indent = 74 columns).
    $trackWidth = [Math]::Max(24, [Math]::Min(72, $Width - 10))
    $isOpenEnd = [bool]$Ruler.open_end
    $openTailCols = if ($isOpenEnd) { 8 } else { 0 }
    $knownSpanCols = $trackWidth - $openTailCols

    $lines = New-Object System.Collections.Generic.List[object]
    if (-not [string]::IsNullOrWhiteSpace($SectionLabel)) {
        $lines.Add((New-TangoScreenLine -Text "$indent$SectionLabel" -Ink 'ash'))
    }

    # Map markers to integer columns inside knownSpanCols and avoid overwriting digits on the same row.
    $markers = @($Ruler.markers)
    $row1Chars = New-Object char[] $trackWidth
    $row2Chars = New-Object char[] $trackWidth
    for ($i = 0; $i -lt $trackWidth; $i++) {
        $row1Chars[$i] = [char]' '
        $row2Chars[$i] = [char]' '
    }
    $hasRow2 = $false
    $keyEntries = New-Object System.Collections.Generic.List[string]
    $markerCols = New-Object System.Collections.Generic.List[int]

    for ($idx = 0; $idx -lt $markers.Count; $idx++) {
        $markerItem = $markers[$idx]
        $markerPos = [Math]::Max(0.0, [Math]::Min(1.0, [double]$markerItem.pos))
        $colIndex = [int][Math]::Round($markerPos * [double]($knownSpanCols - 1), 0, [System.MidpointRounding]::AwayFromZero)
        $colIndex = [Math]::Max(0, [Math]::Min($knownSpanCols - 1, $colIndex))
        $markerCols.Add($colIndex)

        $digitNum = $idx + 1
        # Use single digit 1..9 or A..Z if ever > 9 markers so tick markers never widen past 1 cell.
        $markerChar = if ($digitNum -le 9) { [char]([int][char]'0' + $digitNum) } else { [char]([int][char]'A' + ($digitNum - 10)) }
        $preferredRow = if ($null -ne $markerItem.row) { [int]$markerItem.row } else { 1 }
        if ($preferredRow -eq 2 -or $row1Chars[$colIndex] -ne [char]' ') {
            if ($row2Chars[$colIndex] -eq [char]' ') {
                $row2Chars[$colIndex] = $markerChar
                $hasRow2 = $true
            } else {
                # Shift to nearest free neighbor cell on row 2 when exact column already holds another marker.
                $placed = $false
                for ($delta = 1; $delta -lt 5 -and -not $placed; $delta++) {
                    if (($colIndex + $delta) -lt $trackWidth -and $row2Chars[$colIndex + $delta] -eq [char]' ') {
                        $row2Chars[$colIndex + $delta] = $markerChar
                        $hasRow2 = $true
                        $placed = $true
                    } elseif (($colIndex - $delta) -ge 0 -and $row2Chars[$colIndex - $delta] -eq [char]' ') {
                        $row2Chars[$colIndex - $delta] = $markerChar
                        $hasRow2 = $true
                        $placed = $true
                    }
                }
            }
        } else {
            $row1Chars[$colIndex] = $markerChar
        }
        $keyEntries.Add("$markerChar $($markerItem.label)")
    }

    if ($hasRow2) {
        $lines.Add((New-TangoScreenLine -Text ($indent + (-join $row2Chars).TrimEnd()) -Ink 'ash'))
    }
    $row1Text = (-join $row1Chars).TrimEnd()
    if (-not [string]::IsNullOrWhiteSpace($row1Text)) {
        $lines.Add((New-TangoScreenLine -Text ($indent + $row1Text) -Ink 'ash'))
    }

    # Build ruler track cells: base rule -> open-end dotted tail -> bands -> marker ticks -> ember now dot.
    $trackCells = New-Object object[] $trackWidth
    for ($i = 0; $i -lt $trackWidth; $i++) {
        if ($isOpenEnd -and $i -ge $knownSpanCols) {
            $trackCells[$i] = @{ ch = $midDotGlyph; ink = 'dim' }
        } else {
            $trackCells[$i] = @{ ch = $ruleGlyph; ink = 'dim' }
        }
    }

    $bands = @($Ruler.bands)
    foreach ($bandItem in $bands) {
        $fromPos = [Math]::Max(0.0, [Math]::Min(1.0, [double]$bandItem.from))
        $toPos = [Math]::Max(0.0, [Math]::Min(1.0, [double]$bandItem.to))
        $fromCol = [int][Math]::Round($fromPos * [double]($knownSpanCols - 1), 0, [System.MidpointRounding]::AwayFromZero)
        $toCol = [int][Math]::Round($toPos * [double]($knownSpanCols - 1), 0, [System.MidpointRounding]::AwayFromZero)
        for ($c = [Math]::Min($fromCol, $toCol); $c -le [Math]::Max($fromCol, $toCol); $c++) {
            $trackCells[$c] = @{ ch = $bandGlyph; ink = 'plum-text' }
        }
    }

    foreach ($markerCol in $markerCols) {
        $trackCells[$markerCol] = @{ ch = $tickGlyph; ink = 'verdigris' }
    }

    if ($null -ne $Ruler.now) {
        $nowNorm = [Math]::Max(0.0, [Math]::Min(1.0, [double]$Ruler.now))
        $nowCol = [int][Math]::Round($nowNorm * [double]($knownSpanCols - 1), 0, [System.MidpointRounding]::AwayFromZero)
        $trackCells[$nowCol] = @{ ch = $nowDotGlyph; ink = 'ember' }
    }

    # Coalesce consecutive cells with the same ink so ANSI output stays compact.
    $trackSpans = New-Object System.Collections.Generic.List[object]
    $trackSpans.Add((New-TangoScreenSpan -Text $indent -Ink 'ash'))
    $runInk = [string]$trackCells[0].ink
    $runText = [string]$trackCells[0].ch
    for ($i = 1; $i -lt $trackWidth; $i++) {
        $cellInk = [string]$trackCells[$i].ink
        if ($cellInk -eq $runInk) {
            $runText += [string]$trackCells[$i].ch
        } else {
            $trackSpans.Add((New-TangoScreenSpan -Text $runText -Ink $runInk))
            $runInk = $cellInk
            $runText = [string]$trackCells[$i].ch
        }
    }
    $trackSpans.Add((New-TangoScreenSpan -Text $runText -Ink $runInk))
    $lines.Add((New-TangoScreenLine -Spans $trackSpans.ToArray()))

    # Endpoint labels directly beneath track: left, optional '(log scale)' center, right.
    $endpointChars = New-Object char[] $trackWidth
    for ($i = 0; $i -lt $trackWidth; $i++) {
        $endpointChars[$i] = [char]' '
    }
    $leftText = [string]$Ruler.left
    $rightText = [string]$Ruler.right
    for ($i = 0; $i -lt $leftText.Length -and $i -lt $trackWidth; $i++) {
        $endpointChars[$i] = $leftText[$i]
    }
    $rightStart = [Math]::Max($leftText.Length + 2, $trackWidth - $rightText.Length)
    for ($i = 0; $i -lt $rightText.Length -and ($rightStart + $i) -lt $trackWidth; $i++) {
        $endpointChars[$rightStart + $i] = $rightText[$i]
    }
    if ([string]$Ruler.scale -eq 'log') {
        $logTag = '(log scale)'
        $logStart = [int][Math]::Floor(($trackWidth - $logTag.Length) / 2)
        if ($logStart -gt ($leftText.Length + 1) -and ($logStart + $logTag.Length + 1) -lt $rightStart) {
            for ($i = 0; $i -lt $logTag.Length; $i++) {
                $endpointChars[$logStart + $i] = $logTag[$i]
            }
        }
    }
    $lines.Add((New-TangoScreenLine -Text ($indent + (-join $endpointChars).TrimEnd()) -Ink 'ash'))

    # Key line under the ruler: numbered ticks, now dot (if present), and shaded bands (if present).
    $keyItems = New-Object System.Collections.Generic.List[string]
    foreach ($entry in $keyEntries) {
        $keyItems.Add($entry)
    }
    if ($null -ne $Ruler.now) {
        $keyItems.Add("$nowDotGlyph now")
    }
    foreach ($bandItem in $bands) {
        $keyItems.Add("$bandGlyph $($bandItem.label)")
    }
    if ($keyItems.Count -gt 0) {
        $joinedKey = "${indent}key: " + ($keyItems.ToArray() -join " $midDotGlyph ")
        foreach ($wrappedKey in @(Split-TangoWrapLines -Text $joinedKey -MaxWidth $Width)) {
            $lines.Add((New-TangoScreenLine -Text $wrappedKey -Ink 'ash'))
        }
    }

    return $lines.ToArray()
}

function Build-FractionClockDeepPageBodyLines {
    <#
    What it does:
      Assembles all body ScreenLines for one deep page in strict tangoSHELL order:
      headline (ember) + headline_accent (bone) + M/C/S, subline, optional year keeper line,
      optional 'now, written out' 24-decimal display, main ruler + key, optional zoom ruler,
      off_line, optional for_scale, optional you_here, 3 facts, optional anno Domini anchor/Pilate
      lines, and the why-line.
    Inputs:
      DeepModel [hashtable] - recomputed rung model from Build-FractionClockDeepRungModel.
      Width [int] - target terminal width in columns (default 100).
    Outputs:
      Array of ScreenLine hashtables strictly <= Width columns.
    Units:
      Terminal widths in columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$DeepModel,
        [int]$Width = 100
    )

    $midDotGlyph = $Script:DeepPageGlyph.MidDot
    $bodyLines = New-Object System.Collections.Generic.List[object]

    # 1. Headline (ember/orange) + headline_accent (bone) + provenance tag (ash).
    $headlineText = [string]$DeepModel.headline
    $accentText = [string]$DeepModel.headline_accent
    $provText = [string]$DeepModel.provenance
    $combinedHeadlineLen = $headlineText.Length + 3 + $accentText.Length + 3 + $provText.Length
    if ($combinedHeadlineLen -le $Width) {
        $headlineSpans = @(
            (New-TangoScreenSpan -Text $headlineText -Ink 'ember'),
            (New-TangoScreenSpan -Text " $midDotGlyph " -Ink 'ash'),
            (New-TangoScreenSpan -Text $accentText -Ink 'bone'),
            (New-TangoScreenSpan -Text "  $provText" -Ink 'ash')
        )
        $bodyLines.Add((New-TangoScreenLine -Spans $headlineSpans))
    } else {
        foreach ($chunk in @(Split-TangoWrapLines -Text $headlineText -MaxWidth $Width)) {
            $bodyLines.Add((New-TangoScreenLine -Text $chunk -Ink 'ember'))
        }
        $bodyLines.Add((New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text $accentText -Ink 'bone'),
            (New-TangoScreenSpan -Text "  $provText" -Ink 'ash')
        )))
    }

    # 2. Subline (ash for readable contrast on soot).
    foreach ($subChunk in @(Split-TangoWrapLines -Text ([string]$DeepModel.subline) -MaxWidth $Width)) {
        $bodyLines.Add((New-TangoScreenLine -Text $subChunk -Ink 'ash'))
    }

    # 3. Year rung anno Domini dim keeper line (when present).
    if (-not [string]::IsNullOrWhiteSpace([string]$DeepModel.keeperLine)) {
        foreach ($keeperChunk in @(Split-TangoWrapLines -Text ([string]$DeepModel.keeperLine) -MaxWidth $Width)) {
            $bodyLines.Add((New-TangoScreenLine -Text $keeperChunk -Ink 'ash'))
        }
    }

    # 4. Second rung 'now, written out' to 24 decimal places with aligned unit row and AD date line.
    if ($null -ne $DeepModel.nowWrittenOut) {
        $writtenOut = $DeepModel.nowWrittenOut
        $bodyLines.Add((New-TangoScreenLine -Text ''))
        $bodyLines.Add((New-TangoScreenLine -Text $writtenOut.dateLine -Ink 'bone'))
        $timeSpans = New-Object System.Collections.Generic.List[object]
        $timeSpans.Add((New-TangoScreenSpan -Text $writtenOut.hmsPrefix -Ink 'bone'))
        if (-not [string]::IsNullOrEmpty($writtenOut.knownPrefix)) {
            $timeSpans.Add((New-TangoScreenSpan -Text $writtenOut.knownPrefix -Ink 'ember'))
        }
        if (-not [string]::IsNullOrEmpty($writtenOut.unknownSuffix)) {
            $timeSpans.Add((New-TangoScreenSpan -Text $writtenOut.unknownSuffix -Ink 'ash'))
        }
        $timeSpans.Add((New-TangoScreenSpan -Text ' UTC  ' -Ink 'bone'))
        $timeSpans.Add((New-TangoScreenSpan -Text $writtenOut.uncertaintyDisplay -Ink 'plum-text'))
        $timeSpans.Add((New-TangoScreenSpan -Text '  M' -Ink 'ash'))
        $bodyLines.Add((New-TangoScreenLine -Spans $timeSpans.ToArray()))
        $bodyLines.Add((New-TangoScreenLine -Text $writtenOut.unitRow -Ink 'ash'))
        foreach ($keyChunk in @(Split-TangoWrapLines -Text $writtenOut.keyLine -MaxWidth $Width)) {
            $bodyLines.Add((New-TangoScreenLine -Text $keyChunk -Ink 'ash'))
        }
    }

    # 5. Main ruler with numbered ticks and key.
    $bodyLines.Add((New-TangoScreenLine -Text ''))
    foreach ($rulerLine in (Build-FractionClockDeepRulerLines -Ruler $DeepModel.ruler -Width $Width)) {
        $bodyLines.Add($rulerLine)
    }

    # 6. Optional zoom ruler (including universe-zoom.json with zoom headline/subline when present).
    if ($null -ne $DeepModel.zoom) {
        $bodyLines.Add((New-TangoScreenLine -Text ''))
        $zoomObj = $DeepModel.zoom
        if ($zoomObj.Contains('headline') -and -not [string]::IsNullOrWhiteSpace([string]$zoomObj.headline)) {
            $zoomHeading = "zoom $midDotGlyph $($zoomObj.title)"
            $bodyLines.Add((New-TangoScreenLine -Text $zoomHeading -Ink 'ash'))
            $bodyLines.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text ([string]$zoomObj.headline) -Ink 'ember'),
                (New-TangoScreenSpan -Text " $midDotGlyph " -Ink 'ash'),
                (New-TangoScreenSpan -Text ([string]$zoomObj.headline_accent) -Ink 'bone')
            )))
            foreach ($zoomSub in @(Split-TangoWrapLines -Text ([string]$zoomObj.subline) -MaxWidth $Width)) {
                $bodyLines.Add((New-TangoScreenLine -Text $zoomSub -Ink 'ash'))
            }
            foreach ($zoomLine in (Build-FractionClockDeepRulerLines -Ruler $zoomObj -Width $Width)) {
                $bodyLines.Add($zoomLine)
            }
        } else {
            foreach ($zoomLine in (Build-FractionClockDeepRulerLines -Ruler $zoomObj -Width $Width -SectionLabel "zoom $midDotGlyph $($zoomObj.title)")) {
                $bodyLines.Add($zoomLine)
            }
        }
    }

    # 7. Off-line comparing laptop accuracy against this rung's scale.
    $bodyLines.Add((New-TangoScreenLine -Text ''))
    foreach ($offChunk in @(Split-TangoWrapLines -Text ([string]$DeepModel.off_line) -MaxWidth $Width)) {
        $bodyLines.Add((New-TangoScreenLine -Text $offChunk -Ink 'plum-text'))
    }

    # 8. Optional for_scale and you_here ledgers (dot leaders bounded to Width).
    if (@($DeepModel.for_scale).Count -gt 0) {
        $bodyLines.Add((New-TangoScreenLine -Text ''))
        $bodyLines.Add((New-TangoScreenLine -Text (Format-TangoSectionHeader -Label 'FOR SCALE' -Width $Width) -Ink 'ash'))
        foreach ($scaleRow in @($DeepModel.for_scale)) {
            foreach ($ledgerRow in @(Format-TangoLedgerLine -Key ([string]$scaleRow.label) -Value ([string]$scaleRow.value) -Width $Width -KeyInk 'ash' -ValueInk 'bone')) {
                $bodyLines.Add((New-TangoScreenLine -Text $ledgerRow -Ink 'bone'))
            }
        }
    }

    if (@($DeepModel.you_here).Count -gt 0) {
        $bodyLines.Add((New-TangoScreenLine -Text ''))
        $bodyLines.Add((New-TangoScreenLine -Text (Format-TangoSectionHeader -Label 'YOU, HERE' -Width $Width) -Ink 'ash'))
        foreach ($youRow in @($DeepModel.you_here)) {
            foreach ($ledgerRow in @(Format-TangoLedgerLine -Key ([string]$youRow.label) -Value ([string]$youRow.value) -Width $Width -KeyInk 'ash' -ValueInk 'bone')) {
                $bodyLines.Add((New-TangoScreenLine -Text $ledgerRow -Ink 'bone'))
            }
        }
    }

    # 9. Three sourced facts + optional anno Domini Nativity/Crucifixion lines on century & millennium.
    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $bodyLines.Add((New-TangoScreenLine -Text (Format-TangoSectionHeader -Label 'FACTS' -Width $Width) -Ink 'ash'))
    $factsArray = @($DeepModel.facts)
    for ($factIndex = 0; $factIndex -lt $factsArray.Count; $factIndex++) {
        $factPrefix = "  $($factIndex + 1). "
        $wrappedFact = @(Split-TangoWrapLines -Text ($factPrefix + $factsArray[$factIndex]) -MaxWidth $Width)
        foreach ($factChunk in $wrappedFact) {
            $bodyLines.Add((New-TangoScreenLine -Text $factChunk -Ink 'bone'))
        }
    }

    if (@($DeepModel.annoDominiFacts).Count -gt 0) {
        foreach ($adItem in @($DeepModel.annoDominiFacts)) {
            $adLine = "  $($adItem.text) ($($adItem.provenance), $($adItem.provenanceNote))"
            foreach ($adChunk in @(Split-TangoWrapLines -Text $adLine -MaxWidth $Width)) {
                $bodyLines.Add((New-TangoScreenLine -Text $adChunk -Ink 'ash'))
            }
        }
    }

    # 10. Why-line (split any embedded newlines cleanly and wrap to Width).
    $bodyLines.Add((New-TangoScreenLine -Text ''))
    $whyParts = ([string]$DeepModel.why) -split "`r?`n"
    foreach ($whyPart in $whyParts) {
        if ([string]::IsNullOrWhiteSpace($whyPart)) {
            continue
        }
        foreach ($whyChunk in @(Split-TangoWrapLines -Text $whyPart -MaxWidth $Width)) {
            $bodyLines.Add((New-TangoScreenLine -Text $whyChunk -Ink 'ash'))
        }
    }

    return $bodyLines.ToArray()
}

function Build-FractionClockDeepPageScreen {
    <#
    What it does:
      Builds one complete deep-page Screen hashtable for New-TangoScreen / Invoke-TangoScreenSession.
    Inputs:
      RungId [string] - canonical ladder rung ID ('yocto'..'universe').
      V2Data [hashtable] - canonical v2 report built by Build-FractionClockV2Data.
      Width [int] - target terminal width in columns (default 100).
      DataDir [string] - optional override directory containing the rung JSON files.
    Outputs:
      Screen hashtable with id 'deep-<rung>', rungId '<rung>', '?' whyItems, and footer.
    Units:
      Width in terminal columns; ages in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$RungId,
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100,
        [string]$DataDir = ''
    )

    $midDotGlyph = $Script:DeepPageGlyph.MidDot
    $deepModel = Build-FractionClockDeepRungModel -RungId $RungId -V2Data $V2Data -DataDir $DataDir
    $homeData = $V2Data.home

    $versionText = if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        [string]$V2Data.version
    } else {
        '2.0.0-dev'
    }

    $whatLine = if ($RungId -eq 'second') {
        "the second: where now sits written to 24 decimal places, with digits past live $($Script:DeepPageGlyph.PlusMinus) masked as --"
    } elseif ($RungId -eq 'universe') {
        'the universe rung: Planck 2018 standard-model age with start . -- and a log zoom back to ~1 s'
    } else {
        "deep page for $($deepModel.title), with numbered ticks, off-line, facts, and why"
    }

    $whyItems = New-Object System.Collections.Generic.List[object]
    $whyItems.Add([ordered]@{
        label      = $RungId
        reason     = [string]$deepModel.why
        source     = [string]$deepModel.source
        provenance = [string]$deepModel.provenance
        age        = "$($deepModel.ageSeconds) s ago"
    })
    if ($null -ne $homeData.primaryHost) {
        $whyItems.Add([ordered]@{
            label      = 'live clock'
            reason     = 'SNTP offset and +- bound applied to live rung calculations'
            source     = "sntp:$($homeData.primaryHost)"
            provenance = 'M'
            age        = "$($homeData.ageSeconds) s ago"
        })
    } else {
        $whyItems.Add([ordered]@{
            label      = 'live clock'
            reason     = 'offline mode; live +- bound degraded to --'
            source     = 'dotnet:DateTime.UtcNow'
            provenance = 'M'
            age        = '0 s ago'
        })
    }
    foreach ($adItem in @($deepModel.annoDominiFacts)) {
        $whyItems.Add([ordered]@{
            label      = 'anno Domini'
            reason     = "$($adItem.text) ($($adItem.provenanceNote))"
            source     = 'research/anno-domini.md'
            provenance = [string]$adItem.provenance
        })
    }

    $bodyLines = Build-FractionClockDeepPageBodyLines -DeepModel $deepModel -Width $Width
    return New-TangoScreen `
        -Id "deep-$RungId" `
        -Title ("fraction clock $versionText $midDotGlyph $($deepModel.title)") `
        -LocalTime ([string]$homeData.localTime) `
        -WhatYouAreLookingAt $whatLine `
        -Lines $bodyLines `
        -Footer 'left/right prev/next rung   b back to ladder   ? why   q done' `
        -WhyItems $whyItems.ToArray() `
        -AllowFix $false `
        -RungId $RungId
}

function Build-FractionClockAllDeepPages {
    <#
    What it does:
      Builds all 25 deep-page Screen objects in ladder order (yocto through universe).
    Inputs:
      V2Data [hashtable] - canonical v2 report built by Build-FractionClockV2Data.
      Width [int] - target terminal width in columns (default 100).
      DataDir [string] - optional override directory containing the rung JSON files.
    Outputs:
      Array of 25 Screen hashtables ordered yocto..universe.
    Units:
      Width in terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [int]$Width = 100,
        [string]$DataDir = ''
    )

    $pagesList = New-Object System.Collections.Generic.List[object]
    foreach ($rungId in $Script:DeepPageLadderOrder) {
        $pagesList.Add((Build-FractionClockDeepPageScreen -RungId $rungId -V2Data $V2Data -Width $Width -DataDir $DataDir))
    }
    return $pagesList.ToArray()
}
