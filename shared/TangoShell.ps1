# shared/TangoShell.ps1
# Minimal tangoSHELL runtime for Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux),
# strictly 7-bit ASCII.
# Scope: only primitives needed by 01-fraction-clock today (no dither meter, no corner frames).
#
# Exit rule (hummer-warn-1, declared in JSON report):
#   0 ok, 1 warn (3 under -Strict), 2 usage, 3 failed, 4 crashed.
#
# One stated bend (per SKILL.md):
#   On unhandled crash (exit 4), no new error word is added outside the closed
#   tangoSHELL error word list. Instead Invoke-TangoMain prints "exit 4 <dot> crashed"
#   followed by a "why ..... <exception message>" line (or structured JSON when -Json).

$Script:TangoGlyph = @{
    TriRight  = [string][char]0x25B8
    Mark      = 't' + [char]0x25B8
    Dash      = [string][char]0x2500
    MidDot    = [string][char]0x00B7
    PlusMinus = [string][char]0x00B1
    Cross     = [string][char]0x2715
}

$Script:TangoRgb = @{
    'soot'      = @(14, 11, 10)
    'dim'       = @(92, 74, 66)
    'ash'       = @(138, 124, 115)
    'bone'      = @(232, 222, 214)
    'ember'     = @(208, 98, 63)
    'auburn'    = @(181, 69, 42)
    'plum-text' = @(157, 107, 164)
    'verdigris' = @(95, 164, 143)
    'ok'        = @(107, 158, 120)
    'warn'      = @(217, 164, 65)
    'fail'      = @(201, 74, 74)
}

$Script:TangoErrorWords = @(
    'overflow', 'usage', 'unreachable', 'fake', 'smooth', 'precision',
    'hype', 'contrast', 'silent', 'stale', 'idle', 'hue'
)

function Test-TangoIsWindows {
    <# Returns $true on Windows (PS 5.1 or PS 7+) and $false on Linux/macOS. #>
    if ($PSVersionTable.PSEdition -eq 'Core') {
        return [bool]$IsWindows
    }
    return ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
}

function Set-TangoConsoleUtf8 {
    <# Sets console output encoding to UTF-8 without BOM when attached to a console. #>
    try {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
    } catch {
        # Ignore when stdout is redirected or no console handle exists.
    }
}

function Test-TangoColorEnabled {
    <# Returns $true when 24-bit ANSI colour should be emitted. #>
    param([switch]$Plain)
    if ($Plain) { return $false }
    if (-not [string]::IsNullOrEmpty($env:NO_COLOR)) { return $false }
    return $true
}

function Format-TangoInk {
    <# Wraps text in 24-bit ANSI foreground escape codes when colour is enabled. #>
    param(
        [string]$Text,
        [string]$Ink,
        [switch]$ColorEnabled
    )
    if ([string]::IsNullOrEmpty($Text)) { return '' }
    if (-not $ColorEnabled) { return $Text }
    if (-not $Script:TangoRgb.ContainsKey($Ink)) { return $Text }
    $rgb = $Script:TangoRgb[$Ink]
    $esc = [char]27
    return "$esc[38;2;$($rgb[0]);$($rgb[1]);$($rgb[2])m$Text$esc[0m"
}

function Remove-TangoAnsi {
    <# Strips ANSI CSI sequences so visible column width can be measured accurately. #>
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    $esc = [char]27
    return [regex]::Replace($Text, "$esc\[[0-9;]*m", '')
}

function Get-TangoWidth {
    <# Measures terminal column width from RawUI, Console.WindowWidth, or 80 fallback. #>
    param([int]$Width = 0)
    $measured = 0
    if ($Width -gt 0) {
        $measured = $Width
    } else {
        try {
            if ($null -ne $Host -and $null -ne $Host.UI -and $null -ne $Host.UI.RawUI) {
                $measured = [int]$Host.UI.RawUI.WindowSize.Width
            }
        } catch {
            $measured = 0
        }
        if ($measured -le 0) {
            try {
                if (-not [Console]::IsOutputRedirected) {
                    $measured = [int][Console]::WindowWidth
                }
            } catch {
                $measured = 0
            }
        }
        if ($measured -le 0) {
            $measured = 80
        }
    }
    if ($measured -lt 24) { return 24 }
    return $measured
}

function Test-TangoIsNonIntegerNumeric {
    <# Returns $true for floating-point or decimal values (non-integer numeric types). #>
    param($Value)
    return ($Value -is [single] -or $Value -is [double] -or $Value -is [decimal])
}

