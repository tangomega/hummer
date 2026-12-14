<#
Script: 02-since-breakfast/tests/SinceBreakfastApp.Tests.ps1
What it does:
  Tests the since breakfast app: the screen helpers (ledger lines never wider than the window,
  dither rows, inks), every screen rendered from a hand-built model, and the entry script run as
  a child process on this engine (-Plain -Screen all, -Json, -Version, usage errors).
Inputs:
  The committed replay recording (no network: the child runs use -Offline). The child runs read
  this machine's thermal zone counter, a local read; no assertion depends on its value.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Columns; degrees Celsius.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path $chapterDir 'Breakfast.ps1')
. (Join-Path $chapterDir 'HeatMachine.ps1')
. (Join-Path (Join-Path $chapterDir 'sources') 'ReplaySource.ps1')
. (Join-Path $chapterDir 'HouseModel.ps1')
. (Join-Path $chapterDir 'SinceBreakfastScreens.ps1')

Reset-TestSuite

$Script:AppScript = Join-Path $chapterDir 'since-breakfast.ps1'
$Script:EnginePath = (Get-Process -Id $PID).Path
$Script:ReplayLine = 'REPLAY . a low-energy house in Belgium . not this house'

function Invoke-TestApp {
    <# Runs the entry script on this engine with the given arguments; returns {lines, exit}. #>
    param([string[]]$Arguments)
    $allArguments = @('-NoProfile')
    if ($Script:EnginePath -match 'powershell\.exe$') { $allArguments += @('-ExecutionPolicy', 'Bypass') }
    $allArguments += @('-File', $Script:AppScript) + $Arguments
    # The child writes UTF-8 (Set-TangoConsoleUtf8); read it as UTF-8 whatever this console uses.
    $previousEncoding = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        $outputLines = @(& $Script:EnginePath @allArguments 2>&1 | ForEach-Object { [string]$_ })
    } finally {
        [Console]::OutputEncoding = $previousEncoding
    }
    return [ordered]@{ lines = $outputLines; exit = $LASTEXITCODE }
}

function New-TestAnswer {
    <# A Build-BreakfastAnswer-shaped record for hand-built models. #>
    param([string]$Verdict, $Change, $Bound, [string]$Text)
    return [ordered]@{ verdict = $Verdict; change_c = $Change; bound_c = $Bound; text = $Text; reason = 'test'; breakfast_time = '08:10'; now_time = '11:30' }
}

function New-TestModel {
    <# A small hand-built model: three rooms, one outside sensor, one live chip, a heat ranking. #>
    $repeat = [ordered]@{ bound_c = 0.1; differences = 40; reason = '' }
    $rooms = @(
        [ordered]@{ room = 'kitchen'; sensor = 'T1'; quantity = 'air'; answer = (New-TestAnswer -Verdict 'colder' -Change -1.8 -Bound 0.2 -Text 'test kitchen colder'); repeatability = $repeat },
        [ordered]@{ room = 'living room'; sensor = 'T2'; quantity = 'air'; answer = (New-TestAnswer -Verdict 'no change' -Change 0.05 -Bound 0.1 -Text 'test no change'); repeatability = $repeat },
        [ordered]@{ room = 'a room with a name long enough to need trimming'; sensor = 'T3'; quantity = 'air'; answer = (New-TestAnswer -Verdict 'unknown' -Change $null -Bound $null -Text '-- (test)'); repeatability = [ordered]@{ bound_c = $null; differences = 0; reason = 'too few quiet readings' } },
        [ordered]@{ room = 'outside, north side'; sensor = 'T6'; quantity = 'outside air'; answer = (New-TestAnswer -Verdict 'warmer' -Change 0.9 -Bound 0.4 -Text 'test outside warmer'); repeatability = $repeat }
    )
    $chip = New-HouseReading -Room 'laptop' -Sensor 'zone0' -Quantity 'chip' -Celsius 46 -UncertaintyReason 'accuracy not documented' -StepC 1.0 -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc ([DateTime]::UtcNow.AddSeconds(-5))
    return [ordered]@{
        app = 'since breakfast'; version = '9.9.9-test'; local_time = '2026-12-14 11:30:00'
        breakfast_time = '08:15'; breakfast_note = 'set by test'
        replay = [ordered]@{ line = $Script:ReplayLine; source = 'test'; cursor = '2016-01-12 11:30:00'; cursor_rule = 'test rule'; span = 'test span'; rooms = $rooms }
        here = [ordered]@{ readings = @($chip); note = 'test' }
        heat = [ordered]@{
            summaries = @([ordered]@{ room = 'kitchen'; tau_text = '37.6 h'; spread_text = '9.4 .. 62.9 h'; accepted_count = 8; rejected_count = 378 })
            ranking = @([ordered]@{ rank_text = '1'; room = 'kitchen'; tau_median_h = 37.6 })
            outside = 'T6 test'; span_text = 'test span'
        }
        ladder = [ordered]@{
            rungs = @([ordered]@{ name = 'absolute zero'; value_k = 0; uncertainty_k = 'exact'; provenance = 'exact'; kind = 'defined' },
                [ordered]@{ name = 'kitchen'; value_k = $null; uncertainty_k = $null; provenance = 'live'; kind = 'live' },
                [ordered]@{ name = 'water boiling'; value_k = 373.124; uncertainty_k = 0.001; provenance = 'measured'; kind = 'measured' })
            live_room = 'kitchen'; live_c = 20.0; live_at = '2016-01-12 11:30:00'; live_note = 'test'
        }
    }
}

