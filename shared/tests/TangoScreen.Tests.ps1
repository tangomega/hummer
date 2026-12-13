<#
Script: shared/tests/TangoScreen.Tests.ps1
What it does:
  Offline unit tests for shared/TangoScreen.ps1 covering the 100-column fixed layout,
  -Plain output and TangoLint compliance, key action mapping, scripted session
  navigation, async network-pending line resolution, and exclusive sub-view navigation.
Inputs:
  Synthetic in-memory Screen definitions and scripted key sequences.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  Screen widths in terminal columns; delays in milliseconds (ms).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7.
#>

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

Test-Case 'Fixed screen renders to exact text at width 100 in -Plain and passes TangoLint' {
    $plusMinusGlyph = $Script:TangoScreenGlyph.PlusMinus
    $demoScreen = New-TangoScreen `
        -Id 'demo' `
        -Title 'demo' `
        -LocalTime '2026-12-11T15:43:00-06:00' `
        -WhatYouAreLookingAt 'a fixed test surface' `
        -Lines @(
            (New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text 'reading is 1.2 s ' -Ink 'ember'),
                (New-TangoScreenSpan -Text "$plusMinusGlyph 0.1 s" -Ink 'plum-text'),
                (New-TangoScreenSpan -Text '  M' -Ink 'ash')
            )),
            (New-TangoScreenLine -Text 'second line' -Ink 'bone')
        ) `
        -Footer 'enter next   q done'

    $renderedLines = Render-TangoScreen -Screen $demoScreen -Width 100 -Plain
    $expectedHeader = 't' + [char]0x25B8 + ' demo' + (' ' * (100 - 7 - 25)) + '2026-12-11T15:43:00-06:00'
    Assert-Equal 8 $renderedLines.Count
    Assert-Equal $expectedHeader $renderedLines[0]
    Assert-Equal '' $renderedLines[1]
    Assert-Equal 'what you are looking at: a fixed test surface' $renderedLines[2]
    Assert-Equal '' $renderedLines[3]
    Assert-Equal "reading is 1.2 s $plusMinusGlyph 0.1 s  M" $renderedLines[4]
    Assert-Equal 'second line' $renderedLines[5]
    Assert-Equal '' $renderedLines[6]
    Assert-Equal 'enter next   q done' $renderedLines[7]

    $lintViolations = Test-TangoOutputLint -Lines $renderedLines -Width 100 -Plain
    Assert-Equal 0 $lintViolations.Count ($lintViolations -join '; ')
}

Test-Case 'Resolve-TangoScreenAction maps navigation, why, fix, and quit keys' {
    Assert-Equal 'next'    (Resolve-TangoScreenAction -Key 'enter')
    Assert-Equal 'next'    (Resolve-TangoScreenAction -Key 'right')
    Assert-Equal 'back'    (Resolve-TangoScreenAction -Key 'b')
    Assert-Equal 'back'    (Resolve-TangoScreenAction -Key 'left')
    Assert-Equal 'back'    (Resolve-TangoScreenAction -Key 'backspace')
    Assert-Equal 'quit'    (Resolve-TangoScreenAction -Key 'q')
    Assert-Equal 'quit'    (Resolve-TangoScreenAction -Key 'escape')
    Assert-Equal 'why'     (Resolve-TangoScreenAction -Key '?')
    Assert-Equal 'fix'     (Resolve-TangoScreenAction -Key 'f')
    Assert-Equal 'shorter' (Resolve-TangoScreenAction -Key 'down')
    Assert-Equal 'shorter' (Resolve-TangoScreenAction -Key '[')
    Assert-Equal 'longer'  (Resolve-TangoScreenAction -Key 'up')
    Assert-Equal 'longer'  (Resolve-TangoScreenAction -Key ']')
    Assert-Equal 'all'     (Resolve-TangoScreenAction -Key 'a')
    Assert-Equal 'none'    (Resolve-TangoScreenAction -Key 'z')
}