function New-TangoReading {
    <# Creates a canonical reading with provenance (M/C/S), source, uncertainty, and age. #>
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        $Value,
        [string]$Unit = '',
        $Uncertainty = $null,
        [Parameter(Mandatory = $true)][ValidateSet('M', 'C', 'S')][string]$Provenance,
        [Parameter(Mandatory = $true)][string]$Source,
        [string[]]$Inputs = @(),
        $ObservedAtUtc = $null,
        $ValiditySeconds = $null,
        [string]$Reason = '',
        [string]$Note = ''
    )
    if ($Provenance -eq 'C' -and ($null -eq $Inputs -or $Inputs.Count -eq 0)) {
        throw "Computed reading '$Key' requires non-empty -Inputs."
    }
    if ($null -eq $Value -and [string]::IsNullOrWhiteSpace($Reason)) {
        throw "Unknown reading '$Key' requires non-empty -Reason."
    }
    if ($null -ne $Value -and (Test-TangoIsNonIntegerNumeric $Value) -and ($null -eq (Get-TangoDecimalPlaces -Uncertainty $Uncertainty))) {
        # Real data with a decimal and no stated uncertainty degrades to -- instead of crashing.
        $Value = $null
        $Uncertainty = $null
        if ([string]::IsNullOrWhiteSpace($Reason)) {
            $Reason = 'no uncertainty'
        }
    }
    $obsStr = $null
    if ($null -ne $ObservedAtUtc) {
        $obsStr = ([DateTime]$ObservedAtUtc).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    } else {
        $obsStr = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    }
    return [ordered]@{
        key             = $Key
        value           = $Value
        unit            = $Unit
        uncertainty     = $Uncertainty
        provenance      = $Provenance
        source          = $Source
        inputs          = @($Inputs)
        observedAtUtc   = $obsStr
        validitySeconds = $ValiditySeconds
        reason          = $Reason
        note            = $Note
    }
}

