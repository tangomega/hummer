# shared/tests/TangoShell.Tests.ps1
# Offline unit tests for shared/TangoShell.ps1 and shared/TangoLint.ps1.
# Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$sharedDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')

Reset-TestSuite

Test-Case 'width clamping and non-overflow across 40, 60, 80, 120' {
    Assert-Equal 24 (Get-TangoWidth -Width 10)
    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:00:00Z', [DateTimeKind]::Utc)
    $r = New-TangoReading -Key 'configured ntp server' -Value 'time.windows.com (Client, SpecialInterval)' -Provenance 'S' -Source 'registry' -ObservedAtUtc $now -ValiditySeconds 60
    $chk = New-TangoCheck -Key 'w32time service status' -Status 'OK' -Detail 'running automatic startup' -Provenance 'M' -Source 'service'
    $sec = New-TangoSection -Id 'w32' -Label 'W32TIME' -Readings @($r) -Rows @(
        [ordered]@{ key = 'hop 1'; value = '168.61.215.74 s3 rtt 24 ms offset +12 +-12 ms' }
    )
    $rep = New-TangoReport -Instrument '01-fraction-clock' -Sections @($sec) -Checks @($chk) -GeneratedAtUtc $now

    foreach ($w in @(40, 60, 80, 120)) {
        $plainLines = Render-TangoReport -Report $rep -Width $w -Plain -NowUtc $now
        $lintPlain = Test-TangoOutputLint -Lines $plainLines -Width $w -Plain -Report $rep
        Assert-Equal 0 $lintPlain.Count ("plain lint at width $w : " + ($lintPlain -join '; '))

        $colorLines = Render-TangoReport -Report $rep -Width $w -NowUtc $now
        $lintColor = Test-TangoOutputLint -Lines $colorLines -Width $w -Report $rep
        Assert-Equal 0 $lintColor.Count ("color lint at width $w : " + ($lintColor -join '; '))
    }
}

Test-Case 'heat thresholds hot, warm, held, session, and unknown' {
    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:00:00Z', [DateTimeKind]::Utc)

    $hot = New-TangoReading -Key 'a' -Value 1 -Provenance 'M' -Source 'test' -ObservedAtUtc ($now.AddSeconds(-2)) -ValiditySeconds 10
    $hHot = Get-TangoHeat -Reading $hot -NowUtc $now
    Assert-Equal 'hot' $hHot.state
    Assert-Equal 'ember' $hHot.ink

    # Exact v/4 boundary (2.5 s for v=10) transitions to warm
    $boundaryWarm = New-TangoReading -Key 'b' -Value 1 -Provenance 'M' -Source 'test' -ObservedAtUtc ($now.AddMilliseconds(-2500)) -ValiditySeconds 10
    $hWarm = Get-TangoHeat -Reading $boundaryWarm -NowUtc $now
    Assert-Equal 'warm' $hWarm.state
    Assert-Equal 'bone' $hWarm.ink

    # Exact v boundary (10 s for v=10) transitions to held
    $boundaryHeld = New-TangoReading -Key 'c' -Value 1 -Provenance 'M' -Source 'test' -ObservedAtUtc ($now.AddSeconds(-10)) -ValiditySeconds 10
    $hHeld = Get-TangoHeat -Reading $boundaryHeld -NowUtc $now
    Assert-Equal 'held' $hHeld.state
    Assert-Equal 'plum-text' $hHeld.ink

    $session = New-TangoReading -Key 'd' -Value 'CST' -Provenance 'S' -Source 'tz' -ObservedAtUtc ($now.AddHours(-2))
    Assert-Equal 'warm' (Get-TangoHeat -Reading $session -NowUtc $now).state

    $unk = New-TangoReading -Key 'e' -Value $null -Provenance 'S' -Source 'w32time' -Reason 'unspecified'
    $hUnk = Get-TangoHeat -Reading $unk -NowUtc $now
    Assert-Equal 'unknown' $hUnk.state
    Assert-Equal 'ash' $hUnk.ink
}

Test-Case 'precision formatting matches measured uncertainty and renders null as --' {
    Assert-Equal '4' (Format-TangoPrecisionValue -Value 4.1827 -Uncertainty 12.4)
    Assert-Equal '0.42' (Format-TangoPrecisionValue -Value 0.4219 -Uncertainty 0.05)
    Assert-Equal '15.625' (Format-TangoPrecisionValue -Value 15.625 -Uncertainty 0.001)
    Assert-Equal '--' (Format-TangoPrecisionValue -Value $null -Uncertainty 1)
    Assert-Equal '--' (Format-TangoPrecisionValue -Value 12.34)
}

