<#
Script: 02-since-breakfast/tests/WarmthRungs.Tests.ps1
What it does:
  Offline checks of 02-since-breakfast/data/warmth-rungs.json (the ladder of warmth):
    - the file is valid JSON with a rungs list and a note
    - value_k ascends rung to rung (the live rung is skipped)
    - every non-live rung names a source and a url
    - modelled rungs say "modelled" in their text
    - exact rungs carry uncertainty "exact"; defined values are exact
    - a rung with no uncertainty states why
    - the file holds only 7-bit ASCII bytes
Inputs:
  02-since-breakfast/data/warmth-rungs.json. No network, no clock, no sensors.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, summary line, and exit code (0 pass, 3 fail).
Units:
  value_k and uncertainty_k in kelvin (K).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoDir = (Resolve-Path -LiteralPath (Join-Path $chapterDir '..')).Path
. (Join-Path (Join-Path $repoDir 'shared') 'TestHarness.ps1')

Reset-TestSuite

$jsonPath = Join-Path (Join-Path $chapterDir 'data') 'warmth-rungs.json'

function Read-WarmthRungs {
    <#
    What it does:
      Reads and parses the warmth rungs file.
    Inputs:
      None (uses the path of the data file).
    Outputs:
      Parsed object with note and rungs.
    Units:
      None.
    #>
    $jsonText = [System.IO.File]::ReadAllText($jsonPath, [System.Text.Encoding]::ASCII)
    return ($jsonText | ConvertFrom-Json)
}

function Test-WarmthHasProperty {
    <#
    What it does:
      True when an object has a named property (works for $null values too).
    Inputs:
      Item [object], Name [string].
    Outputs:
      [bool].
    Units:
      None.
    #>
    param($Item, [string]$Name)
    return ($null -ne $Item.PSObject.Properties[$Name])
}

function Test-WarmthIsLive {
    <#
    What it does:
      True for the live rung (provenance live).
    Inputs:
      Rung [object].
    Outputs:
      [bool].
    Units:
      None.
    #>
    param($Rung)
    return ($Rung.provenance -eq 'live')
}

Test-Case 'file is valid JSON with a note and at least 10 rungs' {
    $data = Read-WarmthRungs
    Assert-True (-not [string]::IsNullOrWhiteSpace([string]$data.note)) 'note is empty'
    Assert-True (@($data.rungs).Count -ge 10) "expected at least 10 rungs, got $(@($data.rungs).Count)"
    foreach ($rung in @($data.rungs)) {
        foreach ($field in @('id', 'name', 'value_k', 'uncertainty_k', 'provenance', 'kind', 'what_it_is', 'why_here', 'source', 'url', 'year')) {
            Assert-True (Test-WarmthHasProperty $rung $field) "rung $($rung.id) lacks field $field"
        }
    }
}

Test-Case 'rung ids are unique and exactly one rung is live' {
    $rungs = @((Read-WarmthRungs).rungs)
    $ids = @($rungs | ForEach-Object { [string]$_.id })
    $unique = @($ids | Sort-Object -Unique)
    Assert-Equal $ids.Count $unique.Count 'duplicate rung ids'
    $liveCount = @($rungs | Where-Object { Test-WarmthIsLive $_ }).Count
    Assert-Equal 1 $liveCount 'expected exactly one live rung'
}

Test-Case 'value_k ascends from rung to rung (live rung skipped)' {
    $rungs = @((Read-WarmthRungs).rungs)
    $previous = $null
    $previousId = ''
    foreach ($rung in $rungs) {
        if (Test-WarmthIsLive $rung) {
            Assert-True ($null -eq $rung.value_k) "live rung $($rung.id) must have value_k null"
            continue
        }
        $current = [double]$rung.value_k
        if ($null -ne $previous) {
            Assert-True ($current -gt $previous) "$($rung.id) ($current K) is not above $previousId ($previous K)"
        }
        $previous = $current
        $previousId = [string]$rung.id
    }
}

Test-Case 'every non-live rung has a source and an https url, and a year' {
    foreach ($rung in @((Read-WarmthRungs).rungs)) {
        if (Test-WarmthIsLive $rung) { continue }
        Assert-True (-not [string]::IsNullOrWhiteSpace([string]$rung.source)) "rung $($rung.id) has no source"
        Assert-True ([string]$rung.url -match '^https://') "rung $($rung.id) url is not https: $($rung.url)"
        Assert-True ($null -ne $rung.year) "rung $($rung.id) has no year"
    }
}

Test-Case 'modelled rungs say modelled; measured rungs are not marked modelled' {
    $modelledCount = 0
    foreach ($rung in @((Read-WarmthRungs).rungs)) {
        if ($rung.kind -eq 'modelled') {
            $modelledCount++
            Assert-True ([string]$rung.what_it_is -match 'modelled, not measured') "rung $($rung.id) what_it_is must say modelled, not measured"
            Assert-True ([string]$rung.uncertainty_note -match 'modelled') "rung $($rung.id) uncertainty_note must say modelled"
        }
        else {
            Assert-True ([string]$rung.what_it_is -notmatch 'modelled, not measured') "rung $($rung.id) is not modelled but says so"
        }
    }
    Assert-True ($modelledCount -ge 1) 'expected at least one modelled rung (the sun core)'
}

Test-Case 'exact rungs carry uncertainty exact; defined kind and exact provenance agree' {
    foreach ($rung in @((Read-WarmthRungs).rungs)) {
        if ($rung.provenance -eq 'exact') {
            Assert-Equal 'exact' $rung.uncertainty_k "rung $($rung.id) is exact but uncertainty_k is not the word exact"
            Assert-Equal 'defined' $rung.kind "rung $($rung.id) is exact but kind is not defined"
        }
        if ($rung.kind -eq 'defined') {
            Assert-Equal 'exact' $rung.provenance "rung $($rung.id) is defined but provenance is not exact"
        }
        if (([string]$rung.uncertainty_k) -eq 'exact') {
            Assert-Equal 'exact' $rung.provenance "rung $($rung.id) says exact but provenance differs"
        }
    }
    $ids = @((Read-WarmthRungs).rungs | Where-Object { $_.provenance -eq 'exact' } | ForEach-Object { [string]$_.id })
    foreach ($needed in @('absolute-zero', 'water-freezes', 'sun-photosphere')) {
        Assert-True ($ids -contains $needed) "expected $needed to be exact"
    }
}

Test-Case 'uncertainty is a positive number, the word exact, or null with a stated reason' {
    foreach ($rung in @((Read-WarmthRungs).rungs)) {
        if (Test-WarmthIsLive $rung) {
            Assert-True ($null -eq $rung.uncertainty_k) "live rung $($rung.id) must have uncertainty_k null"
            continue
        }
        $unc = $rung.uncertainty_k
        if ($null -eq $unc) {
            Assert-True (-not [string]::IsNullOrWhiteSpace([string]$rung.uncertainty_note)) "rung $($rung.id) has no uncertainty and no uncertainty_note"
        }
        elseif ($unc -is [string]) {
            Assert-Equal 'exact' $unc "rung $($rung.id) uncertainty_k string must be exact"
        }
        else {
            Assert-True ([double]$unc -gt 0) "rung $($rung.id) uncertainty_k must be above zero"
        }
    }
}

Test-Case 'the file holds only 7-bit ASCII bytes' {
    $bytes = [System.IO.File]::ReadAllBytes($jsonPath)
    $bad = 0
    foreach ($byteValue in $bytes) {
        if ($byteValue -gt 127) { $bad++ }
    }
    Assert-Equal 0 $bad "found $bad non-ASCII bytes"
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