function Get-TangoHeat {
    <# Computes reading age in seconds, heat state (hot/warm/held/unknown), and ink. #>
    param(
        [Parameter(Mandatory = $true)]$Reading,
        $NowUtc = $null
    )
    if ($null -eq $Reading.value) {
        return [ordered]@{ ageSeconds = $null; state = 'unknown'; ink = 'ash' }
    }
    $refNow = if ($null -ne $NowUtc) { ([DateTime]$NowUtc).ToUniversalTime() } else { [DateTime]::UtcNow }
    $ageSec = $null
    if (-not [string]::IsNullOrWhiteSpace([string]$Reading.observedAtUtc)) {
        $parsed = [DateTime]::Parse(
            [string]$Reading.observedAtUtc,
            [System.Globalization.CultureInfo]::InvariantCulture,
            [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
        )
        $ageSec = [Math]::Max(0.0, ($refNow - $parsed).TotalSeconds)
    }
    if ($null -eq $Reading.validitySeconds -or $null -eq $ageSec) {
        return [ordered]@{ ageSeconds = $ageSec; state = 'warm'; ink = 'bone' }
    }
    $v = [double]$Reading.validitySeconds
    if ($v -le 0) {
        return [ordered]@{ ageSeconds = $ageSec; state = 'held'; ink = 'plum-text' }
    }
    if ($ageSec -lt ($v / 4.0)) {
        return [ordered]@{ ageSeconds = $ageSec; state = 'hot'; ink = 'ember' }
    }
    if ($ageSec -lt $v) {
        return [ordered]@{ ageSeconds = $ageSec; state = 'warm'; ink = 'bone' }
    }
    return [ordered]@{ ageSeconds = $ageSec; state = 'held'; ink = 'plum-text' }
}

function Format-TangoAge {
    <# Formats elapsed age in seconds into compact lowercase text. #>
    param($AgeSeconds)
    if ($null -eq $AgeSeconds) { return 'age --' }
    $s = [double]$AgeSeconds
    if ($s -lt 60.0) {
        return ([int][Math]::Floor($s)).ToString([System.Globalization.CultureInfo]::InvariantCulture) + ' s ago'
    }
    if ($s -lt 3600.0) {
        return ([int][Math]::Floor($s / 60.0)).ToString([System.Globalization.CultureInfo]::InvariantCulture) + ' m ago'
    }
    if ($s -lt 86400.0) {
        return ([int][Math]::Floor($s / 3600.0)).ToString([System.Globalization.CultureInfo]::InvariantCulture) + ' h ago'
    }
    return ([int][Math]::Floor($s / 86400.0)).ToString([System.Globalization.CultureInfo]::InvariantCulture) + ' d ago'
}

function Get-TangoDecimalPlaces {
    <# Computes decimal places matching uncertainty magnitude (0..6). #>
    param($Uncertainty)
    if ($null -eq $Uncertainty) { return $null }
    if ($Uncertainty -is [string]) { return $null }
    $u = [double]$Uncertainty
    if ($u -le 0.0 -or [double]::IsNaN($u) -or [double]::IsInfinity($u)) { return $null }
    $raw = -1.0 * [Math]::Log10($u)
    $d = [int][Math]::Ceiling($raw)
    if ($d -lt 0) { return 0 }
    if ($d -gt 6) { return 6 }
    return $d
}

function Get-TangoBoundRoundedUp {
    <#
    What it does:
      Rounds a bound away from zero at the decimals its own size allows (Get-TangoDecimalPlaces),
      so a shown bound never claims more than was measured: 0.1033 -> 0.2, 0.03 -> 0.03, 1.2 -> 2.
    Inputs:
      Bound [double or $null].
    Outputs:
      [double] or $null when the bound is unknown, not a number, or not above zero.
    Why:
      Rounding to nearest can shrink a bound (0.1033 shown as 0.1), and a change of 0.14 would
      then look as if it sat inside its bound.
    #>
    param($Bound)
    $decimals = Get-TangoDecimalPlaces -Uncertainty $Bound
    if ($null -eq $decimals) { return $null }
    $scale = [Math]::Pow(10.0, $decimals)
    # Round the scaled value to 9 places first, so 0.1 * 10 = 1.0000000000000002 does not become 2.
    $scaled = [Math]::Round([double]$Bound * $scale, 9)
    return ([Math]::Ceiling($scaled) / $scale)
}

function Format-TangoBound {
    <# Formats a bound rounded up (Get-TangoBoundRoundedUp) at its own decimals; '--' when unknown. #>
    param($Bound)
    $roundedUp = Get-TangoBoundRoundedUp -Bound $Bound
    if ($null -eq $roundedUp) { return '--' }
    return Format-TangoPrecisionValue -Value $roundedUp -Uncertainty $roundedUp
}

function Format-TangoPrecisionValue {
    <# Formats a reading value so displayed digits never exceed measured uncertainty. #>
    param(
        $Value,
        $Uncertainty = $null
    )
    if ($null -eq $Value) { return '--' }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($Value -is [byte] -or $Value -is [int16] -or $Value -is [int32] -or $Value -is [int64] -or
        $Value -is [single] -or $Value -is [double] -or $Value -is [decimal]) {
        $num = [double]$Value
        $decimals = Get-TangoDecimalPlaces -Uncertainty $Uncertainty
        if ($null -ne $decimals) {
            $rounded = [Math]::Round($num, $decimals, [System.MidpointRounding]::AwayFromZero)
            $fmt = if ($decimals -eq 0) { '0' } else { '0.' + ('0' * $decimals) }
            return $rounded.ToString($fmt, $inv)
        }
        if ($Value -is [byte] -or $Value -is [int16] -or $Value -is [int32] -or $Value -is [int64]) {
            return ([int64]$Value).ToString('0', $inv)
        }
        return '--'
    }
    return [string]$Value
}

function Format-TangoReadingText {
    <# Formats a reading into display text and resolved heat metadata. #>
    param(
        [Parameter(Mandatory = $true)]$Reading,
        $NowUtc = $null
    )
    $heat = Get-TangoHeat -Reading $Reading -NowUtc $NowUtc
    $dot = ' ' + $Script:TangoGlyph.MidDot + ' '
    if ($null -eq $Reading.value) {
        $parts = @(('-- (' + [string]$Reading.reason + ')'), [string]$Reading.provenance)
        if (-not [string]::IsNullOrWhiteSpace([string]$Reading.note)) {
            $parts += [string]$Reading.note
        }
        return [ordered]@{
            text = ($parts -join $dot)
            ink  = $heat.ink
            heat = $heat
        }
    }

    $valStr = Format-TangoPrecisionValue -Value $Reading.value -Uncertainty $Reading.uncertainty
    $main = $valStr
    if ($null -ne $Reading.uncertainty) {
        if ([string]$Reading.uncertainty -eq '--') {
            $main = $main + ' ' + $Script:TangoGlyph.PlusMinus + ' --'
        } else {
            $uncStr = Format-TangoPrecisionValue -Value $Reading.uncertainty -Uncertainty $Reading.uncertainty
            $main = $main + ' ' + $Script:TangoGlyph.PlusMinus + $uncStr
        }
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Reading.unit)) {
        $main = $main + ' ' + [string]$Reading.unit
    }

    $parts = @($main, [string]$Reading.provenance)
    if ($null -ne $heat.ageSeconds) {
        $parts += (Format-TangoAge -AgeSeconds $heat.ageSeconds)
    }
    if (-not [string]::IsNullOrWhiteSpace([string]$Reading.note)) {
        $parts += [string]$Reading.note
    }
    return [ordered]@{
        text = ($parts -join $dot)
        ink  = $heat.ink
        heat = $heat
    }
}