Test-Case 'reading and error validation rejects missing inputs/reason and degrades decimals without uncertainty' {
    Assert-Throws { New-TangoReading -Key 'x' -Value 10 -Provenance 'C' -Source 'calc' } 'Inputs'
    Assert-Throws { New-TangoReading -Key 'y' -Value $null -Provenance 'M' -Source 'probe' } 'Reason'
    Assert-Throws { New-TangoError -Word 'invented' -Why 'bad' -Try 'fix' } 'closed tangoSHELL'

    $degraded = New-TangoReading -Key 'drift' -Value 12.34 -Provenance 'M' -Source 'probe'
    Assert-Equal $null $degraded.value
    Assert-Equal 'no uncertainty' $degraded.reason
    $rendered = Format-TangoReadingText -Reading $degraded
    Assert-Match $rendered.text '^-- \(no uncertainty\)'

    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:00:00Z', [DateTimeKind]::Utc)
    $unkUnc = New-TangoReading -Key 'utc now' -Value '2026-12-11T18:00:00Z' -Uncertainty '--' -Provenance 'M' -Source 'clock' -ObservedAtUtc $now -Note 'no recent sync'
    $unkText = (Format-TangoReadingText -Reading $unkUnc -NowUtc $now).text
    Assert-Match $unkText ([regex]::Escape("2026-12-11T18:00:00Z $([char]0x00B1) --"))
}

Test-Case 'precision lint catches decimal reading with no +- uncertainty' {
    $badReport = [ordered]@{
        sections = @(
            [ordered]@{
                readings = @(
                    [ordered]@{
                        key           = 'drift'
                        value         = 12.34
                        uncertainty   = $null
                        provenance    = 'M'
                        source        = 'probe'
                        inputs        = @()
                        observedAtUtc = '2026-12-11T18:00:00.000Z'
                        reason        = ''
                    }
                )
            }
        )
        errors = @()
    }
    $issuesMem = Test-TangoOutputLint -Lines @() -Width 60 -Report $badReport
    Assert-Match ($issuesMem -join "`n") 'precision:'

    $roundTripped = ConvertFrom-Json (ConvertTo-Json -InputObject $badReport -Depth 6)
    $issuesJson = Test-TangoOutputLint -Lines @() -Width 60 -Report $roundTripped
    Assert-Match ($issuesJson -join "`n") 'precision:'
}

Test-Case '-Plain and NO_COLOR=1 emit zero ANSI escapes' {
    $prev = $env:NO_COLOR
    try {
        $env:NO_COLOR = ''
        $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:00:00Z', [DateTimeKind]::Utc)
        $r = New-TangoReading -Key 'offset' -Value 5 -Unit 'ms' -Uncertainty 2 -Provenance 'C' -Inputs @('T1','T2','T3','T4') -Source 'sntp' -ObservedAtUtc $now -ValiditySeconds 10
        $rep = New-TangoReport -Instrument '01-fraction-clock' -Sections @(New-TangoSection -Id 's' -Label 'TEST' -Readings @($r)) -GeneratedAtUtc $now

        $plain = Render-TangoReport -Report $rep -Width 60 -Plain -NowUtc $now
        Assert-Equal 0 (Test-TangoOutputLint -Lines $plain -Width 60 -Plain -Report $rep).Count

        $env:NO_COLOR = '1'
        $noColor = Render-TangoReport -Report $rep -Width 60 -NowUtc $now
        Assert-Equal 0 (Test-TangoOutputLint -Lines $noColor -Width 60 -Report $rep).Count
    } finally {
        $env:NO_COLOR = $prev
    }
}

Test-Case 'JSON projection round-trips sections, rows, checks, and exitRule' {
    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:00:00Z', [DateTimeKind]::Utc)
    $r = New-TangoReading -Key 'offset' -Value 12 -Unit 'ms' -Uncertainty 4 -Provenance 'C' -Inputs @('T1','T2','T3','T4') -Source 'sntp' -ObservedAtUtc $now -ValiditySeconds 10
    $chk = New-TangoCheck -Key 'work login' -Status 'OK' -Detail 'margin 299 s' -Provenance 'C' -Source 'sntp' -ObservedAtUtc $now
    $sec = New-TangoSection -Id 'chain' -Label 'SNTP CHAIN' -Readings @($r) -Rows @([ordered]@{ key = 'hop 1'; value = 'gps s1' })
    $rep = New-TangoReport -Instrument '01-fraction-clock' -Sections @($sec) -Checks @($chk) -GeneratedAtUtc $now

    $jsonOut = Write-TangoOutput -Report $rep -Json
    $obj = ConvertFrom-Json ($jsonOut -join "`n")
    Assert-Equal '01-fraction-clock' $obj.instrument
    Assert-Equal 'hummer-warn-1' $obj.exitRule
    Assert-Equal 0 $obj.exitCode
    Assert-Equal 1 @($obj.sections).Count
    Assert-Equal 'gps s1' $obj.sections[0].rows[0].value
    Assert-Equal 'OK' $obj.checks[0].status
}

