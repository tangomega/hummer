<#
Script: shared/TangoScreen.ps1
What it does:
  Provides the fixed-width (100-column) paced screen engine for tangoSHELL v2 apps.
  Supports -Plain, -NoAnim, -Json projections, network-pending line resolution,
  interactive navigation (enter/b/q/?/f/arrows/[/]/a), sub-views with transition
  callbacks, and scripted key playback for offline tests.
Inputs:
  Screen definition hashtables (New-TangoScreen), terminal Width (columns),
  PaceMs (milliseconds per line), and optional ScriptedKeys / OutWriter test hooks.
Outputs:
  Fixed-width ANSI or plain screen lines and session navigation telemetry
  (visited screen IDs, actions taken, and captured output lines).
Units:
  Screen widths in terminal columns (chars); pacing and slices in milliseconds (ms).
Compatibility:
  Strictly 7-bit ASCII; compatible with Windows PowerShell 5.1 and PowerShell 7.
#>

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $tangoShellScriptPath = Join-Path $PSScriptRoot 'TangoShell.ps1'
    . $tangoShellScriptPath
}

# Fixed 100-column app v2 layout and default 120 ms per-line reveal cadence.
# Source: 01-fraction-clock app v2 rules (.agents/rules/01-fraction-clock.md).
$Script:TangoScreenWidth = 100
$Script:TangoScreenDefaultPaceMs = 120

# Unicode drawing glyphs built strictly from 7-bit ASCII code points.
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
    <#
    What it does:
      Creates a styled inline text span using a declared tangoSHELL ink name.
    Inputs:
      Text [string] - visible characters in this span.
      Ink [string] - declared tangoSHELL ink name (e.g. 'bone', 'ash', 'ember').
    Outputs:
      Ordered hashtable with text and ink keys.
    Units:
      None.
    #>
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
    <#
    What it does:
      Creates a screen line record with plain text or multi-ink spans, optional per-line
      reveal pace, optional async network resolver, and optional why metadata.
    Inputs:
      Text [string] - plain line text when Spans is omitted.
      Ink [string] - ink name applied to Text.
      Spans [object[]] - optional array of New-TangoScreenSpan records.
      PaceMs [int] - optional line-specific reveal delay in ms (-1 uses session default).
      PendingText [string] - temporary prompt displayed while Resolve runs interactively.
      Resolve [scriptblock] - optional callback returning resolved line(s).
      Why [hashtable] - optional explanation metadata for '?' view.
    Outputs:
      Ordered screen line hashtable.
    Units:
      PaceMs in milliseconds (ms).
    #>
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
    <#
    What it does:
      Creates a screen definition carrying header title, local time, mandatory
      'what you are looking at' line, body lines, footer, why items, and sub-views.
    Inputs:
      ScreenId [string] (aliased as -Id) - unique screen identifier.
      Title [string] - header title displayed after the t> mark.
      LocalTime [string] - wall-clock timestamp shown right-aligned in ember.
      WhatYouAreLookingAt [string] - plain sentence explaining the surface.
      Lines [object[]] - body ScreenLine objects.
      Footer [string] - key hints for actions supported on this screen.
      WhyItems [object[]] - provenance/source/age explanations for '?'.
      SubViews [IDictionary] - optional named sub-view screens (e.g. shorter, longer, all).
      OnTransition [scriptblock] - optional transition hook invoked on sub-view switch.
      AllowFix [bool] - whether 'f' fix-it navigation is enabled on this screen.
      SelectableRungIds [string[]] - optional ordered rung IDs selectable with up/down.
      DefaultSelectedRungId [string] - initial selected rung ID when SelectableRungIds is set.
      DeepPages [object[]] - optional ordered deep-page Screen objects attached to a ladder screen.
      RungId [string] - optional rung identifier when this screen is a deep page.
    Outputs:
      Ordered screen hashtable.
    Units:
      None.
    #>
    param(
        [Parameter(Mandatory = $true)][Alias('Id')][string]$ScreenId,
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$LocalTime = '',
        [string]$WhatYouAreLookingAt = '',
        [object[]]$Lines = @(),
        [string]$Footer = '',
        [object[]]$WhyItems = @(),
        $SubViews = $null,
        [scriptblock]$OnTransition = $null,
        [bool]$AllowFix = $true,
        [string[]]$SelectableRungIds = @(),
        [string]$DefaultSelectedRungId = '',
        [object[]]$DeepPages = @(),
        [string]$RungId = ''
    )

    return [ordered]@{
        id                    = $ScreenId
        title                 = $Title
        localTime             = $LocalTime
        whatYouAreLookingAt   = $WhatYouAreLookingAt
        lines                 = @($Lines)
        footer                = $Footer
        whyItems              = @($WhyItems)
        subViews              = $SubViews
        onTransition          = $OnTransition
        allowFix              = $AllowFix
        selectableRungIds     = @($SelectableRungIds)
        defaultSelectedRungId = $DefaultSelectedRungId
        deepPages             = @($DeepPages)
        rungId                = $RungId
    }
}

