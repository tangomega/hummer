<#
Script: 02-since-breakfast/SinceBreakfastScreens.ps1
What it does:
  Builds the 100-column screens of 'since breakfast' from the house model (HouseModel.ps1):
  home (the one-glance answer), rooms, day chart, how we know, heat machine, ladder of warmth,
  floor plan and sensors, plus the app's own logo drop. Screens are views of the model; they
  compute nothing new except layout.
Inputs:
  The Build-HouseModel hashtable, the source registry, and a width in columns.
Outputs:
  New-TangoScreen definitions for Render-TangoScreen and Invoke-TangoScreenSession.
Units:
  Degrees Celsius, kelvin on the ladder, hours for time constants, columns for layout.
Compatibility:
  Strictly 7-bit ASCII (glyphs from code points); Windows PowerShell 5.1 and PowerShell 7.
#>

$Script:SinceBreakfastGlyph = @{
    Degree    = [string][char]0x00B0
    PlusMinus = [string][char]0x00B1
    MidDot    = [string][char]0x00B7
    Rule      = [string][char]0x2500
    Light     = [string][char]0x2591
    Medium    = [string][char]0x2592
    Dark      = [string][char]0x2593
    Full      = [string][char]0x2588
    Tri       = [string][char]0x25B8
    CornerTL  = [string][char]0x231C
    CornerTR  = [string][char]0x231D
    CornerBL  = [string][char]0x231E
    CornerBR  = [string][char]0x231F
}

# Footer used on every screen after home; the keys come from Resolve-TangoScreenAction.
$Script:SinceBreakfastFooter = 'enter next   b back   ? why   q done'

function Get-SinceBreakfastVersion {
    <#
    What it does:
      Reads the app version from the one VERSION file.
    Inputs:
      none.
    Outputs:
      [string] such as '0.1.0-dev', or '' when the file is missing.
    #>
    $versionPath = Join-Path $PSScriptRoot 'VERSION'
    if (Test-Path -LiteralPath $versionPath) { return ([System.IO.File]::ReadAllText($versionPath)).Trim() }
    return ''
}

function New-SinceBreakfastLedgerLine {
    <#
    What it does:
      One 'key ..... value' screen line with dot leaders computed from the real width, so it is
      never wider than the window; a long value wraps under itself.
    Inputs:
      Key [string], Value [string], ValueInk [string], Width [int], KeyInk [string].
    Outputs:
      [object[]] one or more New-TangoScreenLine records.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [AllowEmptyString()][string]$Value = '',
        [string]$ValueInk = 'bone',
        [int]$Width = 100,
        [string]$KeyInk = 'ash'
    )
    $lineList = New-Object System.Collections.Generic.List[object]
    $minimumDots = 2
    $roomForValue = $Width - $Key.Length - $minimumDots - 2
    if ($Value.Length -le $roomForValue) {
        $dotCount = $Width - $Key.Length - $Value.Length - 2
        $lineList.Add((New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text $Key -Ink $KeyInk),
                    (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
                    (New-TangoScreenSpan -Text $Value -Ink $ValueInk))))
        return $lineList.ToArray()
    }
    $chunks = @(Split-TangoWrapLines -Text $Value -MaxWidth ([Math]::Max(20, $roomForValue)))
    $firstChunk = [string]$chunks[0]
    $dotCount = [Math]::Max($minimumDots, $Width - $Key.Length - $firstChunk.Length - 2)
    $lineList.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text $Key -Ink $KeyInk),
                (New-TangoScreenSpan -Text (' ' + ('.' * $dotCount) + ' ') -Ink 'dim'),
                (New-TangoScreenSpan -Text $firstChunk -Ink $ValueInk))))
    $indentText = ' ' * ($Width - $roomForValue)
    for ($chunkIndex = 1; $chunkIndex -lt $chunks.Count; $chunkIndex++) {
        $lineList.Add((New-TangoScreenLine -Spans @((New-TangoScreenSpan -Text ($indentText + [string]$chunks[$chunkIndex]) -Ink $ValueInk))))
    }
    return $lineList.ToArray()
}

function New-SinceBreakfastSectionLine {
    <#
    What it does:
      A '-- TX label --' section frame line, ruled to the full width.
    Inputs:
      Label [string], Width [int].
    Outputs:
      New-TangoScreenLine record.
    #>
    param([Parameter(Mandatory = $true)][string]$Label, [int]$Width = 100)
    $ruleGlyph = $Script:SinceBreakfastGlyph.Rule
    $headText = ($ruleGlyph * 2) + ' TX ' + $Label + ' '
    $tailCount = [Math]::Max(2, $Width - $headText.Length)
    return (New-TangoScreenLine -Spans @(
            (New-TangoScreenSpan -Text ($ruleGlyph * 2) -Ink 'dim'),
            (New-TangoScreenSpan -Text (' TX ' + $Label + ' ') -Ink 'ash'),
            (New-TangoScreenSpan -Text ($ruleGlyph * $tailCount) -Ink 'dim')))
}

function Get-SinceBreakfastVerdictInk {
    <#
    What it does:
      Picks the ink for an answer: ember only for a measured change (the one accent, live heat),
      bone for 'no change', ash for '--'.
    Inputs:
      Verdict [string].
    Outputs:
      [string] ink name.
    #>
    param([string]$Verdict)
    if ($Verdict -eq 'colder' -or $Verdict -eq 'warmer') { return 'ember' }
    if ($Verdict -eq 'no change') { return 'bone' }
    return 'ash'
}