function Get-TestVisibleWidth {
    <# Widest rendered row without ANSI escapes. #>
    param([string[]]$Rows)
    $widest = 0
    foreach ($row in $Rows) { $plainRow = Remove-TangoAnsi -Text $row; if ($plainRow.Length -gt $widest) { $widest = $plainRow.Length } }
    return $widest
}

# --- helpers -------------------------------------------------------------------------------

Test-Case 'ledger line fills the width exactly and wraps a long value under itself' {
    foreach ($width in @(60, 80, 100)) {
        $short = @(New-SinceBreakfastLedgerLine -Key 'kitchen' -Value 'short value' -Width $width)
        Assert-Equal 1 $short.Count 'one line'
        $text = (($short[0].spans | ForEach-Object { $_.text }) -join '')
        Assert-Equal $width $text.Length ('exact width ' + $width)
        $long = @(New-SinceBreakfastLedgerLine -Key 'key' -Value ('word ' * 40) -Width $width)
        Assert-True ($long.Count -gt 1) 'wrapped'
        foreach ($line in $long) {
            $lineText = $(if ($null -ne $line.spans -and @($line.spans).Count -gt 0) { (($line.spans | ForEach-Object { $_.text }) -join '') } else { [string]$line.text })
            Assert-True ($lineText.TrimEnd().Length -le $width) ('never wider than ' + $width)
        }
    }
}

Test-Case 'dither row: lowest is a dot, highest is full, missing is a space' {
    $row = Format-SinceBreakfastDitherRow -Values @(10.0, [double]::NaN, 20.0, 15.0)
    Assert-Equal 4 $row.Length
    Assert-Equal '.' ([string]$row[0])
    Assert-Equal ' ' ([string]$row[1])
    Assert-Equal ([string][char]0x2588) ([string]$row[2])
    Assert-Equal ([string][char]0x2592) ([string]$row[3]) 'middle level'
    $flat = Format-SinceBreakfastDitherRow -Values @(5.0, 5.0)
    Assert-Equal '..' $flat 'a flat day draws the lowest level, not a made-up spread'
}

Test-Case 'only a measured change gets the ember accent' {
    Assert-Equal 'ember' (Get-SinceBreakfastVerdictInk -Verdict 'colder')
    Assert-Equal 'ember' (Get-SinceBreakfastVerdictInk -Verdict 'warmer')
    Assert-Equal 'bone' (Get-SinceBreakfastVerdictInk -Verdict 'no change')
    Assert-Equal 'ash' (Get-SinceBreakfastVerdictInk -Verdict 'unknown')
}

# --- screens from a hand-built model ---------------------------------------------------------