function Format-TangoScreenHeader {
    <#
    What it does:
      Formats the top screen header: "t> <title>" on the left (auburn mark, bone title)
      and right-aligned LocalTime in ember, strictly bounded to Width columns.
    Inputs:
      Title [string] - screen title text.
      LocalTime [string] - optional right-aligned wall timestamp.
      Width [int] - maximum terminal columns (minimum clamped to 24).
      ColorEnabled [switch] - emit 24-bit ANSI sequences when set.
    Outputs:
      [string] single header line bounded to Width visible columns.
    Units:
      Width in terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Title,
        [string]$LocalTime = '',
        [int]$Width = 100,
        [switch]$ColorEnabled
    )

    if ($Width -lt 24) {
        $Width = 24
    }
    $markText = $Script:TangoScreenGlyph.Mark
    $titleText = ' ' + $Title
    $leftPlainText = $markText + $titleText

    if ([string]::IsNullOrWhiteSpace($LocalTime)) {
        if ($leftPlainText.Length -gt $Width) {
            $leftPlainText = $leftPlainText.Substring(0, $Width)
        }
        $markPart = Format-TangoInk -Text $markText -Ink 'auburn' -ColorEnabled:$ColorEnabled
        $remainingLength = [Math]::Max(0, $leftPlainText.Length - $markText.Length)
        $restPart = if ($remainingLength -gt 0) {
            Format-TangoInk -Text $titleText.Substring(0, $remainingLength) -Ink 'bone' -ColorEnabled:$ColorEnabled
        } else {
            ''
        }
        return $markPart + $restPart
    }

    $rightPlainText = $LocalTime.Trim()
    # Keep at least 2 blank separator columns between title and local timestamp.
    $maxLeftColumns = $Width - $rightPlainText.Length - 2
    if ($maxLeftColumns -lt 4) {
        $combinedText = ($leftPlainText + '  ' + $rightPlainText)
        if ($combinedText.Length -gt $Width) {
            $combinedText = $combinedText.Substring(0, $Width)
        }
        return Format-TangoInk -Text $combinedText -Ink 'bone' -ColorEnabled:$ColorEnabled
    }
    if ($leftPlainText.Length -gt $maxLeftColumns) {
        $leftPlainText = $leftPlainText.Substring(0, $maxLeftColumns)
        $titleText = $leftPlainText.Substring($markText.Length)
    }
    $spacerText = ' ' * ($Width - $leftPlainText.Length - $rightPlainText.Length)
    $markStyled = Format-TangoInk -Text $markText -Ink 'auburn' -ColorEnabled:$ColorEnabled
    $titleStyled = Format-TangoInk -Text $titleText -Ink 'bone' -ColorEnabled:$ColorEnabled
    $rightStyled = Format-TangoInk -Text $rightPlainText -Ink 'ember' -ColorEnabled:$ColorEnabled
    return $markStyled + $titleStyled + $spacerText + $rightStyled
}

function Format-TangoScreenLine {
    <#
    What it does:
      Renders a single screen line (plain string, single-ink line, or multi-span line)
      wrapping cleanly so no output row ever exceeds Width visible columns.
    Inputs:
      Line [string or IDictionary] - line object to format.
      Width [int] - maximum terminal columns (minimum clamped to 24).
      ColorEnabled [switch] - emit 24-bit ANSI sequences when set.
    Outputs:
      Array of formatted strings strictly <= Width visible columns.
    Units:
      Width in terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$Line,
        [int]$Width = 100,
        [switch]$ColorEnabled
    )

    if ($Width -lt 24) {
        $Width = 24
    }
    if ($Line -is [string]) {
        $wrappedChunks = @(Split-TangoWrapLines -Text $Line -MaxWidth $Width)
        $renderedList = New-Object System.Collections.Generic.List[string]
        foreach ($chunkText in $wrappedChunks) {
            $renderedList.Add((Format-TangoInk -Text $chunkText -Ink 'bone' -ColorEnabled:$ColorEnabled))
        }
        return $renderedList.ToArray()
    }

    $lineSpans = $Line.spans
    if ($null -eq $lineSpans -or $lineSpans.Count -eq 0) {
        $plainText = if ($null -eq $Line.text) { '' } else { [string]$Line.text }
        if ($plainText.Length -eq 0) {
            return @('')
        }
        $lineInk = if (-not [string]::IsNullOrWhiteSpace([string]$Line.ink)) { [string]$Line.ink } else { 'bone' }
        $wrappedChunks = @(Split-TangoWrapLines -Text $plainText -MaxWidth $Width)
        $renderedList = New-Object System.Collections.Generic.List[string]
        foreach ($chunkText in $wrappedChunks) {
            $renderedList.Add((Format-TangoInk -Text $chunkText -Ink $lineInk -ColorEnabled:$ColorEnabled))
        }
        return $renderedList.ToArray()
    }

    # Wrap multi-span lines by tracking visible column count independently of ANSI escape codes.
    $outputRows = New-Object System.Collections.Generic.List[string]
    $currentRowBuffer = ''
    $currentVisibleCols = 0
    foreach ($spanItem in $lineSpans) {
        $spanText = if ($null -eq $spanItem.text) { '' } else { [string]$spanItem.text }
        if ($spanText.Length -eq 0) {
            continue
        }
        $spanInk = if (-not [string]::IsNullOrWhiteSpace([string]$spanItem.ink)) { [string]$spanItem.ink } else { 'bone' }
        while ($spanText.Length -gt 0) {
            $availableCols = $Width - $currentVisibleCols
            if ($availableCols -le 0) {
                $outputRows.Add($currentRowBuffer)
                $currentRowBuffer = ''
                $currentVisibleCols = 0
                $availableCols = $Width
            }
            if ($spanText.Length -le $availableCols) {
                $currentRowBuffer += (Format-TangoInk -Text $spanText -Ink $spanInk -ColorEnabled:$ColorEnabled)
                $currentVisibleCols += $spanText.Length
                $spanText = ''
            } else {
                $fitSegment = $spanText.Substring(0, $availableCols)
                $currentRowBuffer += (Format-TangoInk -Text $fitSegment -Ink $spanInk -ColorEnabled:$ColorEnabled)
                $outputRows.Add($currentRowBuffer)
                $currentRowBuffer = ''
                $currentVisibleCols = 0
                $spanText = $spanText.Substring($availableCols)
            }
        }
    }
    if ($currentVisibleCols -gt 0 -or $outputRows.Count -eq 0) {
        $outputRows.Add($currentRowBuffer)
    }
    return $outputRows.ToArray()
}