Test-Case 'Invoke-TangoMain maps ok/warn/strict/fail/usage to 0/1/3/3/2' {
    $okChk = New-TangoCheck -Key 'a' -Status 'OK' -Detail 'ok' -Provenance 'M' -Source 't'
    $warnChk = New-TangoCheck -Key 'b' -Status 'WARN' -Detail 'warn' -Provenance 'M' -Source 't'
    $failChk = New-TangoCheck -Key 'c' -Status 'FAIL' -Detail 'fail' -Provenance 'M' -Source 't'

    $code = -1
    $null = Invoke-TangoMain -Instrument 'test' -Plain -Width 60 -ExitCode ([ref]$code) -Body { New-TangoReport -Instrument 'test' -Checks @($okChk) }
    Assert-Equal 0 $code

    $null = Invoke-TangoMain -Instrument 'test' -Plain -Width 60 -ExitCode ([ref]$code) -Body { New-TangoReport -Instrument 'test' -Checks @($warnChk) }
    Assert-Equal 1 $code

    $null = Invoke-TangoMain -Instrument 'test' -Plain -Width 60 -ExitCode ([ref]$code) -Body { New-TangoReport -Instrument 'test' -Checks @($warnChk) -Strict }
    Assert-Equal 3 $code

    $null = Invoke-TangoMain -Instrument 'test' -Plain -Width 60 -ExitCode ([ref]$code) -Body { New-TangoReport -Instrument 'test' -Checks @($failChk) }
    Assert-Equal 3 $code

    $outUsage = Invoke-TangoMain -Instrument 'test' -Plain -Width 60 -ExitCode ([ref]$code) -Body { throw (New-TangoUsageException -Why 'bad arg') }
    Assert-Equal 2 $code
    Assert-Match ($outUsage -join "`n") 'exit 2'
}

Test-Case 'Invoke-TangoMain traps crash as exit 4 with stated bend (plain and JSON)' {
    $code = -1
    $outPlain = Invoke-TangoMain -Instrument 'test' -Plain -Width 60 -ExitCode ([ref]$code) -Body { throw 'disk vanished' }
    Assert-Equal 4 $code
    $joined = $outPlain -join "`n"
    Assert-Match $joined 'exit 4 .* crashed'
    Assert-Match $joined 'why \.+ disk vanished'

    $outJson = Invoke-TangoMain -Instrument 'test' -Json -ExitCode ([ref]$code) -Body { throw 'disk vanished' }
    Assert-Equal 4 $code
    $parsed = ConvertFrom-Json ($outJson -join "`n")
    Assert-Equal 4 $parsed.exitCode
    Assert-True $parsed.crashed
    Assert-Equal 'disk vanished' $parsed.why
}

Test-Case 'Test-TangoIsWindows matches host OS' {
    $expected = if ($PSVersionTable.PSEdition -eq 'Core') { [bool]$IsWindows } else { $true }
    Assert-Equal $expected (Test-TangoIsWindows)
}

Test-Case 'Test-TangoOutputLint catches overflow, full-box, hype, apology, hue, fake, and stale' {
    $esc = [char]27
    $badLines = @(
        'this line is definitely much wider than thirty columns',
        (([string][char]0x250C) + ([string][char]0x2500) + ([string][char]0x2510)),
        'hello!',
        'sorry, something broke',
        "${esc}[38;2;208;98;63mcolored${esc}[0m"
    )
    $badReport = [ordered]@{
        sections = @(
            [ordered]@{
                readings = @(
                    [ordered]@{ key = 'k1'; value = 1; provenance = 'X'; source = ''; inputs = @(); observedAtUtc = ''; reason = '' },
                    [ordered]@{ key = 'k2'; value = $null; provenance = 'M'; source = 's'; inputs = @(); observedAtUtc = ''; reason = '' }
                )
            }
        )
        errors = @(
            [ordered]@{ word = 'bogus'; why = ''; try = '' }
        )
    }
    $issues = Test-TangoOutputLint -Lines $badLines -Width 30 -Plain -Report $badReport
    $joined = $issues -join "`n"
    Assert-Match $joined 'overflow:'
    Assert-Match $joined 'full-box:'
    Assert-Match $joined 'hype:'
    Assert-Match $joined 'apology:'
    Assert-Match $joined 'hue:'
    Assert-Match $joined 'fake:'
    Assert-Match $joined 'stale:'
    Assert-Match $joined 'usage:'
}