function Format-SinceBreakfastLiveReading {
    <#
    What it does:
      Formats one live reading as 'value . label . age . note' with its quantity in the key.
    Inputs:
      Reading [hashtable], NowUtc [DateTime].
    Outputs:
      Ordered hashtable {key, value}.
    #>
    param([Parameter(Mandatory = $true)]$Reading, [Parameter(Mandatory = $true)][DateTime]$NowUtc)
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    # 'laptop chip (zone)' or 'outside air (weather.gov)': the quantity alone when it already names the room.
    $keyText = [string]$Reading.quantity
    if (-not $keyText.StartsWith([string]$Reading.room)) { $keyText = [string]$Reading.room + ' ' + $keyText }
    $sensorText = [string]$Reading.sensor
    # Windows names thermal zone counter instances like '\_tz.tzs0'; show 'zone tzs0'.
    if ($sensorText -match '^\\_tz\.(.+)$') { $sensorText = 'zone ' + $Matches[1] }
    if ($sensorText -like 'nws:*' -or $sensorText -eq 'weather.gov') { $sensorText = 'weather.gov' }
    $keyText = $keyText + ' (' + $sensorText + ')'
    $valueText = ''
    if ($null -eq $Reading.celsius) {
        $valueText = '-- (' + [string]$Reading.reason + ')'
    } else {
        $valueText = Format-HouseCelsiusText -Celsius $Reading.celsius -UncertaintyC $Reading.uncertainty_c -StepC $Reading.step_c -Reason ([string]$Reading.uncertainty_reason)
    }
    $valueText = $valueText + $midDot + [string]$Reading.label
    if (-not [string]::IsNullOrWhiteSpace([string]$Reading.observed_utc)) {
        $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
        $observedUtc = [DateTime]::Parse([string]$Reading.observed_utc, [System.Globalization.CultureInfo]::InvariantCulture, $styles)
        $ageSeconds = ($NowUtc - $observedUtc).TotalSeconds
        # A time more than a minute in the future came from a clock that is ahead (a peer, a
        # station); its age is not known, so it is not shown as fresh.
        if ($ageSeconds -lt -60.0) { $valueText = $valueText + $midDot + 'age -- (source clock ahead)' }
        else { $valueText = $valueText + $midDot + (Format-TangoAge -AgeSeconds ([Math]::Max(0.0, $ageSeconds))) }
    }
    return [ordered]@{ key = $keyText; value = $valueText }
}

function New-SinceBreakfastLiveRoomLines {
    <#
    What it does:
      The LIVE block: the LIVE line, what this machine measures now, and the live test room's
      breakfast answer per sensor from the service's ledger (or '--' with the reason).
    Inputs:
      Model [hashtable] (with here and, when built by the app, live_room), NowUtc, Width.
    Outputs:
      [object[]] screen lines.
    Why:
      Live and replay rows must never sit together unlabelled; this block always opens with the
      LIVE line, as the replay block opens with the REPLAY line.
    #>
    param([Parameter(Mandatory = $true)]$Model, [Parameter(Mandatory = $true)][DateTime]$NowUtc, [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $liveRoom = $null
    if ($Model.Contains('live_room')) { $liveRoom = $Model.live_room }
    $liveText = 'LIVE . this machine . measured here, today'
    if ($null -ne $liveRoom) { $liveText = [string]$liveRoom.line }
    $lineList.Add((New-TangoScreenLine -Text $liveText -Ink 'ember'))
    if (@($Model.here.readings).Count -eq 0) {
        $lineList.Add((New-TangoScreenLine -Text '-- (no live source read)' -Ink 'ash'))
    }
    foreach ($liveReading in @($Model.here.readings)) {
        $formatted = Format-SinceBreakfastLiveReading -Reading $liveReading -NowUtc $NowUtc
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key $formatted.key -Value $formatted.value -Width $Width)) { $lineList.Add($ledgerLine) }
    }
    if ($null -eq $liveRoom) { return $lineList.ToArray() }
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    foreach ($liveSensor in @($liveRoom.sensors)) {
        $liveSensorName = [string]$liveSensor.sensor
        if ($liveSensorName -match '^\\_tz\.(.+)$') { $liveSensorName = 'zone ' + $Matches[1] }
        $quantityText = [string]$liveSensor.quantity
        if (-not $quantityText.StartsWith([string]$liveSensor.room)) { $quantityText = [string]$liveSensor.room + ' ' + $quantityText }
        $keyText = $quantityText + ' since breakfast (' + $liveSensorName + ')'
        $valueText = [string]$liveSensor.answer.text + $midDot + 'C'
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key $keyText -Value $valueText -ValueInk (Get-SinceBreakfastVerdictInk -Verdict $liveSensor.answer.verdict) -Width $Width)) { $lineList.Add($ledgerLine) }
    }
    $ledgerText = '-- (' + [string]$liveRoom.reason + ')'
    if ([int]$liveRoom.ledger_rows -gt 0) {
        $firstLocal = [string]$liveRoom.ledger_first_local
        $lastLocal = [string]$liveRoom.ledger_last_local
        if ($firstLocal.Length -ge 16 -and $lastLocal.Length -ge 16) {
            $endText = $lastLocal
            if ($firstLocal.Substring(0, 10) -eq $lastLocal.Substring(0, 10)) { $endText = $lastLocal.Substring(11, 5) }
            $ledgerText = [string]$liveRoom.ledger_rows + ' measured rows, ' + $firstLocal + ' to ' + $endText + ' (since-breakfast-service)'
        } else {
            $ledgerText = '-- (ledger row timestamps missing)'
        }
    }
    foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key 'live ledger' -Value $ledgerText -Width $Width)) { $lineList.Add($ledgerLine) }
    return $lineList.ToArray()
}