function Expand-TangoScreenBodyLines {
    <#
    What it does:
      Evaluates any dynamic Resolve callbacks in a screen's body lines without pacing,
      returning a flat array of concrete line objects for static -Plain rendering.
    Inputs:
      Lines [object[]] - screen body lines possibly containing Resolve scriptblocks.
    Outputs:
      Flat array of resolved screen line objects.
    Units:
      None.
    #>
    param([object[]]$Lines = @())

    $expandedList = New-Object System.Collections.Generic.List[object]
    foreach ($lineItem in $Lines) {
        if ($null -eq $lineItem) {
            continue
        }
        if ($lineItem -is [System.Collections.IDictionary] -and $null -ne $lineItem.resolve) {
            $resolvedItems = & $lineItem.resolve
            foreach ($resolvedLine in @($resolvedItems)) {
                if ($null -ne $resolvedLine) {
                    $expandedList.Add($resolvedLine)
                }
            }
        } else {
            $expandedList.Add($lineItem)
        }
    }
    return $expandedList.ToArray()
}

function Format-TangoScreenWhyBlock {
    <#
    What it does:
      Formats the '?' WHY provenance/source/age block for a screen, bounded to Width columns.
    Inputs:
      Screen [hashtable] - screen object containing whyItems or per-line why records.
      Width [int] - target terminal width in columns (default 100).
      ColorEnabled [switch] - emit 24-bit ANSI sequences when set.
    Outputs:
      Array of formatted lines for the WHY section (empty if no why items exist).
    Units:
      Width in terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$Screen,
        [int]$Width = 100,
        [switch]$ColorEnabled
    )

    $whyEntries = New-Object System.Collections.Generic.List[object]
    if ($null -ne $Screen.whyItems) {
        foreach ($whyEntry in $Screen.whyItems) {
            if ($null -ne $whyEntry) {
                $whyEntries.Add($whyEntry)
            }
        }
    }
    if ($whyEntries.Count -eq 0 -and $null -ne $Screen.lines) {
        foreach ($lineItem in $Screen.lines) {
            if ($lineItem -is [System.Collections.IDictionary] -and $null -ne $lineItem.why) {
                $whyEntries.Add($lineItem.why)
            }
        }
    }
    if ($whyEntries.Count -eq 0) {
        return @()
    }

    $outputLines = New-Object System.Collections.Generic.List[string]
    $outputLines.Add('')
    $outputLines.Add((Format-TangoSectionHeader -Label 'WHY' -Width $Width -ColorEnabled:$ColorEnabled))
    $separatorDot = ' ' + $Script:TangoScreenGlyph.MidDot + ' '

    foreach ($whyEntry in $whyEntries) {
        $entryLabel = if ($whyEntry.label) {
            [string]$whyEntry.label
        } elseif ($whyEntry.key) {
            [string]$whyEntry.key
        } else {
            'item'
        }
        $detailParts = New-Object System.Collections.Generic.List[string]
        if ($whyEntry.reason) {
            $detailParts.Add([string]$whyEntry.reason)
        }
        if ($whyEntry.source) {
            $detailParts.Add("source $($whyEntry.source)")
        }
        if ($whyEntry.provenance) {
            $detailParts.Add([string]$whyEntry.provenance)
        }
        if ($whyEntry.age) {
            $detailParts.Add([string]$whyEntry.age)
        }
        $joinedValue = if ($detailParts.Count -gt 0) {
            $detailParts.ToArray() -join $separatorDot
        } else {
            '-- (no detail)'
        }
        foreach ($ledgerLine in (Format-TangoLedgerLine -Key $entryLabel -Value $joinedValue -Width $Width -KeyInk 'ash' -ValueInk 'bone' -ColorEnabled:$ColorEnabled)) {
            $outputLines.Add($ledgerLine)
        }
    }
    return $outputLines.ToArray()
}

