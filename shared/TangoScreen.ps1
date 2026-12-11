# shared/TangoScreen.ps1
# Fixed-width (100-column) paced screen engine for tangoSHELL v2 apps.
# Supports -Plain, -NoAnim, -Json projections, network-pending line resolution,
# and interactive navigation (enter/b/q/?/f/arrows) plus scripted keys for offline tests.
# Strictly 7-bit ASCII; compatible with Windows PowerShell 5.1 and PowerShell 7.

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'TangoShell.ps1')
}

$Script:TangoScreenWidth = 100
$Script:TangoScreenDefaultPaceMs = 120

$Script:TangoScreenGlyph = @{
    Mark      = 't' + [char]0x25B8
    PlusMinus = [string][char]0x00B1
    MidDot    = [string][char]0x00B7
    Rule      = [string][char]0x2500
    Bar       = [string][char]0x2501
    TrueMark  = [string][char]0x2502
    Dot       = [string][char]0x25CF
    Arrow     = [string][char]0x2192
}

function New-TangoScreenSpan {
    <# Creates a styled text span using a declared tangoSHELL ink name. #>
    param(
        [AllowEmptyString()][string]$Text = '',
        [string]$Ink = 'bone'
    )
    return [ordered]@{
        text = $Text
        ink  = $Ink
    }
}

function New-TangoScreenLine {
    <# Creates a screen line with text or spans, optional pace, network resolver, and why metadata. #>
    param(
        [AllowEmptyString()][string]$Text = '',
        [string]$Ink = 'bone',
        [object[]]$Spans = $null,
        [int]$PaceMs = -1,
        [string]$PendingText = '',
        [scriptblock]$Resolve = $null,
        $Why = $null
    )
    return [ordered]@{
        text        = $Text
        ink         = $Ink
        spans       = $Spans
        paceMs      = $PaceMs
        pendingText = $PendingText
        resolve     = $Resolve
        why         = $Why
    }
}

function New-TangoScreen {
    <# Creates a screen definition with title, local time, what-you-are-looking-at line, body lines, and footer. #>
    param(
        [Parameter(Mandatory = $true)][string]$Id,
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$LocalTime = '',
        [string]$WhatYouAreLookingAt = '',
        [object[]]$Lines = @(),
        [string]$Footer = '',
        [object[]]$WhyItems = @()
    )
    return [ordered]@{
        id                  = $Id
        title               = $Title
        localTime           = $LocalTime
        whatYouAreLookingAt = $WhatYouAreLookingAt
        lines               = @($Lines)
        footer              = $Footer
        whyItems            = @($WhyItems)
    }
}

function Format-TangoScreenHeader {
    <# Formats the top screen header: "t> <title>" on left and local time in ember on right, bounded to Width. #>
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$LocalTime = '',
        [int]$Width = 100,
        [switch]$ColorEnabled
    )
    if ($Width -lt 24) { $Width = 24 }
    $markText = $Script:TangoScreenGlyph.Mark
    $titleText = ' ' + $Title
    $leftPlain = $markText + $titleText

    if ([string]::IsNullOrWhiteSpace($LocalTime)) {
        if ($leftPlain.Length -gt $Width) {
            $leftPlain = $leftPlain.Substring(0, $Width)
        }
        $markPart = Format-TangoInk -Text $markText -Ink 'auburn' -ColorEnabled:$ColorEnabled
        $restLen = [Math]::Max(0, $leftPlain.Length - $markText.Length)
        $restPart = if ($restLen -gt 0) { Format-TangoInk -Text $titleText.Substring(0, $restLen) -Ink 'bone' -ColorEnabled:$ColorEnabled } else { '' }
        return $markPart + $restPart
    }

    $rightPlain = $LocalTime.Trim()
    $maxLeft = $Width - $rightPlain.Length - 2
    if ($maxLeft -lt 4) {
        $combined = ($leftPlain + '  ' + $rightPlain)
        if ($combined.Length -gt $Width) { $combined = $combined.Substring(0, $Width) }
        return Format-TangoInk -Text $combined -Ink 'bone' -ColorEnabled:$ColorEnabled
    }
    if ($leftPlain.Length -gt $maxLeft) {
        $leftPlain = $leftPlain.Substring(0, $maxLeft)
        $titleText = $leftPlain.Substring($markText.Length)
    }
    $gap = ' ' * ($Width - $leftPlain.Length - $rightPlain.Length)
    $mStyled = Format-TangoInk -Text $markText -Ink 'auburn' -ColorEnabled:$ColorEnabled
    $tStyled = Format-TangoInk -Text $titleText -Ink 'bone' -ColorEnabled:$ColorEnabled
    $rStyled = Format-TangoInk -Text $rightPlain -Ink 'ember' -ColorEnabled:$ColorEnabled
    return $mStyled + $tStyled + $gap + $rStyled
}