Test-Case 'Invoke-TangoScreenSession handles scripted enter, ?, b, f, b, q deterministically' {
    $homeScreen = New-TangoScreen -Id 'home' -Title 'home' -WhatYouAreLookingAt 'first screen' -Lines @((New-TangoScreenLine -Text 'home body')) -Footer 'enter next' -WhyItems @([ordered]@{ label = 'home'; reason = 'test'; source = 'unit'; provenance = 'M' })
    $knowScreen = New-TangoScreen -Id 'know' -Title 'know' -WhatYouAreLookingAt 'second screen' -Lines @((New-TangoScreenLine -Text 'know body')) -Footer 'b back' -WhyItems @([ordered]@{ label = 'know'; reason = 'chain'; source = 'unit'; provenance = 'S' })
    $fixScreen = New-TangoScreen -Id 'fix-it' -Title 'fix' -WhatYouAreLookingAt 'fix advice' -Lines @((New-TangoScreenLine -Text 'fix body')) -Footer 'b back'

    $emittedLines = New-Object System.Collections.Generic.List[string]
    $sessionResult = Invoke-TangoScreenSession `
        -Screens @($homeScreen, $knowScreen) `
        -FixScreen $fixScreen `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('enter', '?', 'b', 'f', 'b', 'q') `
        -OutWriter { param($lineText) $emittedLines.Add($lineText) }

    Assert-Equal 'home,know,know,home,fix-it,home' ($sessionResult.visited -join ',')
    Assert-Equal 'next,why,back,fix,back,quit' ($sessionResult.actions -join ',')
    $joinedOutput = $emittedLines.ToArray() -join "`n"
    Assert-Match $joinedOutput 'WHY'
    Assert-Match $joinedOutput 'chain'
    Assert-Match $joinedOutput 'fix body'
}

Test-Case 'Network-pending resolve line emits pending then resolved interactively and resolved-only in -Plain' {
    $resolveCount = 0
    $networkScreen = New-TangoScreen `
        -Id 'net' `
        -Title 'net' `
        -WhatYouAreLookingAt 'network line test' `
        -Lines @(
            (New-TangoScreenLine -PendingText 'asking time.nist.gov ...' -Resolve {
                $script:resolveCount++
                return (New-TangoScreenLine -Text 'answer arrived: 0.35 s slow' -Ink 'ember')
            })
        ) `
        -Footer 'q done'

    $plainLines = Render-TangoScreen -Screen $networkScreen -Width 100 -Plain
    $plainJoined = $plainLines -join "`n"
    Assert-NotMatch $plainJoined 'asking time\.nist\.gov'
    Assert-Match $plainJoined 'answer arrived: 0\.35 s slow'

    $interactiveOut = New-Object System.Collections.Generic.List[string]
    $null = Invoke-TangoScreenSession `
        -Screens @($networkScreen) `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('q') `
        -OutWriter { param($lineText) $interactiveOut.Add($lineText) }
    $interactiveJoined = $interactiveOut.ToArray() -join "`n"
    Assert-Match $interactiveJoined 'asking time\.nist\.gov \.\.\.'
    Assert-Match $interactiveJoined 'answer arrived: 0\.35 s slow'
}

Test-Case 'Sub-view navigation supports shorter/longer/all, runs transition callback, and ignores disabled keys' {
    $transitionCalls = New-Object System.Collections.Generic.List[string]
    $shorterView = New-TangoScreen -Id 'ladder-shorter' -Title 'shorter' -WhatYouAreLookingAt 'shorter view' -Lines @((New-TangoScreenLine -Text 'milli')) -Footer 'a all   b back' -AllowFix $false
    $longerView = New-TangoScreen -Id 'ladder-longer' -Title 'longer' -WhatYouAreLookingAt 'longer view' -Lines @((New-TangoScreenLine -Text 'universe')) -Footer 'a all   b back' -AllowFix $false
    $allView = New-TangoScreen -Id 'ladder-all' -Title 'all' -WhatYouAreLookingAt 'all of time' -Lines @((New-TangoScreenLine -Text '1 ys .. universe')) -Footer 'b back' -AllowFix $false
    $ladderHome = New-TangoScreen `
        -Id 'ladder-home' `
        -Title 'ladder' `
        -WhatYouAreLookingAt 'second only' `
        -Lines @((New-TangoScreenLine -Text 'second')) `
        -Footer 'down/[ shorter   up/] longer   a all   b back' `
        -SubViews ([ordered]@{ shorter = $shorterView; longer = $longerView; all = $allView }) `
        -OnTransition { param($directionName, $plainFlag, $noAnimFlag) $transitionCalls.Add($directionName) }.GetNewClosure() `
        -AllowFix $false
    $fixScreen = New-TangoScreen -Id 'fix-it' -Title 'fix' -WhatYouAreLookingAt 'fix' -Lines @((New-TangoScreenLine -Text 'fix body')) -Footer 'b back'

    $sessionResult = Invoke-TangoScreenSession `
        -Screens @($ladderHome) `
        -FixScreen $fixScreen `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('down', 'up', 'f', 'b', ']', 'a', 'b', 'q') `
        -OutWriter { param($lineText) }

    # Inside ladder-shorter, 'up' and 'f' are disabled so they do not transition or duplicate visited entries.
    Assert-Equal 'ladder-home,ladder-shorter,ladder-home,ladder-longer,ladder-all,ladder-home' ($sessionResult.visited -join ',')
    Assert-Equal 'shorter,longer' ($transitionCalls.ToArray() -join ',')
}