function Build-SinceBreakfastHomeScreen {
    <#
    What it does:
      The first screen: the kitchen's answer on its own line, then every other replay room, then
      what this machine measures now. Calm, one glance; the depth is behind enter.
    Inputs:
      Model [hashtable], Width [int], NowUtc [DateTime].
    Outputs:
      New-TangoScreen record (id 'home').
    #>
    param([Parameter(Mandatory = $true)]$Model, [int]$Width = 100, [DateTime]$NowUtc = [DateTime]::UtcNow)
    $lineList = New-Object System.Collections.Generic.List[object]
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    $replayModel = $Model.replay
    $lineList.Add((New-TangoScreenLine -Text $replayModel.line -Ink 'plum-text'))
    $cursorText = $replayModel.cursor.Substring(0, 16) + ' recorded' + $midDot + 'breakfast ' + $(if ($Model.breakfast_time) { $Model.breakfast_time } else { '-- (not set)' })
    foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key 'replay cursor' -Value $cursorText -Width $Width)) { $lineList.Add($ledgerLine) }
    $lineList.Add((New-TangoScreenLine -Text ''))

    $kitchenRoom = $replayModel.rooms[0]
    $lineList.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text 'is the kitchen colder than it was at breakfast?' -Ink 'ash'))))
    $lineList.Add((New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text ('kitchen  ' + [string]$kitchenRoom.answer.text) -Ink (Get-SinceBreakfastVerdictInk -Verdict $kitchenRoom.answer.verdict)),
                (New-TangoScreenSpan -Text ('  C' + $midDot + 'same sensor, offset cancels') -Ink 'ash'))))
    $lineList.Add((New-TangoScreenLine -Text ''))
    $lineList.Add((New-SinceBreakfastSectionLine -Label 'other rooms since breakfast' -Width $Width))
    for ($roomIndex = 1; $roomIndex -lt $replayModel.rooms.Count; $roomIndex++) {
        $roomEntry = $replayModel.rooms[$roomIndex]
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key ([string]$roomEntry.room) -Value ([string]$roomEntry.answer.text) -ValueInk (Get-SinceBreakfastVerdictInk -Verdict $roomEntry.answer.verdict) -Width $Width)) {
            $lineList.Add($ledgerLine)
        }
    }
    $lineList.Add((New-TangoScreenLine -Text ''))
    $lineList.Add((New-SinceBreakfastSectionLine -Label 'here, now (this machine)' -Width $Width))
    foreach ($liveLine in @(New-SinceBreakfastLiveRoomLines -Model $Model -NowUtc $NowUtc -Width $Width)) { $lineList.Add($liveLine) }

    $whyItems = @(
        [ordered]@{ label = 'answer'; reason = 'now minus breakfast on one sensor; bound = 3 sd of successive quiet-hour differences'; source = 'replay T1'; provenance = 'C' },
        [ordered]@{ label = 'replay'; reason = 'a real recording of another house, 2016; never this house'; source = 'UCI appliances energy prediction, CC BY 4.0'; provenance = 'S' },
        [ordered]@{ label = 'here'; reason = 'what this machine can measure itself now; a chip is not room air'; source = 'thermal zones / weather station'; provenance = 'M' }
    )
    return (New-TangoScreen -Id 'home' -Title ('since breakfast ' + [string]$Model.version) -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'each room''s temperature change since breakfast in a recorded house, and what this machine measures now' `
            -Lines $lineList.ToArray() -Footer 'enter rooms   ? why   q done' -WhyItems $whyItems -AllowFix $false)
}

function Build-SinceBreakfastRoomsScreen {
    <#
    What it does:
      Every replay room in full: breakfast reading time, now reading time, the change with its
      bound, and how the bound was measured (number of quiet differences).
    Inputs:
      Model [hashtable], Width [int].
    Outputs:
      New-TangoScreen record (id 'rooms').
    #>
    param([Parameter(Mandatory = $true)]$Model, [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    $plusMinus = $Script:SinceBreakfastGlyph.PlusMinus
    $degreeUnit = $Script:SinceBreakfastGlyph.Degree + 'C'
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $lineList.Add((New-TangoScreenLine -Text ''))
    foreach ($roomEntry in $Model.replay.rooms) {
        $answer = $roomEntry.answer
        $lineList.Add((New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text ([string]$roomEntry.room) -Ink 'bone'),
                    (New-TangoScreenSpan -Text ('  ' + [string]$roomEntry.quantity + $midDot + 'sensor ' + [string]$roomEntry.sensor) -Ink 'ash'))))
        $changeText = [string]$answer.text
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key '  since breakfast' -Value $changeText -ValueInk (Get-SinceBreakfastVerdictInk -Verdict $answer.verdict) -Width $Width)) { $lineList.Add($ledgerLine) }
        $timesText = '-- (' + [string]$answer.reason + ')'
        if ($null -ne $answer.breakfast_time) { $timesText = [string]$answer.breakfast_time + ' to ' + [string]$answer.now_time + ' recorded' }
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key '  readings' -Value $timesText -Width $Width)) { $lineList.Add($ledgerLine) }
        $repeat = $roomEntry.repeatability
        $repeatText = '-- (' + [string]$repeat.reason + ')'
        if ($null -ne $repeat.bound_c) {
            $repeatText = $plusMinus + ' ' + (Format-TangoPrecisionValue -Value ([double]$repeat.bound_c) -Uncertainty ([double]$repeat.bound_c)) + ' ' + $degreeUnit + $midDot + 'C' + $midDot + [string]$repeat.differences + ' quiet differences, whole recording'
        }
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key '  change bound' -Value $repeatText -Width $Width)) { $lineList.Add($ledgerLine) }
    }
    return (New-TangoScreen -Id 'rooms' -Title 'rooms' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'each recorded room: which two readings were compared, the change, and how its bound was measured' `
            -Lines $lineList.ToArray() -Footer $Script:SinceBreakfastFooter -AllowFix $false)
}