Test-Case 'Test-TangoSourceAscii passes shared/ and catches non-ASCII bytes' {
    $clean = Test-TangoSourceAscii -Path @($sharedDir)
    Assert-Equal 0 $clean.Count ("unexpected source lint issues: " + ($clean -join '; '))

    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-lint-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    try {
        [System.IO.File]::WriteAllBytes($tmp, [byte[]]@(35, 32, 0xE2, 0x96, 0xB8, 10))
        $found = Test-TangoSourceAscii -Path @($tmp)
        Assert-True ($found.Count -ge 1) 'expected non-ascii violation'
        Assert-Match ($found -join "`n") 'non-ascii:'
    } finally {
        if (Test-Path -LiteralPath $tmp) {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        }
    }
}

Test-Case 'Test-TangoSourceAscii reserved-name rule catches params and assignments to PS7 automatic variables' {
    $badTmp = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-res-bad-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    $okTmp = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-res-ok-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    try {
        $badCode = @'
function Invoke-Bad {
    param([bool]$IsWindows)
    $IsLinux = $true
    [bool]$IsMacOS = $false
    $IsCoreCLR = $true
}
'@
        [System.IO.File]::WriteAllText($badTmp, $badCode, $utf8)
        $badOut = Test-TangoSourceAscii -Path @($badTmp)
        Assert-Equal 4 $badOut.Count ("expected 4 reserved-name violations, got: " + ($badOut -join '; '))
        $badJoined = $badOut -join "`n"
        Assert-Match $badJoined 'reserved-name:.*IsWindows'
        Assert-Match $badJoined 'reserved-name:.*IsLinux'
        Assert-Match $badJoined 'reserved-name:.*IsMacOS'
        Assert-Match $badJoined 'reserved-name:.*IsCoreCLR'

        $okCode = @'
function Test-ReadOnlyUse {
    param([bool]$OnWindows)
    if ($IsWindows -or $IsLinux -or $IsMacOS -or $IsCoreCLR) {
        return $OnWindows
    }
    return $false
}
'@
        [System.IO.File]::WriteAllText($okTmp, $okCode, $utf8)
        $okOut = Test-TangoSourceAscii -Path @($okTmp)
        Assert-Equal 0 $okOut.Count ("reading automatic variables should not fail: " + ($okOut -join '; '))
    } finally {
        foreach ($p in @($badTmp, $okTmp)) {
            if (Test-Path -LiteralPath $p) {
                Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
            }
        }
    }
}

Test-Case 'Format-TangoLedgerLine wraps single-chunk overflowing values without truncating to 1 char' {
    $val = '38.1282 ' + ([string][char]0x00B1) + '0.0002 ms ' + ([string][char]0x00B7) + ' M ' + ([string][char]0x00B7) + ' 0 s ago'
    $lines = @(Format-TangoLedgerLine -Key 'round-trip delay' -Value $val -Width 48)
    Assert-Equal 2 $lines.Count
    Assert-Match $lines[0] '^round-trip delay \.{10,}$'
    Assert-Equal ('  ' + $val) $lines[1]
}

Test-Case 'Format-TangoReadingText keeps mid-dot separator before provenance on null readings' {
    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T19:00:00Z', [DateTimeKind]::Utc)
    $r = New-TangoReading -Key 'chain stop' -Value $null -Provenance 'S' -Source 'sntp' -ObservedAtUtc $now -Reason 'timeout'
    $txt = (Format-TangoReadingText -Reading $r -NowUtc $now).text
    $expected = '-- (timeout) ' + ([string][char]0x00B7) + ' S'
    Assert-Equal $expected $txt
}

$rc = 0
Test-Case 'Format-TangoBound rounds a bound up at its own decimals, never down' {
    Assert-Equal '0.2' (Format-TangoBound -Bound 0.1033)
    Assert-Equal '0.1' (Format-TangoBound -Bound 0.1)
    Assert-Equal '0.04' (Format-TangoBound -Bound 0.031)
    Assert-Equal '2' (Format-TangoBound -Bound 1.2)
    Assert-Equal '--' (Format-TangoBound -Bound $null)
    Assert-True ($null -eq (Get-TangoBoundRoundedUp -Bound 0)) 'zero is not a bound'
}
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
