# shared/tests/TangoScreen.Tests.ps1
# Offline unit tests for shared/TangoScreen.ps1 (100-column engine, -Plain, scripted keys, resolve lines).
# Strictly 7-bit ASCII; compatible with Windows PowerShell 5.1 and PowerShell 7.

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TangoScreen.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

Test-Case 'Fixed screen renders to exact text at width 100 in -Plain and passes TangoLint' {
    $pm = $Script:TangoScreenGlyph.PlusMinus
    $scr = New-TangoScreen `
        -Id 'demo' `
        -Title 'demo' `
        -LocalTime '2026-12-11T15:43:00-06:00' `
        -WhatYouAreLookingAt 'a fixed test surface' `
        -Lines @(
            (New-TangoScreenLine -Spans @(
                (New-TangoScreenSpan -Text 'reading is 1.2 s ' -Ink 'ember'),
                (New-TangoScreenSpan -Text "$pm 0.1 s" -Ink 'plum-text'),
                (New-TangoScreenSpan -Text '  M' -Ink 'ash')
            )),
            (New-TangoScreenLine -Text 'second line' -Ink 'bone')
        ) `
        -Footer 'enter next   q done'

    $lines = Render-TangoScreen -Screen $scr -Width 100 -Plain
    $expectedHeader = 't' + [char]0x25B8 + ' demo' + (' ' * (100 - 7 - 25)) + '2026-12-11T15:43:00-06:00'
    Assert-Equal 8 $lines.Count
    Assert-Equal $expectedHeader $lines[0]
    Assert-Equal '' $lines[1]
    Assert-Equal 'what you are looking at: a fixed test surface' $lines[2]
    Assert-Equal '' $lines[3]
    Assert-Equal "reading is 1.2 s $pm 0.1 s  M" $lines[4]
    Assert-Equal 'second line' $lines[5]
    Assert-Equal '' $lines[6]
    Assert-Equal 'enter next   q done' $lines[7]

    $lint = Test-TangoOutputLint -Lines $lines -Width 100 -Plain
    Assert-Equal 0 $lint.Count ($lint -join '; ')
}

Test-Case 'Resolve-TangoScreenAction maps navigation, why, fix, and quit keys' {
    Assert-Equal 'next' (Resolve-TangoScreenAction -Key 'enter')
    Assert-Equal 'next' (Resolve-TangoScreenAction -Key 'right')
    Assert-Equal 'back' (Resolve-TangoScreenAction -Key 'b')
    Assert-Equal 'back' (Resolve-TangoScreenAction -Key 'left')
    Assert-Equal 'back' (Resolve-TangoScreenAction -Key 'backspace')
    Assert-Equal 'quit' (Resolve-TangoScreenAction -Key 'q')
    Assert-Equal 'quit' (Resolve-TangoScreenAction -Key 'escape')
    Assert-Equal 'why'  (Resolve-TangoScreenAction -Key '?')
    Assert-Equal 'fix'  (Resolve-TangoScreenAction -Key 'f')
    Assert-Equal 'none' (Resolve-TangoScreenAction -Key 'z')
}

Test-Case 'Invoke-TangoScreenSession handles scripted enter, ?, b, f, b, q deterministically' {
    $s1 = New-TangoScreen -Id 'home' -Title 'home' -WhatYouAreLookingAt 'first screen' -Lines @((New-TangoScreenLine -Text 'home body')) -Footer 'enter next' -WhyItems @([ordered]@{ label = 'home'; reason = 'test'; source = 'unit'; provenance = 'M' })
    $s2 = New-TangoScreen -Id 'know' -Title 'know' -WhatYouAreLookingAt 'second screen' -Lines @((New-TangoScreenLine -Text 'know body')) -Footer 'b back' -WhyItems @([ordered]@{ label = 'know'; reason = 'chain'; source = 'unit'; provenance = 'S' })
    $sFix = New-TangoScreen -Id 'fix-it' -Title 'fix' -WhatYouAreLookingAt 'fix advice' -Lines @((New-TangoScreenLine -Text 'fix body')) -Footer 'b back'

    $emitted = New-Object System.Collections.Generic.List[string]
    $res = Invoke-TangoScreenSession `
        -Screens @($s1, $s2) `
        -FixScreen $sFix `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('enter', '?', 'b', 'f', 'b', 'q') `
        -OutWriter { param($t) $emitted.Add($t) }

    Assert-Equal 'home,know,know,home,fix-it,home' ($res.visited -join ',')
    Assert-Equal 'next,why,back,fix,back,quit' ($res.actions -join ',')
    $joined = $emitted.ToArray() -join "`n"
    Assert-Match $joined 'WHY'
    Assert-Match $joined 'chain'
    Assert-Match $joined 'fix body'
}

Test-Case 'Network-pending resolve line emits pending then resolved interactively and resolved-only in -Plain' {
    $calls = 0
    $scr = New-TangoScreen `
        -Id 'net' `
        -Title 'net' `
        -WhatYouAreLookingAt 'network line test' `
        -Lines @(
            (New-TangoScreenLine -PendingText 'asking time.nist.gov ...' -Resolve {
                $script:calls++
                return (New-TangoScreenLine -Text 'answer arrived: 0.35 s slow' -Ink 'ember')
            })
        ) `
        -Footer 'q done'

    $plainLines = Render-TangoScreen -Screen $scr -Width 100 -Plain
    $plainJoined = $plainLines -join "`n"
    Assert-NotMatch $plainJoined 'asking time\.nist\.gov'
    Assert-Match $plainJoined 'answer arrived: 0\.35 s slow'

    $interOut = New-Object System.Collections.Generic.List[string]
    $null = Invoke-TangoScreenSession `
        -Screens @($scr) `
        -Width 100 `
        -PaceMs 0 `
        -NoAnim `
        -ScriptedKeys @('q') `
        -OutWriter { param($t) $interOut.Add($t) }
    $interJoined = $interOut.ToArray() -join "`n"
    Assert-Match $interJoined 'asking time\.nist\.gov \.\.\.'
    Assert-Match $interJoined 'answer arrived: 0\.35 s slow'
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