Test-Case 'every screen renders within 100 and 80 columns, with the REPLAY line on every screen' {
    $model = New-TestModel
    $registry = @([ordered]@{ name = 'Test'; info = [ordered]@{ name = 'test source'; quantity = 'air'; label = 'M'; bound = $null; bound_source = 'not stated' }; available = $false; reason = 'test only' })
    foreach ($width in @(100, 80)) {
        $screens = @(
            (Build-SinceBreakfastHomeScreen -Model $model -Width $width),
            (Build-SinceBreakfastRoomsScreen -Model $model -Width $width),
            (Build-SinceBreakfastDayScreen -Model $model -Width $width),
            (Build-SinceBreakfastFloorScreen -Model $model -Width $width),
            (Build-SinceBreakfastKnowScreen -Model $model -Width $width),
            (Build-SinceBreakfastHeatScreen -Model $model -Width $width),
            (Build-SinceBreakfastLadderScreen -Model $model -Width $width),
            (Build-SinceBreakfastSensorsScreen -Model $model -Registry $registry -Width $width)
        )
        foreach ($screen in $screens) {
            $rows = @(Render-TangoScreen -Screen $screen -Width $width -Plain)
            Assert-True ((Get-TestVisibleWidth -Rows $rows) -le $width) ($screen.id + ' fits ' + $width)
            Assert-False (($rows -join "`n").Contains('!')) ($screen.id + ' has no exclamation mark')
            Assert-True (@($rows | Where-Object { $_ -eq $Script:ReplayLine }).Count -eq 1) ($screen.id + ' shows the REPLAY line')
        }
    }
}

Test-Case 'home leads with the kitchen answer and shows the live chip with its label and age' {
    $rows = @(Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model (New-TestModel)) -Width 100 -Plain)
    $joined = $rows -join "`n"
    Assert-Match $joined 'kitchen  test kitchen colder'
    Assert-Match $joined 'laptop chip \(zone0\)'
    Assert-Match $joined ' M \S '
    Assert-Match $joined 's ago'
    $kitchenIndex = [Array]::IndexOf($rows, ($rows | Where-Object { $_ -like 'kitchen  *' } | Select-Object -First 1))
    $otherIndex = [Array]::IndexOf($rows, ($rows | Where-Object { $_ -like '*other rooms since breakfast*' } | Select-Object -First 1))
    Assert-True ($kitchenIndex -ge 0 -and $kitchenIndex -lt $otherIndex) 'kitchen comes before the other rooms'
}

Test-Case 'home screen what you are looking at says this machine, not this laptop' {
    $rows = @(Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model (New-TestModel)) -Width 100 -Plain)
    $joined = $rows -join "`n"
    Assert-Match $joined 'what this machine measures now'
    Assert-NotMatch $joined 'this laptop' 'no hard-coded laptop'
}

Test-Case 'home screen prints -- (no live source read) once, under the LIVE line only' {
    $model = New-TestModel
    $model.here.readings = @()
    $rows = @(Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model $model) -Width 100 -Plain)
    $liveIndex = [Array]::IndexOf($rows, 'LIVE . this machine . measured here, today')
    $noLiveRows = @($rows | Where-Object { $_ -eq '-- (no live source read)' })
    Assert-Equal 1 $noLiveRows.Count 'printed once'
    $noLiveIndex = [Array]::IndexOf($rows, '-- (no live source read)')
    Assert-True ($liveIndex -ge 0 -and $noLiveIndex -gt $liveIndex) 'appears under the LIVE line'
}

Test-Case 'live ledger line shows HH:mm on same day, full date across midnight, and -- when timestamps are missing' {
    $nowUtc = [DateTime]::UtcNow
    $sameDay = New-TestModel
    $sameDay['live_room'] = [ordered]@{ line = 'LIVE . this machine . measured here, today'; ledger_rows = 12; ledger_first_local = '2026-12-14 08:00'; ledger_last_local = '2026-12-14 14:16'; sensors = @(); reason = '' }
    $sameText = (Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model $sameDay -NowUtc $nowUtc) -Width 100 -Plain) -join "`n"
    Assert-Match $sameText '12 measured rows, 2026-12-14 08:00 to 14:16 \(since-breakfast-service\)'

    $multiDay = New-TestModel
    $multiDay['live_room'] = [ordered]@{ line = 'LIVE . this machine . measured here, today'; ledger_rows = 40; ledger_first_local = '2026-12-13 22:00'; ledger_last_local = '2026-12-14 14:16'; sensors = @(); reason = '' }
    $multiText = (Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model $multiDay -NowUtc $nowUtc) -Width 100 -Plain) -join "`n"
    Assert-Match $multiText '40 measured rows, 2026-12-13 22:00 to 2026-12-14 14:16 \(since-breakfast-service\)'

    $missingEnd = New-TestModel
    $missingEnd['live_room'] = [ordered]@{ line = 'LIVE . this machine . measured here, today'; ledger_rows = 5; ledger_first_local = '2026-12-14 08:00'; ledger_last_local = $null; sensors = @(); reason = '' }
    $missingText = (Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model $missingEnd -NowUtc $nowUtc) -Width 100 -Plain) -join "`n"
    Assert-Match $missingText 'live ledger \.+ -- \(ledger row timestamps missing\)'
}