Test-Case 'Selectable ladder rungs open matching deep page on enter, step left/right in order, and b back' {
    $deepYocto = New-TangoScreen -Id 'deep-yocto' -Title 'yocto' -WhatYouAreLookingAt 'yocto deep' -Lines @((New-TangoScreenLine -Text 'yocto body')) -Footer 'b back' -AllowFix $false -RungId 'yocto'
    $deepMilli = New-TangoScreen -Id 'deep-milli' -Title 'milli' -WhatYouAreLookingAt 'milli deep' -Lines @((New-TangoScreenLine -Text 'milli body')) -Footer 'b back' -AllowFix $false -RungId 'milli'
    $deepSecond = New-TangoScreen -Id 'deep-second' -Title 'second' -WhatYouAreLookingAt 'second deep' -Lines @((New-TangoScreenLine -Text 'second body')) -Footer 'b back' -AllowFix $false -RungId 'second'
    $shorterView = New-TangoScreen -Id 'ladder-shorter' -Title 'shorter' -WhatYouAreLookingAt 'shorter view' -Lines @((New-TangoScreenLine -Text 'milli')) -Footer 'b back' -AllowFix $false -SelectableRungIds @('yocto', 'milli', 'second') -DefaultSelectedRungId 'second'
    $ladderHome = New-TangoScreen `
        -Id 'ladder-home' `
        -Title 'ladder' `
        -WhatYouAreLookingAt 'second only' `
        -Lines @((New-TangoScreenLine -Text 'second')) `
        -Footer 'enter deep   b back' `
        -SubViews ([ordered]@{ shorter = $shorterView }) `
        -DeepPages @($deepYocto, $deepMilli, $deepSecond) `
        -AllowFix $false

    $sessionResult = Invoke-TangoScreenSession `
        -Screens @($ladderHome) `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('enter', 'b', '[', 'up', 'enter', 'left', 'left', 'right', 'b', 'b', 'q') `
        -OutWriter { param($lineText) }

    # From ladder-home: enter -> deep-second -> b -> ladder-home -> [ -> ladder-shorter -> up (select milli) -> enter -> deep-milli -> left -> deep-yocto -> left (clamped) -> right -> deep-milli -> b -> ladder-shorter -> b -> ladder-home.
    Assert-Equal 'ladder-home,deep-second,ladder-home,ladder-shorter,ladder-shorter,deep-milli,deep-yocto,deep-milli,ladder-shorter,ladder-home' ($sessionResult.visited -join ',')
}

Test-Case 'session without OutWriter writes screen lines to the console, not the pipeline' {
    # the app runs "$null = Invoke-TangoScreenSession ...": lines sent down the pipeline
    # were swallowed and the window stayed blank. the default writer must bypass it.
    $sessionSource = [System.IO.File]::ReadAllText((Join-Path $sharedDir 'TangoScreen.ps1'))
    Assert-True ($sessionSource.Contains('[Console]::Out.WriteLine($Text)')) 'default line writer is not the console'
    Assert-True (-not $sessionSource.Contains('Write-Output $Text')) 'default line writer still uses the pipeline'
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