function Format-TangoScreenLine {
    <# Renders a single screen line (plain text or multi-span) strictly within Width columns. #>
    param(
        [Parameter(Mandatory = $true)]$Line,
        [int]$Width = 100,
        [switch]$ColorEnabled
    )
    if ($Width -lt 24) { $Width = 24 }
    if ($Line -is [string]) {
        $chunks = @(Split-TangoWrapLines -Text $Line -MaxWidth $Width)
        $out = New-Object System.Collections.Generic.List[string]
        foreach ($c in $chunks) {
            $out.Add((Format-TangoInk -Text $c -Ink 'bone' -ColorEnabled:$ColorEnabled))
        }
        return $out.ToArray()
    }

    $spans = $Line.spans
    if ($null -eq $spans -or $spans.Count -eq 0) {
        $txt = if ($null -eq $Line.text) { '' } else { [string]$Line.text }
        if ($txt.Length -eq 0) { return @('') }
        $ink = if (-not [string]::IsNullOrWhiteSpace([string]$Line.ink)) { [string]$Line.ink } else { 'bone' }
        $chunks = @(Split-TangoWrapLines -Text $txt -MaxWidth $Width)
        $out = New-Object System.Collections.Generic.List[string]
        foreach ($c in $chunks) {
            $out.Add((Format-TangoInk -Text $c -Ink $ink -ColorEnabled:$ColorEnabled))
        }
        return $out.ToArray()
    }

    $outLines = New-Object System.Collections.Generic.List[string]
    $curStr = ''
    $curVis = 0
    foreach ($sp in $spans) {
        $st = if ($null -eq $sp.text) { '' } else { [string]$sp.text }
        if ($st.Length -eq 0) { continue }
        $si = if (-not [string]::IsNullOrWhiteSpace([string]$sp.ink)) { [string]$sp.ink } else { 'bone' }
        while ($st.Length -gt 0) {
            $avail = $Width - $curVis
            if ($avail -le 0) {
                $outLines.Add($curStr)
                $curStr = ''
                $curVis = 0
                $avail = $Width
            }
            if ($st.Length -le $avail) {
                $curStr += (Format-TangoInk -Text $st -Ink $si -ColorEnabled:$ColorEnabled)
                $curVis += $st.Length
                $st = ''
            } else {
                $part = $st.Substring(0, $avail)
                $curStr += (Format-TangoInk -Text $part -Ink $si -ColorEnabled:$ColorEnabled)
                $outLines.Add($curStr)
                $curStr = ''
                $curVis = 0
                $st = $st.Substring($avail)
            }
        }
    }
    if ($curVis -gt 0 -or $outLines.Count -eq 0) {
        $outLines.Add($curStr)
    }
    return $outLines.ToArray()
}

function Expand-TangoScreenBodyLines {
    <# Resolves any pending/network lines in a screen without sleeping, returning flat line objects. #>
    param([object[]]$Lines = @())
    $out = New-Object System.Collections.Generic.List[object]
    foreach ($ln in $Lines) {
        if ($null -eq $ln) { continue }
        if ($ln -is [System.Collections.IDictionary] -and $null -ne $ln.resolve) {
            $resolved = & $ln.resolve
            foreach ($r in @($resolved)) {
                if ($null -ne $r) { $out.Add($r) }
            }
        } else {
            $out.Add($ln)
        }
    }
    return $out.ToArray()
}