Test-Case 'live_room rows end with mid-dot C and do not repeat the room word when quantity starts with room' {
    $midDot = [string][char]0x00B7
    $model = New-TestModel
    $model['live_room'] = [ordered]@{
        line = 'LIVE . this machine . measured here, today'; ledger_rows = 10; ledger_first_local = '2026-12-14 08:00'; ledger_last_local = '2026-12-14 11:30'; reason = ''
        sensors = @(
            [ordered]@{ room = 'laptop'; sensor = '\_tz.tz00'; quantity = 'chip'; answer = [ordered]@{ verdict = '--'; text = '-- (no reading at or before 08:15)' } },
            [ordered]@{ room = 'outside'; sensor = 'sht45'; quantity = 'outside air'; answer = [ordered]@{ verdict = 'warmer'; text = '1.0 C warmer than at 08:10 +- 0.2 C' } }
        )
    }
    $rows = @(Render-TangoScreen -Screen (Build-SinceBreakfastHomeScreen -Model $model) -Width 100 -Plain)
    $joined = $rows -join "`n"
    Assert-Match $joined ('laptop chip since breakfast \(zone tz00\) \.+ -- \(no reading at or before 08:15\) ' + [regex]::Escape($midDot) + ' C')
    Assert-Match $joined ('outside air since breakfast \(sht45\) \.+ 1\.0 C warmer than at 08:10 \+- 0\.2 C ' + [regex]::Escape($midDot) + ' C')
    Assert-NotMatch $joined 'outside outside air' 'room word not duplicated'
}

Test-Case 'ladder prints the live rung as -- and never invents a bound' {
    $rows = @(Render-TangoScreen -Screen (Build-SinceBreakfastLadderScreen -Model (New-TestModel)) -Width 100 -Plain)
    $joined = $rows -join "`n"
    Assert-Match $joined 'kitchen, replay 11:30 .* -- \(accuracy not stated by source\)'
    Assert-Match $joined '0 K by definition'
    Assert-Match $joined '373\.124 K'
}

Test-Case 'floor plan says it is a schematic and shows each answer' {
    $rows = @(Render-TangoScreen -Screen (Build-SinceBreakfastFloorScreen -Model (New-TestModel)) -Width 100 -Plain)
    $joined = $rows -join "`n"
    Assert-Match $joined 'schematic'
    Assert-Match $joined '1\.8 .C colder'
    Assert-Match $joined 'no change >'
}

Test-Case 'logo drop is never shown under -Plain' {
    $result = Show-SinceBreakfastLogoDrop -Version 'x' -Plain
    Assert-False $result.shown
}

Test-Case 'screen source is 7-bit ASCII' {
    foreach ($fileName in @('SinceBreakfastScreens.ps1', 'since-breakfast.ps1')) {
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $chapterDir $fileName))
        foreach ($byteValue in $bytes) { if ($byteValue -gt 127) { throw ($fileName + ' has a non-ASCII byte') } }
    }
}

Test-Case 'HouseModel breakfast_note uses set by <breakfast_set_by> or falls back to set in config.json' {
    $nowLocal = [DateTime]'2026-12-14 13:00:00'
    $replayDay = [DateTime]'2016-01-12'
    $withSetBy = Build-HouseModel -Config ([ordered]@{ breakfast_local = '08:15'; breakfast_set_by = 'the user' }) -NowLocal $nowLocal -ReplayDay $replayDay -Version 'test'
    Assert-Equal 'set by the user' ([string]$withSetBy.breakfast_note)
    $withoutSetBy = Build-HouseModel -Config ([ordered]@{ breakfast_local = '08:15' }) -NowLocal $nowLocal -ReplayDay $replayDay -Version 'test'
    Assert-Equal 'set in config.json' ([string]$withoutSetBy.breakfast_note)
}

# --- the entry script, run as a child process ----------------------------------------------