function Build-SinceBreakfastKnowScreen {
    <#
    What it does:
      How we know: where every kind of number on the home screen comes from, and where
      measurement stops.
    Inputs:
      Model [hashtable], Width [int].
    Outputs:
      New-TangoScreen record (id 'know').
    #>
    param([Parameter(Mandatory = $true)]$Model, [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $pairs = @(
        @('replay house', 'UCI appliances energy prediction (Candanedo, Feldheim, Deramaix 2017), CC BY 4.0 . S'),
        @('replay span', ([string]$Model.replay.span + ' recorded local')),
        @('replay cursor', [string]$Model.replay.cursor_rule),
        @('time zone', '-- (the source states none; times are shown as recorded)'),
        @('absolute accuracy', '-- (the source states none; absolute values are not shown)'),
        @('change bound', '3 sd of successive differences, 01:00 to 05:00, at most 15 min apart . C'),
        @('why it is enough', 'a change on one sensor cancels its fixed offset; drift between readings is not covered'),
        @('breakfast', ($(if ($Model.breakfast_time) { [string]$Model.breakfast_time + ' . ' + [string]$Model.breakfast_note } else { '-- (breakfast time not set)' }))),
        @('breakfast reading', 'the last reading at or before breakfast, within 10 min; no interpolation'),
        @('verdict', 'colder or warmer only when the change is larger than its bound'),
        @('laptop chip', 'Windows thermal zone counter, whole kelvin . M . accuracy not documented . not room air'),
        @('outside, live', 'nearest US weather station when a location is typed once; none is assumed'),
        @('people', 'not measured; this tool never says who was home or why a room changed')
    )
    foreach ($pair in $pairs) {
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key $pair[0] -Value $pair[1] -Width $Width)) { $lineList.Add($ledgerLine) }
    }
    return (New-TangoScreen -Id 'know' -Title 'how we know' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'where each number comes from, and where measurement stops' `
            -Lines $lineList.ToArray() -Footer $Script:SinceBreakfastFooter -AllowFix $false)
}

function Format-SinceBreakfastDitherRow {
    <#
    What it does:
      Draws one room's day as a row of dither cells, one cell per recorded reading slot, each at
      one of five levels (empty, light, medium, dark, full) between that day's own lowest and
      highest reading. A missing slot is a space. Five levels is the resolution of the row; the
      numbers that matter (the range and its bound) are printed beside it.
    Inputs:
      Values [double[]] - NaN for a missing slot.
    Outputs:
      [string] of Values.Count cells.
    #>
    param([Parameter(Mandatory = $true)][double[]]$Values)
    $levelGlyphs = @('.', $Script:SinceBreakfastGlyph.Light, $Script:SinceBreakfastGlyph.Medium, $Script:SinceBreakfastGlyph.Dark, $Script:SinceBreakfastGlyph.Full)
    $lowValue = [double]::PositiveInfinity
    $highValue = [double]::NegativeInfinity
    foreach ($value in $Values) {
        if ([double]::IsNaN($value)) { continue }
        if ($value -lt $lowValue) { $lowValue = $value }
        if ($value -gt $highValue) { $highValue = $value }
    }
    $builder = New-Object System.Text.StringBuilder
    foreach ($value in $Values) {
        if ([double]::IsNaN($value)) { [void]$builder.Append(' '); continue }
        $levelIndex = 0
        if ($highValue -gt $lowValue) {
            $levelIndex = [int][Math]::Floor((($value - $lowValue) / ($highValue - $lowValue)) * 4.0 + 0.5)
        }
        [void]$builder.Append($levelGlyphs[$levelIndex])
    }
    return $builder.ToString()
}

function Build-SinceBreakfastDayScreen {
    <#
    What it does:
      The replay day so far, room by room: a dither row per room (one cell per 30 minutes, the
      mean of the recorded readings in that slot is NOT used; the cell holds the last reading in
      the slot), the day's range on that sensor with its change bound, and a breakfast tick.
    Inputs:
      Model [hashtable], DayReadings [object[]] (replay readings from 00:00 to the cursor), Width.
    Outputs:
      New-TangoScreen record (id 'day').
    #>
    param([Parameter(Mandatory = $true)]$Model, [object[]]$DayReadings = @(), [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $plusMinus = $Script:SinceBreakfastGlyph.PlusMinus
    $degreeUnit = $Script:SinceBreakfastGlyph.Degree + 'C'
    $slotMinutes = 30
    $slotCount = [int](24 * 60 / $slotMinutes)
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $axisText = (' ' * 22) + '00' + (' ' * 10) + '06' + (' ' * 10) + '12' + (' ' * 10) + '18' + (' ' * 8) + '24'
    $lineList.Add((New-TangoScreenLine -Text $axisText -Ink 'dim'))
    $breakfastSlot = -1
    if ($Model.breakfast_time) {
        $breakfastParts = ([string]$Model.breakfast_time).Split(':')
        $breakfastSlot = [int][Math]::Floor(([int]$breakfastParts[0] * 60 + [int]$breakfastParts[1]) / $slotMinutes)
        $tickText = (' ' * (22 + $breakfastSlot)) + [string][char]0x2193 + ' breakfast'
        $lineList.Add((New-TangoScreenLine -Text $tickText -Ink 'ash'))
    }
    foreach ($roomEntry in $Model.replay.rooms) {
        $slotValues = New-Object 'double[]' $slotCount
        for ($slotIndex = 0; $slotIndex -lt $slotCount; $slotIndex++) { $slotValues[$slotIndex] = [double]::NaN }
        $cursorDay = ([string]$Model.replay.cursor).Substring(0, 10)
        foreach ($reading in $DayReadings) {
            if ($reading.sensor -ne $roomEntry.sensor -or $null -eq $reading.celsius) { continue }
            $localText = [string]$reading.recorded_local
            if (-not $localText.StartsWith($cursorDay)) { continue }
            $minuteOfDay = [int]$localText.Substring(11, 2) * 60 + [int]$localText.Substring(14, 2)
            $slotValues[[int][Math]::Floor($minuteOfDay / $slotMinutes)] = [double]$reading.celsius
        }
        $rowText = Format-SinceBreakfastDitherRow -Values $slotValues
        $rangeText = '--'
        $presentValues = @($slotValues | Where-Object { -not [double]::IsNaN($_) })
        if ($presentValues.Count -ge 2 -and $null -ne $roomEntry.repeatability.bound_c) {
            $rangeValue = ($presentValues | Measure-Object -Maximum).Maximum - ($presentValues | Measure-Object -Minimum).Minimum
            $boundValue = [double]$roomEntry.repeatability.bound_c
            $rangeText = 'range ' + (Format-TangoPrecisionValue -Value $rangeValue -Uncertainty $boundValue) + ' ' + $plusMinus + ' ' + (Format-TangoPrecisionValue -Value $boundValue -Uncertainty $boundValue)
        }
        $roomLabel = ([string]$roomEntry.room)
        if ($roomLabel.Length -gt 20) { $roomLabel = $roomLabel.Substring(0, 20) }
        $roomLabel = $roomLabel.PadRight(22)
        $lineList.Add((New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text $roomLabel -Ink 'ash'),
                    (New-TangoScreenSpan -Text $rowText -Ink 'verdigris'),
                    (New-TangoScreenSpan -Text (' ' + $rangeText) -Ink 'bone'))))
    }
    $lineList.Add((New-TangoScreenLine -Text ''))
    $lineList.Add((New-TangoScreenLine -Text ('each cell is the last reading in 30 minutes, on five levels between that room''s own lowest and highest today; blank = after the cursor or no reading; ranges in ' + $degreeUnit) -Ink 'ash'))
    return (New-TangoScreen -Id 'day' -Title 'the day so far' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'each recorded room from midnight to the replay cursor, fuller cell = warmer within that room' `
            -Lines $lineList.ToArray() -Footer $Script:SinceBreakfastFooter -AllowFix $false)
}

