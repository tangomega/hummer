<#
Script: 02-since-breakfast/tests/SideBySide.Tests.ps1
What it does:
  Offline tests for SideBySide.ps1: a device with a known offset and known worst error next to a
  reference with a stated bound gives back that offset and a bound of worst error + reference
  bound; too few pairs, too small a span, or no reference bound give no bound and a reason;
  readings outside the run's span keep '--' for their bound.
Inputs:
  Hand-built readings (deterministic, no randomness), no sensor or network.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and exit code (0 pass, 3 fail).
Units:
  Degrees Celsius; minutes.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$chapterDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$sharedDir = Join-Path (Join-Path $chapterDir '..') 'shared'
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $chapterDir 'HouseReading.ps1')
. (Join-Path $chapterDir 'SideBySide.ps1')

Reset-TestSuite

$Script:StartUtc = [DateTime]::SpecifyKind([DateTime]'2026-12-14T00:00:00', [System.DateTimeKind]::Utc)

function New-TestRun {
    <#
    Reference ramps from 18 C by 0.05 C every 10 minutes; the device reads reference + Offset +
    a repeating error pattern whose worst absolute value is WorstC. Device readings come 2 minutes
    after the reference's.
    #>
    param([int]$Count = 60, [double]$Offset = 1.5, [double]$WorstC = 0.2, [double]$StepC = 0.05)
    # Parentheses matter: the comma binds tighter than *, so a bare "0.5 * $WorstC" would multiply the array.
    $pattern = @(0.0, $WorstC, 0.0, (-1 * $WorstC), (0.5 * $WorstC))
    $deviceList = New-Object System.Collections.Generic.List[object]
    $referenceList = New-Object System.Collections.Generic.List[object]
    for ($index = 0; $index -lt $Count; $index++) {
        $referenceC = 18.0 + $StepC * $index
        $referenceList.Add((New-HouseReading -Room 'kitchen' -Sensor 'sht45' -Quantity 'air' -Celsius $referenceC -UncertaintyC 0.3 -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc $Script:StartUtc.AddMinutes(10 * $index)))
        $deviceList.Add((New-HouseReading -Room 'spare laptop' -Sensor 'zone0' -Quantity 'chip' -Celsius ($referenceC + $Offset + $pattern[$index % 5]) -UncertaintyReason 'accuracy not documented' -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc $Script:StartUtc.AddMinutes(10 * $index + 2)))
    }
    return [ordered]@{ device = $deviceList.ToArray(); reference = $referenceList.ToArray() }
}

Test-Case 'recovers the offset and gives worst error plus the reference bound' {
    $run = New-TestRun
    $result = Measure-SideBySide -Device $run.device -Reference $run.reference -ReferenceBoundC 0.3
    Assert-Equal 60 $result.pairs
    Assert-True ([Math]::Abs($result.offset_c - 1.5) -lt 1e-9) ('offset ' + $result.offset_c)
    Assert-True ([Math]::Abs($result.bound_c - 0.5) -lt 1e-9) ('bound ' + $result.bound_c)
    Assert-Equal 'C' $result.label
    Assert-True ([Math]::Abs($result.span_low_c - 18.0) -lt 1e-9) 'span low'
}

Test-Case 'no reference bound, too few pairs, or too small a span: no bound, with a reason' {
    $run = New-TestRun
    Assert-Match (Measure-SideBySide -Device $run.device -Reference $run.reference -ReferenceBoundC $null).reason 'no stated bound'
    $short = New-TestRun -Count 20
    $shortResult = Measure-SideBySide -Device $short.device -Reference $short.reference -ReferenceBoundC 0.3
    Assert-True ($null -eq $shortResult.bound_c) 'no bound'
    Assert-Match $shortResult.reason 'too few side-by-side pairs \(20 of 36\)'
    $flat = New-TestRun -StepC 0.0
    Assert-Match (Measure-SideBySide -Device $flat.device -Reference $flat.reference -ReferenceBoundC 0.3).reason 'covered less than 1 C'
}

Test-Case 'pairs further apart than 5 minutes are not used' {
    $run = New-TestRun
    # Keep every other reference reading (00, 20, 40 ...) and the odd device readings (12, 32, 52 ...):
    # each of those device readings is 8 or 12 minutes from its nearest reference.
    $sparse = @(for ($index = 0; $index -lt $run.reference.Count; $index += 2) { $run.reference[$index] })
    $late = @(for ($index = 1; $index -lt $run.device.Count; $index += 2) { $run.device[$index] })
    Assert-Equal 0 (Measure-SideBySide -Device $late -Reference $sparse -ReferenceBoundC 0.3).pairs 'every pair is 8 or 12 minutes apart'
    Assert-Equal 30 (Measure-SideBySide -Device $run.device -Reference $sparse -ReferenceBoundC 0.3).pairs 'the 2-minute pairs still count'
}

Test-Case 'a compared reading gets the offset removed and the bound; outside the span the bound is --' {
    $run = New-TestRun
    $comparison = Measure-SideBySide -Device $run.device -Reference $run.reference -ReferenceBoundC 0.3
    $inside = New-HouseReading -Room 'spare laptop' -Sensor 'zone0' -Quantity 'chip' -Celsius 21.5 -UncertaintyReason 'x' -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc $Script:StartUtc
    $converted = ConvertTo-SideBySideReading -Reading $inside -Comparison $comparison -Room 'office'
    Assert-Equal 'office' $converted.room
    Assert-True ([Math]::Abs($converted.celsius - 20.0) -lt 1e-9) 'offset removed'
    Assert-True ([Math]::Abs($converted.uncertainty_c - 0.5) -lt 1e-9) 'bound given'
    Assert-Equal 'C' $converted.label
    $outside = New-HouseReading -Room 'spare laptop' -Sensor 'zone0' -Quantity 'chip' -Celsius 40.0 -UncertaintyReason 'x' -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc $Script:StartUtc
    $far = ConvertTo-SideBySideReading -Reading $outside -Comparison $comparison
    Assert-True ($null -eq $far.uncertainty_c) 'no bound outside the span'
    Assert-Equal 'outside the side-by-side span' $far.uncertainty_reason
}

Test-Case 'a comparison with no bound keeps the reading''s own quantity (a chip stays chip)' {
    $short = New-TestRun -Count 10
    $noBound = Measure-SideBySide -Device $short.device -Reference $short.reference -ReferenceBoundC 0.3
    Assert-True ($null -eq $noBound.bound_c) 'precondition: no bound'
    $chip = New-HouseReading -Room 'spare laptop' -Sensor 'zone0' -Quantity 'chip' -Celsius 42.0 -UncertaintyReason 'accuracy not documented' -Label 'M' -Source 'test' -Kind 'fixture' -ObservedUtc $Script:StartUtc
    $converted = ConvertTo-SideBySideReading -Reading $chip -Comparison $noBound -Room 'office'
    Assert-Equal 'chip' ([string]$converted.quantity) 'chip stays chip'
    Assert-True ([Math]::Abs([double]$converted.celsius - 42.0) -lt 1e-9) 'value unchanged'
    Assert-True ($null -eq $converted.uncertainty_c) 'no bound'
    Assert-Match ([string]$converted.uncertainty_reason) '^not compared yet:'
    Assert-Equal 'M' ([string]$converted.label)
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