function New-TangoCheck {
    <# Creates a check outcome record (OK, WARN, or FAIL) with provenance and source. #>
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][ValidateSet('OK', 'WARN', 'FAIL')][string]$Status,
        [Parameter(Mandatory = $true)][string]$Detail,
        [Parameter(Mandatory = $true)][ValidateSet('M', 'C', 'S')][string]$Provenance,
        [Parameter(Mandatory = $true)][string]$Source,
        $ObservedAtUtc = $null
    )
    $obs = if ($null -ne $ObservedAtUtc) {
        ([DateTime]$ObservedAtUtc).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    } else {
        [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    }
    return [ordered]@{
        key           = $Key
        status        = $Status
        detail        = $Detail
        provenance    = $Provenance
        source        = $Source
        observedAtUtc = $obs
    }
}

function New-TangoError {
    <# Creates an error record constrained to the closed tangoSHELL error word list. #>
    param(
        [Parameter(Mandatory = $true)][string]$Word,
        [Parameter(Mandatory = $true)][string]$Why,
        [Parameter(Mandatory = $true)][string]$Try
    )
    if ($Script:TangoErrorWords -notcontains $Word) {
        throw "Error word '$Word' is outside closed tangoSHELL list."
    }
    if ([string]::IsNullOrWhiteSpace($Why) -or [string]::IsNullOrWhiteSpace($Try)) {
        throw "Error '$Word' requires non-empty -Why and -Try."
    }
    return [ordered]@{
        word = $Word
        why  = $Why
        try  = $Try
    }
}

function New-TangoUsageException {
    <# Creates an ArgumentException tagged so Invoke-TangoMain maps it to exit 2. #>
    param(
        [Parameter(Mandatory = $true)][string]$Why,
        [string]$Try = 'check flags and re-run'
    )
    $ex = New-Object System.ArgumentException($Why)
    $ex.Data['TangoExitCode'] = 2
    $ex.Data['TangoTry'] = $Try
    return $ex
}

function New-TangoSection {
    <# Creates a named report section holding readings and optional structured rows. #>
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Label,
        [object[]]$Readings = @(),
        [object[]]$Rows = @()
    )
    return [ordered]@{
        id       = $Id
        label    = $Label.ToUpperInvariant()
        readings = @($Readings)
        rows     = @($Rows)
    }
}

function Get-TangoExitCode {
    <# Resolves exit code under hummer-warn-1 (0 ok, 1 warn or 3 if -Strict, 3 fail). #>
    param(
        [object[]]$Checks = @(),
        [object[]]$Errors = @(),
        [switch]$Strict
    )
    if ($null -ne $Errors -and $Errors.Count -gt 0) {
        foreach ($e in $Errors) {
            if ($e.word -eq 'usage') { return 2 }
        }
        return 3
    }
    $hasFail = $false
    $hasWarn = $false
    if ($null -ne $Checks) {
        foreach ($c in $Checks) {
            if ($c.status -eq 'FAIL') { $hasFail = $true }
            elseif ($c.status -eq 'WARN') { $hasWarn = $true }
        }
    }
    if ($hasFail) { return 3 }
    if ($hasWarn) {
        if ($Strict) { return 3 }
        return 1
    }
    return 0
}