function Build-SinceBreakfastHeatScreen {
    <#
    What it does:
      The house as a heat machine: each room's cooling time constant tau (Newton's law of cooling,
      fitted over the whole recording against the house's outside sensor), ranked shortest first,
      with how many cooling windows were kept and the spread between them.
    Inputs:
      Model [hashtable] (with heat), Width [int].
    Outputs:
      New-TangoScreen record (id 'heat').
    #>
    param([Parameter(Mandatory = $true)]$Model, [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $lineList.Add((New-TangoScreenLine -Text 'when no heat is added, a room''s excess over outside falls as exp(-t / tau). shorter tau = heat leaves faster.' -Ink 'ash'))
    $lineList.Add((New-TangoScreenLine -Text ''))
    if ($null -eq $Model.heat) {
        $lineList.Add((New-TangoScreenLine -Text '-- (heat machine not computed)' -Ink 'ash'))
    } else {
        $summaryByRoom = @{}
        foreach ($summary in $Model.heat.summaries) { $summaryByRoom[[string]$summary.room] = $summary }
        $maximumTau = 0.0
        foreach ($rankEntry in $Model.heat.ranking) { if ($null -ne $rankEntry.tau_median_h -and [double]$rankEntry.tau_median_h -gt $maximumTau) { $maximumTau = [double]$rankEntry.tau_median_h } }
        foreach ($rankEntry in $Model.heat.ranking) {
            $summary = $summaryByRoom[[string]$rankEntry.room]
            $rankText = ([string]$rankEntry.rank_text).PadLeft(2)
            $barText = ''
            if ($null -ne $rankEntry.tau_median_h -and $maximumTau -gt 0) {
                # Bar length is the median tau on a linear scale to the longest one: 40 columns.
                $barText = $Script:SinceBreakfastGlyph.Full * [int][Math]::Max(1, [Math]::Round(40.0 * [double]$rankEntry.tau_median_h / $maximumTau))
            }
            $valueText = [string]$summary.tau_text + $midDot + 'C' + $midDot + 'spread ' + [string]$summary.spread_text + $midDot + [string]$summary.accepted_count + ' kept, ' + [string]$summary.rejected_count + ' rejected'
            if ($null -eq $rankEntry.tau_median_h) {
                # No window kept: say why in place of the numbers (the summary's own reason).
                $valueText = '-- (' + [string]$summary.reason + ')' + $midDot + [string]$summary.rejected_count + ' rejected'
            }
            $lineList.Add((New-TangoScreenLine -Spans @(
                        (New-TangoScreenSpan -Text ($rankText + '  ' + ([string]$rankEntry.room).PadRight(18)) -Ink 'bone'),
                        (New-TangoScreenSpan -Text $barText -Ink 'verdigris'))))
            $lineList.Add((New-TangoScreenLine -Text ('    ' + $valueText) -Ink 'ash'))
        }
    }
    $lineList.Add((New-TangoScreenLine -Text ''))
    if (@($Model.heat.ranking | Where-Object { $null -eq $_.rank }).Count -gt 0) {
        $lineList.Add((New-TangoScreenLine -Text '-- in place of a rank: that room''s spread overlaps another''s, so their order is not known. rooms are listed by median only.' -Ink 'ash'))
    }
    $lineList.Add((New-TangoScreenLine -Text ('fitted ' + [string]$Model.heat.span_text + ' against ' + [string]$Model.heat.outside + '. the tau is a median over kept windows; the spread is their range, not a bound. it never says why a room cooled.') -Ink 'ash'))
    return (New-TangoScreen -Id 'heat' -Title 'the house as a heat machine' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'how fast each recorded room loses its warmth to outside, fitted from its own cooling curves' `
            -Lines $lineList.ToArray() -Footer $Script:SinceBreakfastFooter -AllowFix $false)
}

function Format-SinceBreakfastKelvin {
    <#
    What it does:
      Formats a kelvin value compactly at the precision its rung states: exact values as written,
      MK and kK for large values.
    Inputs:
      ValueK [double], UncertaintyK (number, 'exact' or $null).
    Outputs:
      [string]
    #>
    param([double]$ValueK, $UncertaintyK)
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $plusMinus = $Script:SinceBreakfastGlyph.PlusMinus
    if ($null -ne $UncertaintyK -and -not ($UncertaintyK -is [string])) {
        $boundValue = [double]$UncertaintyK
        return (Format-TangoPrecisionValue -Value $ValueK -Uncertainty $boundValue) + ' K ' + $plusMinus + ' ' + (Format-TangoPrecisionValue -Value $boundValue -Uncertainty $boundValue)
    }
    if ($ValueK -ge 1e6) { return ($ValueK / 1e6).ToString('0.##', $invariantCulture) + ' MK' }
    if ($ValueK -lt 1e-3 -and $ValueK -gt 0) { return $ValueK.ToString('0.#E+0', $invariantCulture) + ' K' }
    return $ValueK.ToString('0.#####', $invariantCulture) + ' K'
}

function Build-SinceBreakfastLadderScreen {
    <#
    What it does:
      The ladder of warmth: every rung from absolute zero to the Sun's core on a log scale, with
      its kind (defined, measured, modelled) and source, and the kitchen as the live rung.
    Inputs:
      Model [hashtable], Width [int].
    Outputs:
      New-TangoScreen record (id 'ladder').
    #>
    param([Parameter(Mandatory = $true)]$Model, [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    $rungs = @($Model.ladder.rungs)
    # Log scale from 1e-10 K to 1e8 K over 26 columns: wide enough to separate every rung.
    $logLow = -10.0
    $logHigh = 8.0
    $barColumns = 26
    for ($rungIndex = $rungs.Count - 1; $rungIndex -ge 0; $rungIndex--) {
        $rung = $rungs[$rungIndex]
        $nameText = ([string]$rung.name)
        if ($nameText.Length -gt 33) { $nameText = $nameText.Substring(0, 33) }
        $isLive = ([string]$rung.provenance -eq 'live')
        $valueK = $null
        if ($isLive) {
            if ($null -ne $Model.ladder.live_c) { $valueK = [double]$Model.ladder.live_c + 273.15 }
        } elseif ($null -ne $rung.value_k) { $valueK = [double]$rung.value_k }
        $barText = ''
        if ($null -ne $valueK -and $valueK -gt 0) {
            $position = [int][Math]::Round(($([Math]::Log10($valueK)) - $logLow) / ($logHigh - $logLow) * $barColumns)
            $position = [Math]::Max(1, [Math]::Min($barColumns, $position))
            $barText = ($Script:SinceBreakfastGlyph.Light * ($position - 1)) + $Script:SinceBreakfastGlyph.Full
        } elseif ($null -ne $valueK) {
            $barText = '0'
        }
        $barText = $barText.PadRight($barColumns)
        if ($isLive) {
            $valueText = '-- (accuracy not stated by source)'
            $nameText = 'kitchen, replay ' + ([string]$Model.ladder.live_at).Substring(11, 5)
        } elseif ([string]$rung.provenance -eq 'exact') {
            # 'by definition', not 'exact': these are defined values (a scale's zero, an IAU nominal
            # value), not measurements of water or of the Sun.
            $valueText = (Format-SinceBreakfastKelvin -ValueK ([double]$rung.value_k) -UncertaintyK $null) + ' by definition'
        } elseif ($null -ne $rung.range_k -and @($rung.range_k).Count -eq 2) {
            # A range rung shows its range; its single value only places it in order.
            $valueText = (Format-SinceBreakfastKelvin -ValueK ([double]@($rung.range_k)[0]) -UncertaintyK $null) + ' to ' + (Format-SinceBreakfastKelvin -ValueK ([double]@($rung.range_k)[1]) -UncertaintyK $null) + ' (' + [string]$rung.kind + ' range)'
        } else {
            $valueText = Format-SinceBreakfastKelvin -ValueK ([double]$rung.value_k) -UncertaintyK $rung.uncertainty_k
            if ($null -eq $rung.uncertainty_k) { $valueText = $valueText + ' (' + [string]$rung.kind + ', no stated bound)' }
        }
        $inkName = 'bone'
        if ($isLive) { $inkName = 'ember' }
        $lineList.Add((New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text ($nameText.PadRight(35)) -Ink $inkName),
                    (New-TangoScreenSpan -Text $barText -Ink 'verdigris'),
                    (New-TangoScreenSpan -Text ('  ' + $valueText) -Ink $(if ($isLive) { 'ash' } else { 'bone' })))))
    }
    $lineList.Add((New-TangoScreenLine -Text ''))
    $lineList.Add((New-TangoScreenLine -Text ('log scale, 1e-10 K at the left to 1e8 K at the right. sources in research/warmth-ladder.md' + $midDot + 'modelled rungs are not measurements') -Ink 'ash'))
    return (New-TangoScreen -Id 'ladder' -Title 'ladder of warmth' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'temperatures from absolute zero to the Sun''s core, each with its source; the kitchen sits among them' `
            -Lines $lineList.ToArray() -Footer $Script:SinceBreakfastFooter -AllowFix $false)
}

function Build-SinceBreakfastFloorScreen {
    <#
    What it does:
      A floor plan schematic of the recorded house: each room a cell with its change since
      breakfast. The real layout of the recorded house is not published, so rooms sit in a plain
      grid in recording order, and the screen says so. Frank's own layout replaces it later.
    Inputs:
      Model [hashtable], Width [int].
    Outputs:
      New-TangoScreen record (id 'floor').
    #>
    param([Parameter(Mandatory = $true)]$Model, [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $glyph = $Script:SinceBreakfastGlyph
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $lineList.Add((New-TangoScreenLine -Text 'schematic: the recorded house''s real layout is not published, so rooms are shown in a grid, not as placed' -Ink 'ash'))
    $lineList.Add((New-TangoScreenLine -Text ''))
    $indoorRooms = @($Model.replay.rooms | Where-Object { $_.quantity -eq 'air' })
    $outdoorRooms = @($Model.replay.rooms | Where-Object { $_.quantity -ne 'air' })
    $cellWidth = 31
    $columnsPerRow = 3
    for ($rowStart = 0; $rowStart -lt $indoorRooms.Count; $rowStart += $columnsPerRow) {
        $rowRooms = @($indoorRooms[$rowStart..([Math]::Min($indoorRooms.Count, $rowStart + $columnsPerRow) - 1)])
        $topSpans = New-Object System.Collections.Generic.List[object]
        $nameSpans = New-Object System.Collections.Generic.List[object]
        $valueSpans = New-Object System.Collections.Generic.List[object]
        $bottomSpans = New-Object System.Collections.Generic.List[object]
        foreach ($roomEntry in $rowRooms) {
            $innerWidth = $cellWidth - 2
            $topSpans.Add((New-TangoScreenSpan -Text ($glyph.CornerTL + (' ' * $innerWidth) + $glyph.CornerTR + ' ') -Ink 'auburn'))
            $nameText = ' ' + ([string]$roomEntry.room)
            $nameSpans.Add((New-TangoScreenSpan -Text (' ' + $nameText.PadRight($innerWidth).Substring(0, $innerWidth) + '  ') -Ink 'bone'))
            $answer = $roomEntry.answer
            $shortText = '--'
            if ($answer.verdict -eq 'colder' -or $answer.verdict -eq 'warmer') {
                $shortText = (Format-TangoPrecisionValue -Value ([Math]::Abs([double]$answer.change_c)) -Uncertainty ([double]$answer.bound_c)) + ' ' + $glyph.Degree + 'C ' + [string]$answer.verdict + ' ' + $glyph.PlusMinus + ' ' + (Format-TangoBound -Bound ([double]$answer.bound_c)) + ' ' + $glyph.Degree + 'C'
            } elseif ($answer.verdict -eq 'no change') {
                $shortText = 'no change > ' + $glyph.PlusMinus + ' ' + (Format-TangoBound -Bound ([double]$answer.bound_c))
            }
            $valueSpans.Add((New-TangoScreenSpan -Text (' ' + (' ' + $shortText).PadRight($innerWidth).Substring(0, $innerWidth) + '  ') -Ink (Get-SinceBreakfastVerdictInk -Verdict $answer.verdict)))
            $bottomSpans.Add((New-TangoScreenSpan -Text ($glyph.CornerBL + (' ' * $innerWidth) + $glyph.CornerBR + ' ') -Ink 'auburn'))
        }
        $lineList.Add((New-TangoScreenLine -Spans $topSpans.ToArray()))
        $lineList.Add((New-TangoScreenLine -Spans $nameSpans.ToArray()))
        $lineList.Add((New-TangoScreenLine -Spans $valueSpans.ToArray()))
        $lineList.Add((New-TangoScreenLine -Spans $bottomSpans.ToArray()))
    }
    $lineList.Add((New-TangoScreenLine -Text ''))
    foreach ($roomEntry in $outdoorRooms) {
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key ([string]$roomEntry.room) -Value ([string]$roomEntry.answer.text) -ValueInk (Get-SinceBreakfastVerdictInk -Verdict $roomEntry.answer.verdict) -Width $Width)) { $lineList.Add($ledgerLine) }
    }
    return (New-TangoScreen -Id 'floor' -Title 'floor plan' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'every recorded room at once, with its change since breakfast' `
            -Lines $lineList.ToArray() -Footer $Script:SinceBreakfastFooter -AllowFix $false)
}

function Build-SinceBreakfastSensorsScreen {
    <#
    What it does:
      Sensors from anything: every source plugin found, what it measures, its bound and where the
      bound comes from, and whether it can run on this machine now.
    Inputs:
      Model [hashtable], Registry [object[]] (Get-SourceRegistry), Width [int].
    Outputs:
      New-TangoScreen record (id 'sensors').
    #>
    param([Parameter(Mandatory = $true)]$Model, [object[]]$Registry = @(), [int]$Width = 100)
    $lineList = New-Object System.Collections.Generic.List[object]
    $lineList.Add((New-TangoScreenLine -Text $Model.replay.line -Ink 'plum-text'))
    $midDot = ' ' + $Script:SinceBreakfastGlyph.MidDot + ' '
    foreach ($entry in $Registry) {
        $info = $entry.info
        $statusTag = '[ OK ]'
        $statusInk = 'ok'
        if (-not $entry.available) { $statusTag = '[ -- ]'; $statusInk = 'ash' }
        $nameText = [string]$entry.name
        if ($null -ne $info) { $nameText = [string]$info.name }
        $lineList.Add((New-TangoScreenLine -Spans @(
                    (New-TangoScreenSpan -Text ($statusTag + ' ') -Ink $statusInk),
                    (New-TangoScreenSpan -Text $nameText -Ink 'bone'))))
        if ($null -ne $info) {
            $boundText = '-- (' + [string]$info.bound_source + ')'
            if ($null -ne $info.bound) { $boundText = $Script:SinceBreakfastGlyph.PlusMinus + ' ' + [string]$info.bound + ' ' + $Script:SinceBreakfastGlyph.Degree + 'C (' + [string]$info.bound_source + ')' }
            $detailText = [string]$info.quantity + $midDot + [string]$info.label + $midDot + 'bound ' + $boundText
            foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key '       measures' -Value $detailText -Width $Width)) { $lineList.Add($ledgerLine) }
        }
        $whyText = 'available here'
        if (-not $entry.available) { $whyText = '-- (' + [string]$entry.reason + ')' }
        foreach ($ledgerLine in (New-SinceBreakfastLedgerLine -Key '       here' -Value $whyText -Width $Width)) { $lineList.Add($ledgerLine) }
    }
    $lineList.Add((New-TangoScreenLine -Text ''))
    $lineList.Add((New-TangoScreenLine -Text 'a device becomes a room thermometer only after a side-by-side run next to a sensor with a stated bound.' -Ink 'ash'))
    return (New-TangoScreen -Id 'sensors' -Title 'sensors from anything' -LocalTime ([string]$Model.local_time).Substring(11, 5) `
            -WhatYouAreLookingAt 'every source this app knows, what it really measures, and whether it runs on this machine' `
            -Lines $lineList.ToArray() -Footer 'b back   ? why   q done' -AllowFix $false)
}

function Show-SinceBreakfastLogoDrop {
    <#
    What it does:
      The app's own brief, skippable logo drop: the t> mark, then a degree sign that drops three
      rows in steps beside it, then the subtitle with the version. Never under -Plain or when
      output is redirected. About 0.9 s; any key skips it.
    Inputs:
      Version [string], Width [int], Height [int], Plain [switch], NoAnim [switch].
    Outputs:
      Ordered hashtable {shown, skipped}.
    #>
    param([string]$Version = '', [int]$Width = 100, [int]$Height = 34, [switch]$Plain, [switch]$NoAnim)
    if ($Plain) { return [ordered]@{ shown = $false; skipped = $false } }
    try { if ([Console]::IsOutputRedirected) { return [ordered]@{ shown = $false; skipped = $false } } } catch { return [ordered]@{ shown = $false; skipped = $false } }
    $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
    $escapeChar = [char]27
    $canReadConsole = Test-TangoConsoleInputAvailable
    $markRow = [Math]::Max(2, [int][Math]::Floor($Height / 2) - 2)
    $markCol = [Math]::Max(1, [int][Math]::Floor(($Width - 4) / 2))
    $subtitleText = 'tangoSHELL ' + $Script:SinceBreakfastGlyph.MidDot + ' since breakfast ' + $Version
    $subtitleCol = [Math]::Max(1, [int][Math]::Floor(($Width - $subtitleText.Length) / 2) + 1)
    $markText = 't' + $Script:SinceBreakfastGlyph.Tri
    $wasSkipped = $false
    if ($colorEnabled) { [Console]::Write("$escapeChar[48;2;14;11;10m$escapeChar[2J$escapeChar[H$escapeChar[?25l") } else { [Console]::Write("$escapeChar[2J$escapeChar[H") }
    try {
        [Console]::Write("$escapeChar[${markRow};${markCol}H" + (Format-TangoInk -Text $markText -Ink 'ember' -ColorEnabled:$colorEnabled))
        # The degree sign drops one row per step; each step is a held frame, no easing.
        for ($dropStep = 0; $dropStep -le 3; $dropStep++) {
            if ($dropStep -gt 0) { [Console]::Write("$escapeChar[$($markRow - 3 + $dropStep - 1);$($markCol + 3)H ") }
            [Console]::Write("$escapeChar[$($markRow - 3 + $dropStep);$($markCol + 3)H" + (Format-TangoInk -Text $Script:SinceBreakfastGlyph.Degree -Ink 'ember' -ColorEnabled:$colorEnabled))
            if (-not $NoAnim -and (Wait-TangoPaceOrSkip -PaceMs 140 -CanReadConsole $canReadConsole)) { $wasSkipped = $true; break }
        }
        if (-not $wasSkipped) {
            [Console]::Write("$escapeChar[$($markRow + 2);${subtitleCol}H" + (Format-TangoInk -Text $subtitleText -Ink 'ash' -ColorEnabled:$colorEnabled))
            if (-not $NoAnim -and (Wait-TangoPaceOrSkip -PaceMs 350 -CanReadConsole $canReadConsole)) { $wasSkipped = $true }
        }
    } finally {
        if ($colorEnabled) { [Console]::Write("$escapeChar[0m$escapeChar[?25h") }
        try { [Console]::Clear() } catch { }
    }
    return [ordered]@{ shown = $true; skipped = $wasSkipped }
}