function Format-TangoScreenWhyBlock {
    <# Formats the optional "?" why-this-line explanation block within Width. #>
    param(
        [Parameter(Mandatory = $true)]$Screen,
        [int]$Width = 100,
        [switch]$ColorEnabled
    )
    $items = New-Object System.Collections.Generic.List[object]
    if ($null -ne $Screen.whyItems) {
        foreach ($w in $Screen.whyItems) {
            if ($null -ne $w) { $items.Add($w) }
        }
    }
    if ($items.Count -eq 0 -and $null -ne $Screen.lines) {
        foreach ($ln in $Screen.lines) {
            if ($ln -is [System.Collections.IDictionary] -and $null -ne $ln.why) {
                $items.Add($ln.why)
            }
        }
    }
    if ($items.Count -eq 0) { return @() }

    $out = New-Object System.Collections.Generic.List[string]
    $out.Add('')
    $out.Add((Format-TangoSectionHeader -Label 'WHY' -Width $Width -ColorEnabled:$ColorEnabled))
    $dot = ' ' + $Script:TangoScreenGlyph.MidDot + ' '
    foreach ($it in $items) {
        $lbl = if ($it.label) { [string]$it.label } elseif ($it.key) { [string]$it.key } else { 'item' }
        $parts = New-Object System.Collections.Generic.List[string]
        if ($it.reason) { $parts.Add([string]$it.reason) }
        if ($it.source) { $parts.Add("source $($it.source)") }
        if ($it.provenance) { $parts.Add([string]$it.provenance) }
        if ($it.age) { $parts.Add([string]$it.age) }
        $val = if ($parts.Count -gt 0) { $parts.ToArray() -join $dot } else { '-- (no detail)' }
        foreach ($l in (Format-TangoLedgerLine -Key $lbl -Value $val -Width $Width -KeyInk 'ash' -ValueInk 'bone' -ColorEnabled:$ColorEnabled)) {
            $out.Add($l)
        }
    }
    return $out.ToArray()
}

function Render-TangoScreen {
    <# Purely projects a screen object into fixed-width formatted lines. #>
    param(
        [Parameter(Mandatory = $true)]$Screen,
        [int]$Width = 100,
        [switch]$Plain,
        [switch]$ShowWhy
    )
    $w = if ($Width -gt 0) { $Width } else { $Script:TangoScreenWidth }
    $color = Test-TangoColorEnabled -Plain:$Plain
    $out = New-Object System.Collections.Generic.List[string]

    $out.Add((Format-TangoScreenHeader -Title ([string]$Screen.title) -LocalTime ([string]$Screen.localTime) -Width $w -ColorEnabled:$color))
    $out.Add('')

    if (-not [string]::IsNullOrWhiteSpace([string]$Screen.whatYouAreLookingAt)) {
        $whatText = 'what you are looking at: ' + [string]$Screen.whatYouAreLookingAt
        foreach ($chunk in @(Split-TangoWrapLines -Text $whatText -MaxWidth $w)) {
            $out.Add((Format-TangoInk -Text $chunk -Ink 'ash' -ColorEnabled:$color))
        }
        $out.Add('')
    }

    $resolvedLines = Expand-TangoScreenBodyLines -Lines $Screen.lines
    foreach ($ln in $resolvedLines) {
        foreach ($rendered in (Format-TangoScreenLine -Line $ln -Width $w -ColorEnabled:$color)) {
            $out.Add($rendered)
        }
    }

    if ($ShowWhy) {
        foreach ($wl in (Format-TangoScreenWhyBlock -Screen $Screen -Width $w -ColorEnabled:$color)) {
            $out.Add($wl)
        }
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$Screen.footer)) {
        $out.Add('')
        foreach ($chunk in @(Split-TangoWrapLines -Text ([string]$Screen.footer) -MaxWidth $w)) {
            $out.Add((Format-TangoInk -Text $chunk -Ink 'ash' -ColorEnabled:$color))
        }
    }

    return $out.ToArray()
}

function Resolve-TangoScreenAction {
    <# Maps a key token to a navigation action: next, back, quit, why, fix, or none. #>
    param([string]$Key)
    if ([string]::IsNullOrEmpty($Key)) { return 'none' }
    switch ($Key.ToLowerInvariant()) {
        'enter'      { return 'next' }
        'return'     { return 'next' }
        'right'      { return 'next' }
        'rightarrow' { return 'next' }
        'b'          { return 'back' }
        'left'       { return 'back' }
        'leftarrow'  { return 'back' }
        'backspace'  { return 'back' }
        'q'          { return 'quit' }
        'escape'     { return 'quit' }
        '?'          { return 'why' }
        'f'          { return 'fix' }
        default      { return 'none' }
    }
}