function New-TangoReport {
    <# Builds the canonical JSON-truth report object from sections, checks, and errors. #>
    param(
        [Parameter(Mandatory = $true)][string]$Instrument,
        [object[]]$Sections = @(),
        [object[]]$Checks = @(),
        [object[]]$Errors = @(),
        [int]$ExitCode = -1,
        [switch]$Strict,
        $GeneratedAtUtc = $null
    )
    $gen = if ($null -ne $GeneratedAtUtc) {
        ([DateTime]$GeneratedAtUtc).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    } else {
        [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
    }
    $code = if ($ExitCode -ge 0) {
        $ExitCode
    } else {
        Get-TangoExitCode -Checks $Checks -Errors $Errors -Strict:$Strict
    }
    return [ordered]@{
        instrument     = $Instrument
        schemaVersion  = 1
        generatedAtUtc = $gen
        exitRule       = 'hummer-warn-1'
        exitCode       = $code
        sections       = @($Sections)
        checks         = @($Checks)
        errors         = @($Errors)
    }
}

function Split-TangoWrapLines {
    <# Wraps text into lines no wider than MaxWidth without breaking short tokens unnecessarily. #>
    param(
        [string]$Text,
        [int]$MaxWidth
    )
    if ($MaxWidth -lt 1) { $MaxWidth = 1 }
    if ([string]::IsNullOrEmpty($Text)) { return @('') }

    # Hanging indent (clarity pass): continuation lines line up under the text, not at column 0.
    # The indent is the line's leading spaces plus a list marker such as '1. ' when present,
    # e.g. '  2. fact text...' continues at column 5. Capped at a third of the width so a deeply
    # indented line still has room to wrap.
    $hangingIndentLength = 0
    $indentMatch = [regex]::Match($Text, '^( *(?:\d+\. )?)')
    if ($indentMatch.Success) {
        $hangingIndentLength = $indentMatch.Groups[1].Value.Length
    }
    if ($hangingIndentLength -gt [int][Math]::Floor($MaxWidth / 3)) {
        $hangingIndentLength = 0
    }
    $hangingIndentText = ' ' * $hangingIndentLength

    $lines = New-Object System.Collections.Generic.List[string]
    $remaining = $Text
    $lineLimit = $MaxWidth
    $isFirstLine = $true
    while ($remaining.Length -gt $lineLimit) {
        $splitAt = $remaining.LastIndexOf(' ', $lineLimit)
        if ($splitAt -le 0) {
            $chunkText = $remaining.Substring(0, $lineLimit)
            $remaining = $remaining.Substring($lineLimit)
        } else {
            $chunkText = $remaining.Substring(0, $splitAt)
            $remaining = $remaining.Substring($splitAt + 1)
        }
        if ($isFirstLine) {
            $lines.Add($chunkText)
        } else {
            $lines.Add($hangingIndentText + $chunkText)
        }
        # Every line after the first loses the indent's width from its budget.
        $isFirstLine = $false
        $lineLimit = $MaxWidth - $hangingIndentLength
    }
    if ($isFirstLine) {
        $lines.Add($remaining)
    } else {
        $lines.Add($hangingIndentText + $remaining)
    }
    return $lines.ToArray()
}

function Format-TangoSectionHeader {
    <# Formats a section banner strictly within Width. #>
    param(
        [string]$Label,
        [int]$Width,
        [switch]$ColorEnabled
    )
    $d = $Script:TangoGlyph.Dash
    $prefix = $d + $d + ' '
    $upper = $Label.ToUpperInvariant()
    $maxLabel = [Math]::Max(1, $Width - 7)
    if ($upper.Length -gt $maxLabel) {
        $upper = $upper.Substring(0, $maxLabel)
    }
    $used = $prefix.Length + $upper.Length + 1
    $tailCount = [Math]::Max(2, $Width - $used)
    $tail = ($d * $tailCount)
    $p = Format-TangoInk -Text $prefix -Ink 'dim' -ColorEnabled:$ColorEnabled
    $l = Format-TangoInk -Text ($upper + ' ') -Ink 'ash' -ColorEnabled:$ColorEnabled
    $t = Format-TangoInk -Text $tail -Ink 'dim' -ColorEnabled:$ColorEnabled
    return $p + $l + $t
}

function Format-TangoLedgerLine {
    <# Formats "key ..... value" so visible width never exceeds Width. #>
    param(
        [string]$Key,
        [string]$Value,
        [int]$Width,
        [string]$KeyInk = 'ash',
        [string]$ValueInk = 'bone',
        [switch]$ColorEnabled
    )
    $out = New-Object System.Collections.Generic.List[string]
    $safeKey = if ($Key.Length -gt ($Width - 6)) { $Key.Substring(0, [Math]::Max(1, $Width - 6)) } else { $Key }
    $minDots = 2
    $singleNeed = $safeKey.Length + 1 + $minDots + 1 + $Value.Length
    if ($singleNeed -le $Width) {
        $dotCount = $Width - $safeKey.Length - $Value.Length - 2
        $kStr = Format-TangoInk -Text $safeKey -Ink $KeyInk -ColorEnabled:$ColorEnabled
        $dStr = Format-TangoInk -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim' -ColorEnabled:$ColorEnabled
        $vStr = Format-TangoInk -Text $Value -Ink $ValueInk -ColorEnabled:$ColorEnabled
        $out.Add($kStr + $dStr + $vStr)
        return $out.ToArray()
    }

    $maxWrap = [Math]::Max(8, $Width - 2)
    $chunks = @(Split-TangoWrapLines -Text $Value -MaxWidth $maxWrap)
    $first = $chunks[0]
    $firstNeed = $safeKey.Length + 1 + $minDots + 1 + $first.Length
    if ($firstNeed -le $Width) {
        $dotCount = $Width - $safeKey.Length - $first.Length - 2
        $kStr = Format-TangoInk -Text $safeKey -Ink $KeyInk -ColorEnabled:$ColorEnabled
        $dStr = Format-TangoInk -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim' -ColorEnabled:$ColorEnabled
        $vStr = Format-TangoInk -Text $first -Ink $ValueInk -ColorEnabled:$ColorEnabled
        $out.Add($kStr + $dStr + $vStr)
        for ($i = 1; $i -lt $chunks.Count; $i++) {
            $out.Add('  ' + (Format-TangoInk -Text $chunks[$i] -Ink $ValueInk -ColorEnabled:$ColorEnabled))
        }
    } else {
        $dotCount = [Math]::Max($minDots, $Width - $safeKey.Length - 1)
        $kStr = Format-TangoInk -Text $safeKey -Ink $KeyInk -ColorEnabled:$ColorEnabled
        $dStr = Format-TangoInk -Text (' ' + ('.' * $dotCount)) -Ink 'dim' -ColorEnabled:$ColorEnabled
        $out.Add($kStr + $dStr)
        foreach ($c in $chunks) {
            $out.Add('  ' + (Format-TangoInk -Text $c -Ink $ValueInk -ColorEnabled:$ColorEnabled))
        }
    }
    return $out.ToArray()
}

function Format-TangoCheckLine {
    <# Formats a check line ending in [ OK ], [WARN], or [FAIL] within Width. #>
    param(
        [Parameter(Mandatory = $true)]$Check,
        [int]$Width,
        [switch]$ColorEnabled
    )
    $tagPlain = switch ($Check.status) {
        'OK'   { '[ OK ]' }
        'WARN' { '[WARN]' }
        default { '[FAIL]' }
    }
    $tagInk = switch ($Check.status) {
        'OK'   { 'ok' }
        'WARN' { 'warn' }
        default { 'fail' }
    }
    $tagStyled = Format-TangoInk -Text $tagPlain -Ink $tagInk -ColorEnabled:$ColorEnabled
    $detail = [string]$Check.detail
    $key = [string]$Check.key
    $rightWidth = $detail.Length + 1 + $tagPlain.Length
    $minNeed = $key.Length + 4 + $rightWidth
    if ($minNeed -le $Width) {
        $dotCount = $Width - $key.Length - $rightWidth - 2
        $kStr = Format-TangoInk -Text $key -Ink 'ash' -ColorEnabled:$ColorEnabled
        $dStr = Format-TangoInk -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim' -ColorEnabled:$ColorEnabled
        $detStr = Format-TangoInk -Text ($detail + ' ') -Ink 'bone' -ColorEnabled:$ColorEnabled
        return @($kStr + $dStr + $detStr + $tagStyled)
    }

    $lines = New-Object System.Collections.Generic.List[string]
    $safeKey = if ($key.Length -gt ($Width - 10)) { $key.Substring(0, [Math]::Max(1, $Width - 10)) } else { $key }
    $dotCount = [Math]::Max(2, $Width - $safeKey.Length - $tagPlain.Length - 2)
    $kStr = Format-TangoInk -Text $safeKey -Ink 'ash' -ColorEnabled:$ColorEnabled
    $dStr = Format-TangoInk -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim' -ColorEnabled:$ColorEnabled
    $lines.Add($kStr + $dStr + $tagStyled)
    if (-not [string]::IsNullOrWhiteSpace($detail)) {
        $wrap = @(Split-TangoWrapLines -Text $detail -MaxWidth ([Math]::Max(8, $Width - 2)))
        foreach ($w in $wrap) {
            $lines.Add('  ' + (Format-TangoInk -Text $w -Ink 'bone' -ColorEnabled:$ColorEnabled))
        }
    }
    return $lines.ToArray()
}

function Format-TangoErrorLines {
    <# Formats an error block ("X word", "why .....", "try .....") within Width. #>
    param(
        [Parameter(Mandatory = $true)]$ErrorRecord,
        [int]$Width,
        [switch]$ColorEnabled
    )
    $lines = New-Object System.Collections.Generic.List[string]
    $cross = Format-TangoInk -Text $Script:TangoGlyph.Cross -Ink 'fail' -ColorEnabled:$ColorEnabled
    $word = Format-TangoInk -Text (' ' + [string]$ErrorRecord.word) -Ink 'bone' -ColorEnabled:$ColorEnabled
    $lines.Add($cross + $word)
    foreach ($line in (Format-TangoLedgerLine -Key 'why' -Value ([string]$ErrorRecord.why) -Width $Width -ColorEnabled:$ColorEnabled)) {
        $lines.Add($line)
    }
    foreach ($line in (Format-TangoLedgerLine -Key 'try' -Value ([string]$ErrorRecord.try) -Width $Width -ColorEnabled:$ColorEnabled)) {
        $lines.Add($line)
    }
    return $lines.ToArray()
}

function Format-TangoExitLine {
    <# Formats the closing exit status line. #>
    param(
        [int]$ExitCode,
        [switch]$ColorEnabled
    )
    $label = switch ($ExitCode) {
        0 { 'ok' }
        1 { 'warn' }
        2 { 'usage' }
        3 { 'failed' }
        4 { 'crashed' }
        default { 'failed' }
    }
    $text = "exit $ExitCode $($Script:TangoGlyph.MidDot) $label"
    return Format-TangoInk -Text $text -Ink 'ash' -ColorEnabled:$ColorEnabled
}

function Render-TangoReport {
    <# Projects a report object to screen lines bounded to Width. #>
    param(
        [Parameter(Mandatory = $true)]$Report,
        [int]$Width = 0,
        [switch]$Plain,
        $NowUtc = $null
    )
    $w = Get-TangoWidth -Width $Width
    $color = Test-TangoColorEnabled -Plain:$Plain
    $lines = New-Object System.Collections.Generic.List[string]

    $verStr = ''
    if ($Report -is [System.Collections.IDictionary]) {
        if ($Report.Contains('version') -and -not [string]::IsNullOrWhiteSpace([string]$Report['version'])) {
            $verStr = [string]$Report['version']
        }
    } elseif ($null -ne $Report.PSObject -and $Report.PSObject.Properties.Match('version').Count -gt 0) {
        if (-not [string]::IsNullOrWhiteSpace([string]$Report.version)) {
            $verStr = [string]$Report.version
        }
    }
    $titleText = ' ' + ([string]$Report.instrument).ToUpperInvariant()
    if (-not [string]::IsNullOrEmpty($verStr)) {
        $titleText += ' ' + $verStr
    }
    $mark = Format-TangoInk -Text $Script:TangoGlyph.Mark -Ink 'auburn' -ColorEnabled:$color
    $title = Format-TangoInk -Text $titleText -Ink 'bone' -ColorEnabled:$color
    $head = $mark + $title
    if ((Remove-TangoAnsi $head).Length -gt $w) {
        $plainBase = "$($Script:TangoGlyph.Mark)$titleText"
        if ($plainBase.Length -gt $w) { $plainBase = $plainBase.Substring(0, $w) }
        $head = Format-TangoInk -Text $plainBase -Ink 'bone' -ColorEnabled:$color
    }
    $lines.Add($head)

    foreach ($sec in $Report.sections) {
        $lines.Add((Format-TangoSectionHeader -Label ([string]$sec.label) -Width $w -ColorEnabled:$color))
        foreach ($r in $sec.readings) {
            $formatted = Format-TangoReadingText -Reading $r -NowUtc $NowUtc
            foreach ($l in (Format-TangoLedgerLine -Key ([string]$r.key) -Value $formatted.text -Width $w -ValueInk $formatted.ink -ColorEnabled:$color)) {
                $lines.Add($l)
            }
        }
        if ($null -ne $sec.rows) {
            foreach ($row in $sec.rows) {
                if ($row -is [System.Collections.IDictionary] -and $row.Contains('key')) {
                    $rInk = if ($row.Contains('ink') -and $row['ink']) { [string]$row['ink'] } else { 'bone' }
                    foreach ($l in (Format-TangoLedgerLine -Key ([string]$row['key']) -Value ([string]$row['value']) -Width $w -ValueInk $rInk -ColorEnabled:$color)) {
                        $lines.Add($l)
                    }
                } elseif ($row -is [System.Collections.IDictionary] -and $row.Contains('text')) {
                    $rInk = if ($row.Contains('ink') -and $row['ink']) { [string]$row['ink'] } else { 'bone' }
                    foreach ($chunk in @(Split-TangoWrapLines -Text ([string]$row['text']) -MaxWidth $w)) {
                        $lines.Add((Format-TangoInk -Text $chunk -Ink $rInk -ColorEnabled:$color))
                    }
                } else {
                    foreach ($chunk in @(Split-TangoWrapLines -Text ([string]$row) -MaxWidth $w)) {
                        $lines.Add((Format-TangoInk -Text $chunk -Ink 'bone' -ColorEnabled:$color))
                    }
                }
            }
        }
    }

    if ($null -ne $Report.checks -and $Report.checks.Count -gt 0) {
        $lines.Add((Format-TangoSectionHeader -Label 'CHECKS' -Width $w -ColorEnabled:$color))
        foreach ($c in $Report.checks) {
            foreach ($l in (Format-TangoCheckLine -Check $c -Width $w -ColorEnabled:$color)) {
                $lines.Add($l)
            }
        }
    }

    if ($null -ne $Report.errors -and $Report.errors.Count -gt 0) {
        $lines.Add((Format-TangoSectionHeader -Label 'ERRORS' -Width $w -ColorEnabled:$color))
        foreach ($e in $Report.errors) {
            foreach ($l in (Format-TangoErrorLines -ErrorRecord $e -Width $w -ColorEnabled:$color)) {
                $lines.Add($l)
            }
        }
    }

    $lines.Add((Format-TangoExitLine -ExitCode ([int]$Report.exitCode) -ColorEnabled:$color))
    return $lines.ToArray()
}

function Write-TangoOutput {
    <# Emits JSON truth (-Json) or rendered screen lines to stdout. #>
    param(
        [Parameter(Mandatory = $true)]$Report,
        [switch]$Json,
        [switch]$Plain,
        [int]$Width = 0,
        $NowUtc = $null
    )
    Set-TangoConsoleUtf8
    if ($Json) {
        Write-Output (ConvertTo-Json -InputObject $Report -Depth 10)
        return
    }
    $rendered = Render-TangoReport -Report $Report -Width $Width -Plain:$Plain -NowUtc $NowUtc
    foreach ($line in $rendered) {
        Write-Output $line
    }
}

function Invoke-TangoMain {
    <# Executes an instrument scriptblock, projecting reports and trapping crashes as exit 4. #>
    param(
        [Parameter(Mandatory = $true)][string]$Instrument,
        [Parameter(Mandatory = $true)][scriptblock]$Body,
        [switch]$Json,
        [switch]$Plain,
        [int]$Width = 0,
        [ref]$ExitCode = $null
    )
    Set-TangoConsoleUtf8
    $resolvedCode = 0
    try {
        $report = & $Body
        if ($null -eq $report) {
            throw 'instrument returned no report object'
        }
        Write-TangoOutput -Report $report -Json:$Json -Plain:$Plain -Width $Width
        $resolvedCode = [int]$report.exitCode
    } catch {
        $ex = $_.Exception
        if ($null -ne $ex.Data -and $ex.Data.Contains('TangoExitCode') -and [int]$ex.Data['TangoExitCode'] -eq 2) {
            $tryHint = if ($ex.Data.Contains('TangoTry')) { [string]$ex.Data['TangoTry'] } else { 'check flags and re-run' }
            $errRec = New-TangoError -Word 'usage' -Why $ex.Message -Try $tryHint
            $errReport = New-TangoReport -Instrument $Instrument -Errors @($errRec) -ExitCode 2
            Write-TangoOutput -Report $errReport -Json:$Json -Plain:$Plain -Width $Width
            $resolvedCode = 2
        } else {
            # Stated bend: exit 4 with no invented error word; emit "exit 4 . crashed" and "why .....".
            $whyMsg = if ([string]::IsNullOrWhiteSpace($ex.Message)) { 'unhandled runtime exception' } else { ($ex.Message -replace '\r?\n', ' ') }
            if ($Json) {
                $crashObj = [ordered]@{
                    instrument     = $Instrument
                    schemaVersion  = 1
                    generatedAtUtc = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ')
                    exitRule       = 'hummer-warn-1'
                    exitCode       = 4
                    crashed        = $true
                    why            = $whyMsg
                }
                Write-Output (ConvertTo-Json -InputObject $crashObj -Depth 6)
            } else {
                $w = Get-TangoWidth -Width $Width
                $color = Test-TangoColorEnabled -Plain:$Plain
                Write-Output (Format-TangoExitLine -ExitCode 4 -ColorEnabled:$color)
                foreach ($line in (Format-TangoLedgerLine -Key 'why' -Value $whyMsg -Width $w -ValueInk 'bone' -ColorEnabled:$color)) {
                    Write-Output $line
                }
            }
            $resolvedCode = 4
        }
    }
    $Script:TangoLastExitCode = $resolvedCode
    if ($null -ne $ExitCode) {
        $ExitCode.Value = $resolvedCode
    }
}