function Render-TangoScreen {
    <#
    What it does:
      Purely projects one Screen definition into fixed-width formatted lines without pacing.
    Inputs:
      Screen [hashtable] - screen object from New-TangoScreen.
      Width [int] - fixed column width (defaults to 100 when <= 0).
      Plain [switch] - suppress ANSI color escapes.
      ShowWhy [switch] - include the '?' WHY block above the footer.
    Outputs:
      Array of rendered terminal strings strictly <= Width visible columns.
    Units:
      Width in terminal columns.
    #>
    param(
        [Parameter(Mandatory = $true)]$Screen,
        [int]$Width = 100,
        [switch]$Plain,
        [switch]$ShowWhy
    )

    $effectiveWidth = if ($Width -gt 0) { $Width } else { $Script:TangoScreenWidth }
    $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
    $renderedRows = New-Object System.Collections.Generic.List[string]

    $renderedRows.Add((Format-TangoScreenHeader -Title ([string]$Screen.title) -LocalTime ([string]$Screen.localTime) -Width $effectiveWidth -ColorEnabled:$colorEnabled))
    $renderedRows.Add('')

    if (-not [string]::IsNullOrWhiteSpace([string]$Screen.whatYouAreLookingAt)) {
        $whatText = 'what you are looking at: ' + [string]$Screen.whatYouAreLookingAt
        foreach ($chunkText in @(Split-TangoWrapLines -Text $whatText -MaxWidth $effectiveWidth)) {
            $renderedRows.Add((Format-TangoInk -Text $chunkText -Ink 'ash' -ColorEnabled:$colorEnabled))
        }
        $renderedRows.Add('')
    }

    $resolvedBodyLines = Expand-TangoScreenBodyLines -Lines $Screen.lines
    foreach ($bodyLine in $resolvedBodyLines) {
        foreach ($formattedRow in (Format-TangoScreenLine -Line $bodyLine -Width $effectiveWidth -ColorEnabled:$colorEnabled)) {
            $renderedRows.Add($formattedRow)
        }
    }

    if ($ShowWhy) {
        foreach ($whyRow in (Format-TangoScreenWhyBlock -Screen $Screen -Width $effectiveWidth -ColorEnabled:$colorEnabled)) {
            $renderedRows.Add($whyRow)
        }
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$Screen.footer)) {
        $renderedRows.Add('')
        foreach ($chunkText in @(Split-TangoWrapLines -Text ([string]$Screen.footer) -MaxWidth $effectiveWidth)) {
            $renderedRows.Add((Format-TangoInk -Text $chunkText -Ink 'ash' -ColorEnabled:$colorEnabled))
        }
    }

    return $renderedRows.ToArray()
}

function Resolve-TangoScreenAction {
    <#
    What it does:
      Maps a normalized key token to a tangoSHELL navigation action.
    Inputs:
      Key [string] - normalized key name or character token.
    Outputs:
      [string] one of: 'next', 'back', 'shorter', 'longer', 'all', 'save', 'quit', 'why', 'fix', 'none'.
    Units:
      None.
    #>
    param([string]$Key)

    if ([string]::IsNullOrEmpty($Key)) {
        return 'none'
    }
    switch ($Key.ToLowerInvariant()) {
        'enter'      { return 'next' }
        'return'     { return 'next' }
        'right'      { return 'next' }
        'rightarrow' { return 'next' }
        'b'          { return 'back' }
        'left'       { return 'back' }
        'leftarrow'  { return 'back' }
        'backspace'  { return 'back' }
        'down'       { return 'shorter' }
        'downarrow'  { return 'shorter' }
        '['          { return 'shorter' }
        'up'         { return 'longer' }
        'uparrow'    { return 'longer' }
        ']'          { return 'longer' }
        'a'          { return 'all' }
        's'          { return 'save' }
        'q'          { return 'quit' }
        'escape'     { return 'quit' }
        '?'          { return 'why' }
        'f'          { return 'fix' }
        default      { return 'none' }
    }
}

function ConvertFrom-TangoConsoleKeyInfo {
    <#
    What it does:
      Converts a .NET System.ConsoleKeyInfo press into a lowercase key token consumed
      by Resolve-TangoScreenAction.
    Inputs:
      KeyInfo [System.ConsoleKeyInfo] - key event from [Console]::ReadKey($true).
    Outputs:
      [string] normalized key token.
    Units:
      None.
    #>
    param([Parameter(Mandatory = $true)][System.ConsoleKeyInfo]$KeyInfo)

    switch ($KeyInfo.Key) {
        ([System.ConsoleKey]::Enter)      { return 'enter' }
        ([System.ConsoleKey]::RightArrow) { return 'right' }
        ([System.ConsoleKey]::LeftArrow)  { return 'left' }
        ([System.ConsoleKey]::DownArrow)  { return 'down' }
        ([System.ConsoleKey]::UpArrow)    { return 'up' }
        ([System.ConsoleKey]::Backspace)  { return 'backspace' }
        ([System.ConsoleKey]::Escape)     { return 'escape' }
    }
    if ($KeyInfo.KeyChar -ne [char]0) {
        return ([string]$KeyInfo.KeyChar)
    }
    return ([string]$KeyInfo.Key).ToLowerInvariant()
}

function Test-TangoConsoleInputAvailable {
    <#
    What it does:
      Checks whether an interactive console input stream is attached (not redirected).
    Inputs:
      None.
    Outputs:
      [bool] $true when [Console]::KeyAvailable can be queried safely.
    Units:
      None.
    #>
    try {
        if ([Console]::IsInputRedirected) {
            return $false
        }
        $null = [Console]::KeyAvailable
        return $true
    } catch {
        return $false
    }
}