function ConvertFrom-TangoConsoleKeyInfo {
    <# Converts a System.ConsoleKeyInfo into a normalized key token for Resolve-TangoScreenAction. #>
    param([Parameter(Mandatory = $true)][System.ConsoleKeyInfo]$KeyInfo)
    switch ($KeyInfo.Key) {
        ([System.ConsoleKey]::Enter)      { return 'enter' }
        ([System.ConsoleKey]::RightArrow) { return 'right' }
        ([System.ConsoleKey]::LeftArrow)  { return 'left' }
        ([System.ConsoleKey]::Backspace)  { return 'backspace' }
        ([System.ConsoleKey]::Escape)     { return 'escape' }
    }
    if ($KeyInfo.KeyChar -ne [char]0) {
        return ([string]$KeyInfo.KeyChar)
    }
    return ([string]$KeyInfo.Key).ToLowerInvariant()
}

function Test-TangoConsoleInputAvailable {
    <# Returns $true only when an interactive console input handle is attached. #>
    try {
        if ([Console]::IsInputRedirected) { return $false }
        $null = [Console]::KeyAvailable
        return $true
    } catch {
        return $false
    }
}

function Wait-TangoPaceOrSkip {
    <# Sleeps up to PaceMs in short slices, returning $true early if a console key is pressed. #>
    param(
        [int]$PaceMs,
        [bool]$CanReadConsole
    )
    if ($PaceMs -le 0) { return $false }
    if (-not $CanReadConsole) {
        Start-Sleep -Milliseconds $PaceMs
        return $false
    }
    $elapsed = 0
    while ($elapsed -lt $PaceMs) {
        try {
            if ([Console]::KeyAvailable) {
                $null = [Console]::ReadKey($true)
                return $true
            }
        } catch {
            return $false
        }
        $slice = [Math]::Min(25, $PaceMs - $elapsed)
        Start-Sleep -Milliseconds $slice
        $elapsed += $slice
    }
    return $false
}