Test-Case 'app -Plain -Screen all: eight screens, 100 columns, REPLAY shown, exit 0' {
    $run = Invoke-TestApp -Arguments @('-Plain', '-Screen', 'all', '-ReplayDay', '2016-01-12', '-ReplayTime', '13:00', '-Offline')
    Assert-Equal 0 $run.exit ('exit code; last lines: ' + (($run.lines | Select-Object -Last 3) -join ' / '))
    Assert-True ((Get-TestVisibleWidth -Rows $run.lines) -le 100) 'never wider than 100'
    $headers = @($run.lines | Where-Object { $_ -match ('^t' + [char]0x25B8 + ' ') })
    Assert-Equal 8 $headers.Count 'eight screen headers'
    Assert-Equal 8 @($run.lines | Where-Object { $_ -eq $Script:ReplayLine }).Count 'REPLAY line on every screen'
    $joined = $run.lines -join "`n"
    Assert-Match $joined 'kitchen  0\.4 .C warmer than at 08:10 . 0\.2 .C'
    Assert-Match $joined 'LIVE \. this machine \. measured here, today'
    Assert-Match $joined 'outside air \(weather\.gov\) \.+ -- \(not asked: -Offline\)'
    Assert-NotMatch $joined '\x1b\[' 'no ANSI under -Plain'
}

Test-Case 'app -Json: the model parses, carries the REPLAY line and the exit code' {
    $run = Invoke-TestApp -Arguments @('-Json', '-ReplayDay', '2016-01-12', '-ReplayTime', '13:00', '-Offline')
    Assert-Equal 0 $run.exit
    $model = ($run.lines -join "`n") | ConvertFrom-Json
    Assert-Equal $Script:ReplayLine ([string]$model.replay.line)
    Assert-Equal 10 @($model.replay.rooms).Count 'ten replay sensors'
    Assert-Equal 0 ([int]$model.exit_code)
    Assert-Equal 'kitchen' ([string]$model.replay.rooms[0].room)
}

Test-Case 'app -Plain -Screen home -Offline shows no age on weather.gov -- (not asked: -Offline)' {
    $midDot = [string][char]0x00B7
    $run = Invoke-TestApp -Arguments @('-Plain', '-Screen', 'home', '-ReplayDay', '2016-01-12', '-ReplayTime', '13:00', '-Offline')
    Assert-Equal 0 $run.exit
    $weatherLine = @($run.lines | Where-Object { $_ -match '^outside air \(weather\.gov\)' }) | Select-Object -First 1
    Assert-True ($null -ne $weatherLine) 'weather.gov line shown'
    Assert-Match $weatherLine ('-- \(not asked: -Offline\) ' + [regex]::Escape($midDot) + ' S$') 'ends with mid-dot S and no age'
}

Test-Case 'Get-SinceBreakfastExitCode warns on verdict -- (1 normal, 3 under -Strict)' {
    . $Script:AppScript
    $model = New-TestModel
    $model.replay.rooms[0].answer = New-TestAnswer -Verdict '--' -Change -1.0 -Bound 0.2 -Text '-- (test)'
    Assert-Equal 1 (Get-SinceBreakfastExitCode -Model $model) 'warn on verdict --'
    Assert-Equal 3 (Get-SinceBreakfastExitCode -Model $model -Strict) 'strict warn is 3'
}

Test-Case 'app usage errors exit 2 with why and try; -Version prints the version' {
    $badScreen = Invoke-TestApp -Arguments @('-Plain', '-Screen', 'nope')
    Assert-Equal 2 $badScreen.exit
    Assert-Match ($badScreen.lines -join "`n") 'why \.+ no screen named "nope"'
    Assert-Match ($badScreen.lines -join "`n") 'try \.+ -Screen home'
    $badDay = Invoke-TestApp -Arguments @('-Json', '-ReplayDay', '12/01/2016')
    Assert-Equal 2 $badDay.exit
    Assert-Equal 'usage' ([string](($badDay.lines -join "`n") | ConvertFrom-Json).error)
    $versionRun = Invoke-TestApp -Arguments @('-Version')
    Assert-Equal 0 $versionRun.exit
    $versionText = ([System.IO.File]::ReadAllText((Join-Path $chapterDir 'VERSION'))).Trim()
    Assert-Equal ('since breakfast ' + $versionText) ([string]$versionRun.lines[0])
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