function Wait-TangoPaceOrSkip {
    <#
    What it does:
      Sleeps up to PaceMs in 25 ms polling slices, returning $true early if any console
      key is pressed so paced reveals and animations remain immediately skippable.
    Inputs:
      PaceMs [int] - target wait duration in milliseconds (ms).
      CanReadConsole [bool] - whether interactive [Console]::KeyAvailable is supported.
    Outputs:
      [bool] $true if skipped by key press, $false if full interval elapsed.
    Units:
      PaceMs and slice intervals in milliseconds (ms).
    #>
    param(
        [int]$PaceMs,
        [bool]$CanReadConsole
    )

    if ($PaceMs -le 0) {
        return $false
    }
    if (-not $CanReadConsole) {
        Start-Sleep -Milliseconds $PaceMs
        return $false
    }

    $elapsedMs = 0
    while ($elapsedMs -lt $PaceMs) {
        try {
            if ([Console]::KeyAvailable) {
                $null = [Console]::ReadKey($true)
                return $true
            }
        } catch {
            return $false
        }
        $sliceMs = [Math]::Min(25, $PaceMs - $elapsedMs)
        Start-Sleep -Milliseconds $sliceMs
        $elapsedMs += $sliceMs
    }
    return $false
}

function Invoke-TangoScreenSession {
    <#
    What it does:
      Runs an interactive or scripted multi-screen session with one-line-at-a-time paced
      reveal, async network line overwrite, '?' WHY toggle, 'f' Fix-it view, 's' receipt
      save via OnSave (with footer status notice), and exclusive sub-view navigation
      (shorter/longer/all) with optional transition animations.
    Inputs:
      Screens [object[]] - ordered screen stack.
      FixScreen [hashtable or null] - optional read-only Fix-it screen.
      Width [int] - fixed terminal columns (defaults to 100).
      PaceMs [int] - per-line reveal delay in ms (default 120).
      Plain [switch] - render first screen without ANSI or pacing and exit.
      NoAnim [switch] - disable pacing and animations while preserving navigation.
      ScriptedKeys [string[] or null] - deterministic key stream for offline testing.
      OutWriter [scriptblock or null] - test sink capturing emitted lines.
      InitialScreenIndex [int] - starting screen index in Screens (default 0).
      InitialDeepPageIndex [int] - optional deep-page index to open immediately (-1 = none).
      OnSave [scriptblock or null] - optional callback invoked on 's' to save a receipt
        and return a footer notice string or hashtable with a 'message' key.
    Outputs:
      Ordered telemetry hashtable: visited [string[]], actions [string[]], lines [string[]].
    Units:
      Width in columns; PaceMs in milliseconds (ms).
    #>
    param(
        [Parameter(Mandatory = $true)][object[]]$Screens,
        $FixScreen = $null,
        [int]$Width = 100,
        [int]$PaceMs = 120,
        [switch]$Plain,
        [switch]$NoAnim,
        [string[]]$ScriptedKeys = $null,
        [scriptblock]$OutWriter = $null,
        [int]$InitialScreenIndex = 0,
        [int]$InitialDeepPageIndex = -1,
        [scriptblock]$OnSave = $null
    )

    if ($null -eq $Screens -or $Screens.Count -eq 0) {
        throw 'Invoke-TangoScreenSession requires at least one screen.'
    }
    Set-TangoConsoleUtf8
    $effectiveWidth = if ($Width -gt 0) { $Width } else { $Script:TangoScreenWidth }
    $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
    $useScriptedKeys = ($null -ne $ScriptedKeys)
    $canReadConsole = (-not $useScriptedKeys) -and (Test-TangoConsoleInputAvailable)
    $allowPace = (-not $Plain) -and (-not $NoAnim) -and ($PaceMs -gt 0) -and (-not $useScriptedKeys)

    $visitedIds = New-Object System.Collections.Generic.List[string]
    $actionHistory = New-Object System.Collections.Generic.List[string]
    $capturedLines = New-Object System.Collections.Generic.List[string]

    $emitLine = {
        param([string]$Text)
        $capturedLines.Add($Text)
        if ($null -ne $OutWriter) {
            & $OutWriter $Text
        } else {
            # write straight to the console, not the pipeline: callers run the session as
            # "$null = Invoke-TangoScreenSession ...", which would swallow Write-Output and
            # leave the window blank while the session waits for a key.
            [Console]::Out.WriteLine($Text)
        }
    }

    $screenIndex = [Math]::Max(0, [Math]::Min($Screens.Count - 1, $InitialScreenIndex))
    $savedIndex = $screenIndex
    $onFixScreen = $false
    $activeSubViewKey = $null
    $activeDeepPageIndex = $null
    $initialParentDeepPages = @($Screens[$screenIndex].deepPages)
    if ($InitialDeepPageIndex -ge 0 -and $InitialDeepPageIndex -lt $initialParentDeepPages.Count) {
        $activeDeepPageIndex = $InitialDeepPageIndex
    }
    $selectedCursorByView = @{}
    $showWhy = $false
    $saveNoticeText = ''
    $saveNoticeInk = 'verdigris'
    $keyPosition = 0
    $shouldRender = $true

    while ($true) {
        $parentScreen = $Screens[$screenIndex]
        $parentDeepPages = @($parentScreen.deepPages)
        if ($onFixScreen -and $null -ne $FixScreen) {
            $currentScreen = $FixScreen
        } elseif ($null -ne $activeDeepPageIndex -and $activeDeepPageIndex -ge 0 -and $activeDeepPageIndex -lt $parentDeepPages.Count) {
            $currentScreen = $parentDeepPages[$activeDeepPageIndex]
        } elseif ($null -ne $activeSubViewKey -and $null -ne $parentScreen.subViews -and $parentScreen.subViews.Contains($activeSubViewKey)) {
            $currentScreen = $parentScreen.subViews[$activeSubViewKey]
        } else {
            $currentScreen = $parentScreen
        }

        $selectableIds = @($currentScreen.selectableRungIds)
        $hasSelectionCursor = (-not $Plain) -and (-not $onFixScreen) -and ($null -eq $activeDeepPageIndex) -and ($selectableIds.Count -gt 0)
        $selectedRungId = ''
        if ($hasSelectionCursor) {
            $viewIdKey = [string]$currentScreen.id
            if (-not $selectedCursorByView.ContainsKey($viewIdKey)) {
                $defaultIndex = 0
                if (-not [string]::IsNullOrWhiteSpace([string]$currentScreen.defaultSelectedRungId)) {
                    $foundDefaultIndex = [Array]::IndexOf($selectableIds, [string]$currentScreen.defaultSelectedRungId)
                    if ($foundDefaultIndex -ge 0) {
                        $defaultIndex = $foundDefaultIndex
                    }
                }
                $selectedCursorByView[$viewIdKey] = $defaultIndex
            }
            $cursorIndex = [Math]::Max(0, [Math]::Min($selectableIds.Count - 1, [int]$selectedCursorByView[$viewIdKey]))
            $selectedCursorByView[$viewIdKey] = $cursorIndex
            $selectedRungId = [string]$selectableIds[$cursorIndex]
        }

        if ($shouldRender) {
            $visitedIds.Add([string]$currentScreen.id)

            if (-not $Plain -and $canReadConsole -and $null -eq $OutWriter -and $visitedIds.Count -gt 1) {
                try { [Console]::Clear() } catch {}
            }

            $skipPace = (-not $allowPace)
            & $emitLine (Format-TangoScreenHeader -Title ([string]$currentScreen.title) -LocalTime ([string]$currentScreen.localTime) -Width $effectiveWidth -ColorEnabled:$colorEnabled)
            & $emitLine ''

            if (-not [string]::IsNullOrWhiteSpace([string]$currentScreen.whatYouAreLookingAt)) {
                $whatText = 'what you are looking at: ' + [string]$currentScreen.whatYouAreLookingAt
                foreach ($chunkText in @(Split-TangoWrapLines -Text $whatText -MaxWidth $effectiveWidth)) {
                    & $emitLine (Format-TangoInk -Text $chunkText -Ink 'ash' -ColorEnabled:$colorEnabled)
                }
                & $emitLine ''
            }

            foreach ($bodyLine in $currentScreen.lines) {
                if ($null -eq $bodyLine) {
                    continue
                }
                $linePaceMs = if ($bodyLine -is [System.Collections.IDictionary] -and $bodyLine.paceMs -ge 0) { [int]$bodyLine.paceMs } else { $PaceMs }

                if ($bodyLine -is [System.Collections.IDictionary] -and $null -ne $bodyLine.resolve) {
                    $pendingPrompt = [string]$bodyLine.pendingText
                    $canOverwritePrompt = (-not $Plain) -and (-not $useScriptedKeys) -and ($null -eq $OutWriter) -and (-not [Console]::IsOutputRedirected)
                    if (-not $Plain -and -not [string]::IsNullOrWhiteSpace($pendingPrompt)) {
                        $styledPending = Format-TangoInk -Text $pendingPrompt -Ink 'ash' -ColorEnabled:$colorEnabled
                        if ($canOverwritePrompt) {
                            [Console]::Write($styledPending)
                        } else {
                            & $emitLine $styledPending
                        }
                    }
                    $resolvedItems = & $bodyLine.resolve
                    if ($canOverwritePrompt -and -not $Plain -and -not [string]::IsNullOrWhiteSpace($pendingPrompt)) {
                        $erasePrompt = "`r" + (' ' * ([Math]::Min($effectiveWidth, $pendingPrompt.Length))) + "`r"
                        [Console]::Write($erasePrompt)
                    }
                    foreach ($resolvedLine in @($resolvedItems)) {
                        if ($null -eq $resolvedLine) {
                            continue
                        }
                        foreach ($formattedRow in (Format-TangoScreenLine -Line $resolvedLine -Width $effectiveWidth -ColorEnabled:$colorEnabled)) {
                            & $emitLine $formattedRow
                        }
                        if (-not $skipPace) {
                            $skipPace = Wait-TangoPaceOrSkip -PaceMs $linePaceMs -CanReadConsole $canReadConsole
                        }
                    }
                    continue
                }

                foreach ($formattedRow in (Format-TangoScreenLine -Line $bodyLine -Width $effectiveWidth -ColorEnabled:$colorEnabled)) {
                    & $emitLine $formattedRow
                }
                if (-not $skipPace) {
                    $skipPace = Wait-TangoPaceOrSkip -PaceMs $linePaceMs -CanReadConsole $canReadConsole
                }
            }

            if ($hasSelectionCursor -and -not [string]::IsNullOrEmpty($selectedRungId)) {
                & $emitLine ''
                $selectionHintLine = New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text 'selected: ' -Ink 'ash'),
                    (New-TangoScreenSpan -Text $selectedRungId -Ink 'ember'),
                    (New-TangoScreenSpan -Text '  (up/down move, enter deep page)' -Ink 'ash')
                )
                foreach ($selectionRow in (Format-TangoScreenLine -Line $selectionHintLine -Width $effectiveWidth -ColorEnabled:$colorEnabled)) {
                    & $emitLine $selectionRow
                }
            }

            if ($showWhy) {
                foreach ($whyRow in (Format-TangoScreenWhyBlock -Screen $currentScreen -Width $effectiveWidth -ColorEnabled:$colorEnabled)) {
                    & $emitLine $whyRow
                }
            }

            $footerDisplay = [string]$currentScreen.footer
            if ($null -ne $OnSave -and -not [string]::IsNullOrWhiteSpace($footerDisplay) -and ($footerDisplay -notmatch '(?i)\bs\s+receipt\b')) {
                # Advertise the save control in every screen footer when OnSave is wired (L4 affordance).
                if ($footerDisplay -match '\s+q\s+done$') {
                    $footerDisplay = [regex]::Replace($footerDisplay, '(\s+q\s+done)$', '   s receipt$1')
                } else {
                    $footerDisplay = $footerDisplay + '   s receipt'
                }
            }
            if (-not [string]::IsNullOrWhiteSpace($footerDisplay) -or -not [string]::IsNullOrWhiteSpace($saveNoticeText)) {
                & $emitLine ''
                if (-not [string]::IsNullOrWhiteSpace($footerDisplay)) {
                    foreach ($chunkText in @(Split-TangoWrapLines -Text $footerDisplay -MaxWidth $effectiveWidth)) {
                        & $emitLine (Format-TangoInk -Text $chunkText -Ink 'ash' -ColorEnabled:$colorEnabled)
                    }
                }
                if (-not [string]::IsNullOrWhiteSpace($saveNoticeText)) {
                    foreach ($noticeChunk in @(Split-TangoWrapLines -Text $saveNoticeText -MaxWidth $effectiveWidth)) {
                        & $emitLine (Format-TangoInk -Text $noticeChunk -Ink $saveNoticeInk -ColorEnabled:$colorEnabled)
                    }
                }
            }
        }

        if ($Plain) {
            break
        }

        $nextKeyToken = $null
        if ($useScriptedKeys) {
            if ($keyPosition -ge $ScriptedKeys.Count) {
                break
            }
            $nextKeyToken = [string]$ScriptedKeys[$keyPosition]
            $keyPosition++
        } elseif ($canReadConsole) {
            try {
                $keyInfo = [Console]::ReadKey($true)
                $nextKeyToken = ConvertFrom-TangoConsoleKeyInfo -KeyInfo $keyInfo
            } catch {
                break
            }
        } else {
            break
        }

        $normalizedKey = if ($null -eq $nextKeyToken) { '' } else { $nextKeyToken.ToLowerInvariant() }
        $actionName = Resolve-TangoScreenAction -Key $nextKeyToken
        $shouldRender = $false

        if ($actionName -eq 'quit') {
            $actionHistory.Add($actionName)
            break
        } elseif ($actionName -eq 'save') {
            $actionHistory.Add($actionName)
            if ($null -ne $OnSave) {
                try {
                    $saveOutput = & $OnSave $currentScreen
                    if ($saveOutput -is [System.Collections.IDictionary] -and $saveOutput.Contains('message') -and -not [string]::IsNullOrWhiteSpace([string]$saveOutput['message'])) {
                        $saveNoticeText = [string]$saveOutput['message']
                    } elseif ($saveOutput -is [string] -and -not [string]::IsNullOrWhiteSpace($saveOutput)) {
                        $saveNoticeText = $saveOutput
                    } else {
                        $saveNoticeText = 'receipt saved'
                    }
                    $saveNoticeInk = 'verdigris'
                } catch {
                    $saveErrorReason = ($_.Exception.Message -replace '\r?\n', ' ').Trim()
                    if ([string]::IsNullOrWhiteSpace($saveErrorReason)) {
                        $saveErrorReason = 'write failed'
                    }
                    $saveNoticeText = "receipt not saved -- ($saveErrorReason)"
                    $saveNoticeInk = 'ash'
                }
                $shouldRender = $true
            }
        } elseif ($actionName -eq 'why') {
            $actionHistory.Add($actionName)
            $showWhy = -not $showWhy
            $saveNoticeText = ''
            $shouldRender = $true
        } elseif ($null -ne $activeDeepPageIndex) {
            if ($normalizedKey -eq 'left' -or $normalizedKey -eq 'leftarrow') {
                $actionHistory.Add('prev-rung')
                if ($activeDeepPageIndex -gt 0) {
                    $activeDeepPageIndex--
                    $showWhy = $false
                    $saveNoticeText = ''
                    $shouldRender = $true
                }
            } elseif ($normalizedKey -eq 'right' -or $normalizedKey -eq 'rightarrow') {
                $actionHistory.Add('next-rung')
                if ($activeDeepPageIndex -lt ($parentDeepPages.Count - 1)) {
                    $activeDeepPageIndex++
                    $showWhy = $false
                    $saveNoticeText = ''
                    $shouldRender = $true
                }
            } elseif ($normalizedKey -eq 'b' -or $normalizedKey -eq 'backspace') {
                $actionHistory.Add('back')
                $activeDeepPageIndex = $null
                $showWhy = $false
                $saveNoticeText = ''
                $shouldRender = $true
            } else {
                $actionHistory.Add('none')
            }
        } elseif ($hasSelectionCursor -and ($normalizedKey -eq 'up' -or $normalizedKey -eq 'uparrow' -or $normalizedKey -eq 'k')) {
            $actionHistory.Add('select-up')
            $viewIdKey = [string]$currentScreen.id
            if ([int]$selectedCursorByView[$viewIdKey] -gt 0) {
                $selectedCursorByView[$viewIdKey] = [int]$selectedCursorByView[$viewIdKey] - 1
                $showWhy = $false
                $saveNoticeText = ''
                $shouldRender = $true
            }
        } elseif ($hasSelectionCursor -and ($normalizedKey -eq 'down' -or $normalizedKey -eq 'downarrow' -or $normalizedKey -eq 'j')) {
            $actionHistory.Add('select-down')
            $viewIdKey = [string]$currentScreen.id
            if ([int]$selectedCursorByView[$viewIdKey] -lt ($selectableIds.Count - 1)) {
                $selectedCursorByView[$viewIdKey] = [int]$selectedCursorByView[$viewIdKey] + 1
                $showWhy = $false
                $saveNoticeText = ''
                $shouldRender = $true
            }
        } elseif ($hasSelectionCursor -and ($normalizedKey -eq 'enter' -or $normalizedKey -eq 'return') -and $parentDeepPages.Count -gt 0) {
            $actionHistory.Add('open-deep')
            for ($deepIndex = 0; $deepIndex -lt $parentDeepPages.Count; $deepIndex++) {
                if ([string]$parentDeepPages[$deepIndex].rungId -eq $selectedRungId) {
                    $activeDeepPageIndex = $deepIndex
                    $showWhy = $false
                    $saveNoticeText = ''
                    $shouldRender = $true
                    break
                }
            }
        } elseif (-not $onFixScreen -and $null -eq $activeSubViewKey -and $parentDeepPages.Count -gt 0 -and ($normalizedKey -eq 'enter' -or $normalizedKey -eq 'return')) {
            $actionHistory.Add('open-deep')
            $secondPageIndex = 0
            for ($deepIndex = 0; $deepIndex -lt $parentDeepPages.Count; $deepIndex++) {
                if ([string]$parentDeepPages[$deepIndex].rungId -eq 'second') {
                    $secondPageIndex = $deepIndex
                    break
                }
            }
            $activeDeepPageIndex = $secondPageIndex
            $showWhy = $false
            $saveNoticeText = ''
            $shouldRender = $true
        } elseif ($actionName -eq 'next') {
            $actionHistory.Add($actionName)
            if (-not $onFixScreen -and $null -eq $activeSubViewKey -and ($screenIndex + 1) -lt $Screens.Count) {
                $showWhy = $false
                $saveNoticeText = ''
                $screenIndex++
                $shouldRender = $true
            }
        } elseif ($actionName -eq 'back') {
            $actionHistory.Add($actionName)
            $showWhy = $false
            $saveNoticeText = ''
            if ($onFixScreen) {
                $onFixScreen = $false
                $screenIndex = $savedIndex
                $shouldRender = $true
            } elseif ($null -ne $activeSubViewKey) {
                $activeSubViewKey = $null
                $shouldRender = $true
            } elseif ($screenIndex -gt 0) {
                $screenIndex--
                $shouldRender = $true
            }

        } elseif ($actionName -eq 'fix') {
            $actionHistory.Add($actionName)
            $allowFixHere = ($null -eq $currentScreen.allowFix) -or [bool]$currentScreen.allowFix
            if ($null -ne $FixScreen -and -not $onFixScreen -and $allowFixHere) {
                $savedIndex = $screenIndex
                $onFixScreen = $true
                $showWhy = $false
                $saveNoticeText = ''
                $shouldRender = $true
            }
        } elseif ($actionName -eq 'shorter' -or $actionName -eq 'longer') {
            $actionHistory.Add($actionName)
            if (-not $onFixScreen -and $null -eq $activeSubViewKey -and $null -ne $parentScreen.subViews -and $parentScreen.subViews.Contains($actionName)) {
                if ($null -ne $parentScreen.onTransition) {
                    if (-not $Plain -and $canReadConsole -and $null -eq $OutWriter) {
                        try { [Console]::Clear() } catch {}
                    }
                    & $parentScreen.onTransition $actionName $Plain $NoAnim
                }
                $activeSubViewKey = $actionName
                $showWhy = $false
                $saveNoticeText = ''
                $shouldRender = $true
            }
        } elseif ($actionName -eq 'all') {
            $actionHistory.Add($actionName)
            if (-not $onFixScreen -and $activeSubViewKey -ne 'all' -and $null -ne $parentScreen.subViews -and $parentScreen.subViews.Contains('all')) {
                $activeSubViewKey = 'all'
                $showWhy = $false
                $saveNoticeText = ''
                $shouldRender = $true
            }
        } else {
            $actionHistory.Add($actionName)
        }
    }

    return [ordered]@{
        visited = $visitedIds.ToArray()
        actions = $actionHistory.ToArray()
        lines   = $capturedLines.ToArray()
    }
}