function Invoke-TangoScreenSession {
    <# Runs an interactive or scripted multi-screen session with paced reveal and navigation. #>
    param(
        [Parameter(Mandatory = $true)][object[]]$Screens,
        $FixScreen = $null,
        [int]$Width = 100,
        [int]$PaceMs = 120,
        [switch]$Plain,
        [switch]$NoAnim,
        [string[]]$ScriptedKeys = $null,
        [scriptblock]$OutWriter = $null
    )
    if ($null -eq $Screens -or $Screens.Count -eq 0) {
        throw 'Invoke-TangoScreenSession requires at least one screen.'
    }
    Set-TangoConsoleUtf8
    $w = if ($Width -gt 0) { $Width } else { $Script:TangoScreenWidth }
    $color = Test-TangoColorEnabled -Plain:$Plain
    $useScripted = ($null -ne $ScriptedKeys)
    $canReadConsole = (-not $useScripted) -and (Test-TangoConsoleInputAvailable)
    $allowPace = (-not $Plain) -and (-not $NoAnim) -and ($PaceMs -gt 0) -and (-not $useScripted)

    $visited = New-Object System.Collections.Generic.List[string]
    $actions = New-Object System.Collections.Generic.List[string]
    $captured = New-Object System.Collections.Generic.List[string]

    $emitLine = {
        param([string]$Text)
        $captured.Add($Text)
        if ($null -ne $OutWriter) {
            & $OutWriter $Text
        } else {
            Write-Output $Text
        }
    }

    $idx = 0
    $savedIdx = 0
    $onFix = $false
    $showWhy = $false
    $keyPos = 0

    while ($true) {
        $cur = if ($onFix -and $null -ne $FixScreen) { $FixScreen } else { $Screens[$idx] }
        $visited.Add([string]$cur.id)

        if (-not $Plain -and $canReadConsole -and $null -eq $OutWriter -and $visited.Count -gt 1) {
            try { [Console]::Clear() } catch {}
        }

        $skipPace = (-not $allowPace)
        & $emitLine (Format-TangoScreenHeader -Title ([string]$cur.title) -LocalTime ([string]$cur.localTime) -Width $w -ColorEnabled:$color)
        & $emitLine ''

        if (-not [string]::IsNullOrWhiteSpace([string]$cur.whatYouAreLookingAt)) {
            $whatText = 'what you are looking at: ' + [string]$cur.whatYouAreLookingAt
            foreach ($chunk in @(Split-TangoWrapLines -Text $whatText -MaxWidth $w)) {
                & $emitLine (Format-TangoInk -Text $chunk -Ink 'ash' -ColorEnabled:$color)
            }
            & $emitLine ''
        }

        foreach ($ln in $cur.lines) {
            if ($null -eq $ln) { continue }
            $linePace = if ($ln -is [System.Collections.IDictionary] -and $ln.paceMs -ge 0) { [int]$ln.paceMs } else { $PaceMs }

            if ($ln -is [System.Collections.IDictionary] -and $null -ne $ln.resolve) {
                $pending = [string]$ln.pendingText
                $canOverwrite = (-not $Plain) -and (-not $useScripted) -and ($null -eq $OutWriter) -and (-not [Console]::IsOutputRedirected)
                if (-not $Plain -and -not [string]::IsNullOrWhiteSpace($pending)) {
                    $styledPending = Format-TangoInk -Text $pending -Ink 'ash' -ColorEnabled:$color
                    if ($canOverwrite) {
                        [Console]::Write($styledPending)
                    } else {
                        & $emitLine $styledPending
                    }
                }
                $resolved = & $ln.resolve
                if ($canOverwrite -and -not $Plain -and -not [string]::IsNullOrWhiteSpace($pending)) {
                    $erase = "`r" + (' ' * ([Math]::Min($w, $pending.Length))) + "`r"
                    [Console]::Write($erase)
                }
                foreach ($r in @($resolved)) {
                    if ($null -eq $r) { continue }
                    foreach ($rendered in (Format-TangoScreenLine -Line $r -Width $w -ColorEnabled:$color)) {
                        & $emitLine $rendered
                    }
                    if (-not $skipPace) {
                        $skipPace = Wait-TangoPaceOrSkip -PaceMs $linePace -CanReadConsole $canReadConsole
                    }
                }
                continue
            }

            foreach ($rendered in (Format-TangoScreenLine -Line $ln -Width $w -ColorEnabled:$color)) {
                & $emitLine $rendered
            }
            if (-not $skipPace) {
                $skipPace = Wait-TangoPaceOrSkip -PaceMs $linePace -CanReadConsole $canReadConsole
            }
        }

        if ($showWhy) {
            foreach ($wl in (Format-TangoScreenWhyBlock -Screen $cur -Width $w -ColorEnabled:$color)) {
                & $emitLine $wl
            }
        }

        if (-not [string]::IsNullOrWhiteSpace([string]$cur.footer)) {
            & $emitLine ''
            foreach ($chunk in @(Split-TangoWrapLines -Text ([string]$cur.footer) -MaxWidth $w)) {
                & $emitLine (Format-TangoInk -Text $chunk -Ink 'ash' -ColorEnabled:$color)
            }
        }

        if ($Plain) {
            break
        }

        $nextKey = $null
        if ($useScripted) {
            if ($keyPos -ge $ScriptedKeys.Count) {
                break
            }
            $nextKey = [string]$ScriptedKeys[$keyPos]
            $keyPos++
        } elseif ($canReadConsole) {
            try {
                $ki = [Console]::ReadKey($true)
                $nextKey = ConvertFrom-TangoConsoleKeyInfo -KeyInfo $ki
            } catch {
                break
            }
        } else {
            break
        }

        $act = Resolve-TangoScreenAction -Key $nextKey
        $actions.Add($act)

        if ($act -eq 'quit') {
            break
        } elseif ($act -eq 'next') {
            $showWhy = $false
            if (-not $onFix -and ($idx + 1) -lt $Screens.Count) {
                $idx++
            }
        } elseif ($act -eq 'back') {
            $showWhy = $false
            if ($onFix) {
                $onFix = $false
                $idx = $savedIdx
            } elseif ($idx -gt 0) {
                $idx--
            }
        } elseif ($act -eq 'why') {
            $showWhy = -not $showWhy
        } elseif ($act -eq 'fix') {
            if ($null -ne $FixScreen -and -not $onFix) {
                $savedIdx = $idx
                $onFix = $true
                $showWhy = $false
            }
        }
    }

    return [ordered]@{
        visited = $visited.ToArray()
        actions = $actions.ToArray()
        lines   = $captured.ToArray()
    }
}
