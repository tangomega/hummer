<#
Script: shared/HonestNow.ps1
What it does:
  Builds one honest "now" stamp for any hummer chapter: the UTC instant with its +- bound,
  the source and stratum it came from, its age, its M/C/S label, and the same instant on the
  TAI, TT, TCB, JD, J2000-day and Earth Rotation Angle scales (from shared/TimeScales.ps1).
  Build-HonestNow is pure and offline (inputs injected); Get-HonestNow is the live wrapper
  that asks the SNTP chain (01-fraction-clock/SntpClient.ps1) unless -Offline is set.
Inputs:
  Laptop clock reading in UTC [DateTime], an SNTP result (Get-SntpReadings schema) or none,
  an -Offline switch, and an optional leap-second table override.
Outputs:
  Ordered hashtable {utc, uncertainty_s, uncertainty_reason, source, stratum, stratum_reason,
  age_s, label, chain, scales:{tai, tt, tcb, jd, j2000_day, era_turns}, readings}.
  Unknown bounds are '--' with a reason, never 0 and never a default.
Units:
  utc as ISO-8601 text at the precision the +- allows; uncertainty_s and age_s in seconds (s);
  jd and j2000_day in days (d); era_turns in Earth turns; probe offsets arrive in ms.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $honestNowTangoShellPath = Join-Path $PSScriptRoot 'TangoShell.ps1'
    . $honestNowTangoShellPath
}
if (-not (Get-Command Build-TimeScaleDescent -ErrorAction SilentlyContinue)) {
    $honestNowTimeScalesPath = Join-Path $PSScriptRoot 'TimeScales.ps1'
    . $honestNowTimeScalesPath
}

$Script:HonestNowSharedDir = $PSScriptRoot

# RFC 5905 NTP short format has a 16-bit fraction, so no SNTP bound can be finer than 1/65536 s.
# Source: IETF RFC 5905, section 6 (NTP Short Format).
$Script:HonestNowNtpShortQuantumSec = 1.0 / 65536.0
# .NET DateTime ticks are 100 ns each, so one SI second is 10,000,000 ticks.
$Script:HonestNowTicksPerSecond = 10000000.0
# SNTP readings are hot for about 10 s (tangoSHELL heat: a ping is valid about 10 s).
$Script:HonestNowValiditySeconds = 10

function Get-HonestNowProbeUncertaintySec {
    <#
    What it does:
      Computes the +- bound to UTC for one answering SNTP probe, floored so it is never finer
      than half the round-trip delay quantum or one NTP short-format tick.
    Inputs:
      Probe [hashtable] - SNTP probe record with uncToUtcMs and optional delayQuantumMs (ms).
    Outputs:
      [double] positive uncertainty to UTC in seconds (s).
    Units:
      Probe fields in milliseconds (ms); result in seconds (s).
    #>
    param([Parameter(Mandatory = $true)]$Probe)

    $quantumFloorSec = $Script:HonestNowNtpShortQuantumSec
    if ($null -ne $Probe.delayQuantumMs -and [double]$Probe.delayQuantumMs -gt 0.0) {
        # Half the delay quantum: the round trip is only known to one quantum, split over two legs.
        $halfDelayQuantumSec = ([double]$Probe.delayQuantumMs / 1000.0) / 2.0
        $quantumFloorSec = [Math]::Max($halfDelayQuantumSec, $quantumFloorSec)
    }
    $probeBoundSec = [double]$Probe.uncToUtcMs / 1000.0
    return [Math]::Max($probeBoundSec, $quantumFloorSec)
}

function Select-HonestNowPrimaryProbe {
    <#
    What it does:
      Picks the answering SNTP probe with the smallest +- bound to UTC (ties go to the lower stratum).
    Inputs:
      Probes [array or null] - SNTP probe records.
    Outputs:
      Best probe hashtable, or $null when no probe has status 'ok'.
    Units:
      Bounds in seconds (s); stratum is dimensionless (1..15).
    #>
    param($Probes)

    if ($null -eq $Probes) {
        return $null
    }
    $bestProbe = $null
    $bestBoundSec = [double]::PositiveInfinity
    $bestStratum = [int]::MaxValue
    foreach ($candidateProbe in $Probes) {
        if ($null -eq $candidateProbe -or $candidateProbe.status -ne 'ok') {
            continue
        }
        $candidateBoundSec = Get-HonestNowProbeUncertaintySec -Probe $candidateProbe
        if ($null -ne $candidateProbe.stratum) {
            $candidateStratum = [int]$candidateProbe.stratum
        } else {
            $candidateStratum = [int]::MaxValue
        }
        $isTighter = $candidateBoundSec -lt $bestBoundSec
        $isTieWithLowerStratum = ($candidateBoundSec -eq $bestBoundSec) -and ($candidateStratum -lt $bestStratum)
        if ($null -eq $bestProbe -or $isTighter -or $isTieWithLowerStratum) {
            $bestProbe = $candidateProbe
            $bestBoundSec = $candidateBoundSec
            $bestStratum = $candidateStratum
        }
    }
    return $bestProbe
}

function New-HonestNowScale {
    <#
    What it does:
      Packs one time-scale value into the shared scale record used inside scales:{}.
    Inputs:
      Value [object or null] - timestamp text or number; $null when unknown.
      Text [string] - display text at the precision the uncertainty allows ('--' when unknown).
      Uncertainty [object] - positive +- in Unit, or '--' when no bound is known.
      Unit [string] - unit of Value and Uncertainty (e.g. 's', 'd', 'turns').
      Provenance [string] - 'M', 'C' or 'S'.
      Source [string] - named source of the conversion or constant.
      Reason [string] - why the value or its +- is unknown ('' when both are known).
    Outputs:
      Ordered hashtable {value, text, uncertainty, unit, provenance, source, reason}.
    Units:
      As given by Unit.
    #>
    param(
        $Value,
        [string]$Text = '--',
        $Uncertainty = '--',
        [string]$Unit = '',
        [Parameter(Mandatory = $true)][ValidateSet('M', 'C', 'S')][string]$Provenance,
        [Parameter(Mandatory = $true)][string]$Source,
        [string]$Reason = ''
    )

    return [ordered]@{
        value       = $Value
        text        = $Text
        uncertainty = $Uncertainty
        unit        = $Unit
        provenance  = $Provenance
        source      = $Source
        reason      = $Reason
    }
}

function Build-HonestNow {
    <#
    What it does:
      Builds the honest "now" stamp for one instant from an injected laptop clock reading and
      an injected SNTP result, with no network and no live clock access.
    Inputs:
      NowUtc [DateTime] - laptop clock reading in UTC at the instant being stamped.
      SntpResult [hashtable or null] - Get-SntpReadings output (probes, chains); $null when none.
      Offline [switch] - ignore SntpResult and report the local clock with +- '--' ('offline').
      LeapTable [hashtable or null] - preloaded leap-second table (Get-TimeScaleLeapTable).
      LeapTablePath [string] - optional leap-seconds JSON override path.
    Outputs:
      Ordered hashtable {utc, uncertainty_s, uncertainty_reason, source, stratum, stratum_reason,
      age_s, label, chain, scales, readings}.
    Units:
      Seconds (s) for uncertainty_s and age_s; scales carry their own units.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$NowUtc,
        $SntpResult = $null,
        [switch]$Offline,
        $LeapTable = $null,
        [string]$LeapTablePath = ''
    )

    $laptopUtc = ConvertTo-TimeScaleUtcDateTime -Value $NowUtc
    $plusMinusGlyph = [string][char]0x00B1

    # Decide which probe (if any) backs the instant, and why not when none does.
    $primaryProbe = $null
    if ($Offline) {
        $missingReason = 'offline'
    } elseif ($null -eq $SntpResult) {
        $missingReason = 'no sntp result'
    } else {
        $primaryProbe = Select-HonestNowPrimaryProbe -Probes $SntpResult.probes
        $missingReason = 'no server answered'
    }

    if ($null -ne $primaryProbe) {
        # Positive offsetMs means (server - laptop) > 0, so true UTC = laptop clock + offset.
        $offsetSeconds = [double]$primaryProbe.offsetMs / 1000.0
        # Shift by whole ticks so a sub-millisecond offset is not lost to double AddSeconds truncation.
        $offsetTicks = [int64][Math]::Round($offsetSeconds * $Script:HonestNowTicksPerSecond, 0, [System.MidpointRounding]::AwayFromZero)
        $instantUtc = $laptopUtc.AddTicks($offsetTicks)
        $uncertaintySeconds = Get-HonestNowProbeUncertaintySec -Probe $primaryProbe
        $uncertaintyReason = ''
        $sourceName = "sntp:$($primaryProbe.host)"
        $stratumValue = $primaryProbe.stratum
        $stratumReason = ''
        if ($null -ne $primaryProbe.observedAtUtc) {
            $probeObservedUtc = ConvertTo-TimeScaleUtcDateTime -Value $primaryProbe.observedAtUtc
        } else {
            $probeObservedUtc = $laptopUtc
        }
        # Age is whole seconds since the probe answered, measured on the laptop clock; never negative.
        $ageSeconds = [int][Math]::Max(0, [Math]::Floor(($laptopUtc - $probeObservedUtc).TotalSeconds))
        $observedUtc = $probeObservedUtc
    } else {
        $instantUtc = $laptopUtc
        $uncertaintySeconds = $null
        $uncertaintyReason = $missingReason
        $sourceName = 'dotnet:DateTime.UtcNow'
        $stratumValue = $null
        $stratumReason = $missingReason
        $ageSeconds = 0
        $observedUtc = $laptopUtc
    }

    # Summarise the chain that started at the chosen server, so a reader can see how high it reached.
    $chainSummary = $null
    if ($null -ne $primaryProbe -and $null -ne $SntpResult -and $null -ne $SntpResult.chains) {
        foreach ($chainRecord in $SntpResult.chains) {
            if ([string]$chainRecord.startHost -eq [string]$primaryProbe.host) {
                $chainSummary = [ordered]@{
                    start_host  = [string]$chainRecord.startHost
                    hop_count   = @($chainRecord.hops).Count
                    reached_top = [bool]$chainRecord.reachedTop
                    stop_reason = [string]$chainRecord.stopReason
                }
                break
            }
        }
    }

    if ($null -ne $uncertaintySeconds) {
        $uncertaintyField = $uncertaintySeconds
        $utcText = Format-TimeScaleTimestamp -DateTime $instantUtc -UncertaintySec $uncertaintySeconds -Suffix 'Z'
    } else {
        $uncertaintyField = '--'
        # No bound: whole seconds only, so no sub-second digit is invented.
        $utcText = Format-TimeScaleTimestamp -DateTime $instantUtc -UncertaintySec $null -Suffix 'Z'
    }

    # Time scales for the same instant, reusing the shared conversions (one source of maths).
    $taiResult = ConvertFrom-UtcToTai -Utc $instantUtc -UncertaintySec $uncertaintySeconds -Table $LeapTable -TablePath $LeapTablePath
    $ttResult = ConvertFrom-TaiToTt -TaiDateTime $taiResult.taiDateTime -UncertaintySec $uncertaintySeconds -InvalidReason $taiResult.reason
    $tcbResult = ConvertFrom-TtToTcb -TtDateTime $ttResult.ttDateTime -UncertaintySec $uncertaintySeconds -InvalidReason $ttResult.reason
    $julianResult = ConvertTo-JulianDate -DateTime $instantUtc -UncertaintySec $uncertaintySeconds
    $j2000Result = ConvertTo-J2000Day -TtDateTime $ttResult.ttDateTime -UncertaintySec $uncertaintySeconds -InvalidReason $ttResult.reason
    $eraResult = ConvertTo-EraTurns -Utc $instantUtc -UncertaintySec $uncertaintySeconds

    # TAI: UTC plus the integer leap-second count from the IERS table (S, stated by IERS).
    if ($taiResult.valid) {
        $taiText = Format-TimeScaleTimestamp -DateTime $taiResult.taiDateTime -UncertaintySec $uncertaintySeconds -Suffix ' TAI'
        $taiScale = New-HonestNowScale -Value $taiText -Text $taiText -Uncertainty $uncertaintyField -Unit 's' -Provenance 'S' -Source $taiResult.source -Reason $uncertaintyReason
    } else {
        $taiScale = New-HonestNowScale -Value $null -Text "-- ($($taiResult.reason))" -Uncertainty '--' -Unit 's' -Provenance 'S' -Source $taiResult.source -Reason $taiResult.reason
    }

    # TT: TAI + 32.184 s exactly (IAU 2000 Resolution B1.9), so it shares TAI's +-.
    if ($ttResult.valid) {
        $ttText = Format-TimeScaleTimestamp -DateTime $ttResult.ttDateTime -UncertaintySec $uncertaintySeconds -Suffix ' TT'
        $ttScale = New-HonestNowScale -Value $ttText -Text $ttText -Uncertainty $uncertaintyField -Unit 's' -Provenance 'C' -Source 'iau:2000-b1.9' -Reason $uncertaintyReason
    } else {
        $ttScale = New-HonestNowScale -Value $null -Text "-- ($($ttResult.reason))" -Uncertainty '--' -Unit 's' -Provenance 'C' -Source 'iau:2000-b1.9' -Reason $ttResult.reason
    }

    # TCB: secular IAU 2006 B3 rate from TT; its +- is TT's +- scaled by (1 + L_B / (1 - L_B)).
    if ($tcbResult.valid) {
        if ($null -ne $tcbResult.uncertaintySec) {
            $tcbUncertaintyField = [double]$tcbResult.uncertaintySec
        } else {
            $tcbUncertaintyField = '--'
        }
        $tcbText = Format-TimeScaleTimestamp -DateTime $tcbResult.tcbDateTime -UncertaintySec $tcbResult.uncertaintySec -Suffix ' TCB'
        $tcbScale = New-HonestNowScale -Value $tcbText -Text $tcbText -Uncertainty $tcbUncertaintyField -Unit 's' -Provenance 'C' -Source 'iau:2006-b3' -Reason $uncertaintyReason
    } else {
        $tcbScale = New-HonestNowScale -Value $null -Text "-- ($($tcbResult.reason))" -Uncertainty '--' -Unit 's' -Provenance 'C' -Source 'iau:2006-b3' -Reason $tcbResult.reason
    }

    # Day counts and Earth turns: full value with its +- online; whole units only when the +- is unknown.
    if ($null -ne $uncertaintySeconds) {
        $jdText = Format-TimeScaleDecimal -Value $julianResult.julianDate -Uncertainty $julianResult.uncertaintyDays -MaxDecimals 9
        $jdScale = New-HonestNowScale -Value ([double]$julianResult.julianDate) -Text $jdText -Uncertainty ([double]$julianResult.uncertaintyDays) -Unit 'd' -Provenance 'C' -Source 'iau:sofa-jd'
        $eraText = Format-TimeScaleDecimal -Value $eraResult.turnsSinceJ2000 -Uncertainty $eraResult.uncertaintyTurns -MaxDecimals 9
        # ERA +- already includes the |DUT1| < 0.9 s bound because UT1 is taken as UTC (IERS Bulletin C).
        $eraScale = New-HonestNowScale -Value ([double]$eraResult.turnsSinceJ2000) -Text $eraText -Uncertainty ([double]$eraResult.uncertaintyTurns) -Unit 'turns' -Provenance 'C' -Source 'iau:2000-era'
    } else {
        $jdWholeDays = [int64][Math]::Floor($julianResult.julianDate)
        $jdScale = New-HonestNowScale -Value $jdWholeDays -Text ([string]$jdWholeDays) -Uncertainty '--' -Unit 'd' -Provenance 'C' -Source 'iau:sofa-jd' -Reason $uncertaintyReason
        $eraWholeTurns = [int64][Math]::Floor($eraResult.turnsSinceJ2000)
        $eraScale = New-HonestNowScale -Value $eraWholeTurns -Text ([string]$eraWholeTurns) -Uncertainty '--' -Unit 'turns' -Provenance 'C' -Source 'iau:2000-era' -Reason $uncertaintyReason
    }

    if (-not $j2000Result.valid) {
        $j2000Scale = New-HonestNowScale -Value $null -Text "-- ($($j2000Result.reason))" -Uncertainty '--' -Unit 'd' -Provenance 'C' -Source 'iau:sofa-j2000' -Reason $j2000Result.reason
    } elseif ($null -ne $uncertaintySeconds) {
        $j2000Text = Format-TimeScaleDecimal -Value $j2000Result.j2000Day -Uncertainty $j2000Result.uncertaintyDays -MaxDecimals 9 -Signed
        $j2000Scale = New-HonestNowScale -Value ([double]$j2000Result.j2000Day) -Text $j2000Text -Uncertainty ([double]$j2000Result.uncertaintyDays) -Unit 'd' -Provenance 'C' -Source 'iau:sofa-j2000'
    } else {
        $j2000WholeDays = [int64][Math]::Floor($j2000Result.j2000Day)
        $j2000SignPrefix = ''
        if ($j2000WholeDays -ge 0) {
            $j2000SignPrefix = '+'
        }
        $j2000Scale = New-HonestNowScale -Value $j2000WholeDays -Text ($j2000SignPrefix + [string]$j2000WholeDays) -Uncertainty '--' -Unit 'd' -Provenance 'C' -Source 'iau:sofa-j2000' -Reason $uncertaintyReason
    }

    $scaleSet = [ordered]@{
        tai       = $taiScale
        tt        = $ttScale
        tcb       = $tcbScale
        jd        = $jdScale
        j2000_day = $j2000Scale
        era_turns = $eraScale
    }

    # Canonical TangoReadings so the stamp lints like every other surface (provenance, inputs, age).
    $readingsList = New-Object System.Collections.Generic.List[object]
    if ($null -ne $uncertaintySeconds) {
        $nowNote = "$ageSeconds s ago"
    } else {
        $nowNote = $uncertaintyReason
    }
    $readingsList.Add((New-TangoReading `
        -Key 'honest now' `
        -Value $utcText `
        -Uncertainty $uncertaintyField `
        -Unit 's' `
        -Provenance 'M' `
        -Source $sourceName `
        -ObservedAtUtc $observedUtc `
        -ValiditySeconds $Script:HonestNowValiditySeconds `
        -Note $nowNote))
    if ($null -ne $stratumValue) {
        $readingsList.Add((New-TangoReading -Key 'stratum' -Value ([int64]$stratumValue) -Provenance 'S' -Source $sourceName -ObservedAtUtc $observedUtc -ValiditySeconds $Script:HonestNowValiditySeconds))
    } else {
        $readingsList.Add((New-TangoReading -Key 'stratum' -Value $null -Provenance 'S' -Source $sourceName -ObservedAtUtc $observedUtc -Reason $stratumReason))
    }

    $scaleInputs = @{
        tai       = @('honest_now_utc', 'iers_leap_table')
        tt        = @('tai', 'tt_minus_tai_32.184s')
        tcb       = @('tt', 'iau_2006_b3_lb', 'iau_2006_b3_t0')
        jd        = @('honest_now_utc', 'j2000_jd')
        j2000_day = @('tt', 'j2000_epoch')
        era_turns = @('honest_now_utc', 'ut1_equals_utc', 'dut1_bound_0.9s')
    }
    foreach ($scaleKey in @($scaleSet.Keys)) {
        $scaleRecord = $scaleSet[$scaleKey]
        $readingKey = "scale:$scaleKey"
        if ($null -eq $scaleRecord.value) {
            $readingsList.Add((New-TangoReading -Key $readingKey -Value $null -Provenance $scaleRecord.provenance -Source $scaleRecord.source -Inputs $scaleInputs[$scaleKey] -ObservedAtUtc $observedUtc -Reason $scaleRecord.reason))
        } else {
            $readingsList.Add((New-TangoReading `
                -Key $readingKey `
                -Value $scaleRecord.value `
                -Unit $scaleRecord.unit `
                -Uncertainty $scaleRecord.uncertainty `
                -Provenance $scaleRecord.provenance `
                -Source $scaleRecord.source `
                -Inputs $scaleInputs[$scaleKey] `
                -ObservedAtUtc $observedUtc `
                -Note $scaleRecord.reason))
        }
    }

    if ($null -ne $uncertaintySeconds) {
        $uncertaintyText = Format-TimeScaleDecimal -Value $uncertaintySeconds -Uncertainty $uncertaintySeconds -MaxDecimals 6
        $summaryText = "$utcText $plusMinusGlyph $uncertaintyText s  M via $sourceName, $ageSeconds s ago"
    } else {
        $summaryText = "$utcText $plusMinusGlyph -- ($uncertaintyReason)  M via $sourceName"
    }

    return [ordered]@{
        utc                = $utcText
        uncertainty_s      = $uncertaintyField
        uncertainty_reason = $uncertaintyReason
        source             = $sourceName
        stratum            = $stratumValue
        stratum_reason     = $stratumReason
        age_s              = $ageSeconds
        label              = 'M'
        chain              = $chainSummary
        summary            = $summaryText
        scales             = $scaleSet
        readings           = $readingsList.ToArray()
    }
}

function Get-HonestNow {
    <#
    What it does:
      Live wrapper around Build-HonestNow. Unless -Offline is set or an SNTP result is injected,
      it asks the SNTP servers once (read-only, within the client's 6-query budget) and then
      reads the laptop clock, so the stamp's age starts at the answer.
    Inputs:
      Offline [switch] - send no network query; report the local clock with +- '--' ('offline').
      SntpResult [hashtable or null] - injected Get-SntpReadings output (tests, or a caller that already asked).
      NowUtc [DateTime or null] - injected laptop clock reading (tests); defaults to DateTime.UtcNow.
      Servers [string[] or null] - optional SNTP server list for the live query.
      LeapTable [hashtable or null] - optional preloaded leap-second table.
      LeapTablePath [string] - optional leap-seconds JSON override path.
    Outputs:
      The Build-HonestNow ordered hashtable.
    Units:
      Seconds (s).
    #>
    param(
        [switch]$Offline,
        $SntpResult = $null,
        $NowUtc = $null,
        [string[]]$Servers = $null,
        $LeapTable = $null,
        [string]$LeapTablePath = ''
    )

    $resolvedSntp = $SntpResult
    if (-not $Offline -and $null -eq $resolvedSntp) {
        if (-not (Get-Command Get-SntpReadings -ErrorAction SilentlyContinue)) {
            # Stated coupling: the SNTP client still lives in chapter 1 until chapter 2 moves it to shared/.
            $repoRootPath = (Resolve-Path -LiteralPath (Join-Path $Script:HonestNowSharedDir '..')).Path
            $sntpClientPath = Join-Path (Join-Path $repoRootPath '01-fraction-clock') 'SntpClient.ps1'
            . $sntpClientPath
        }
        $resolvedSntp = Get-SntpReadings -Servers $Servers
    }

    if ($null -ne $NowUtc) {
        $laptopReadingUtc = ConvertTo-TimeScaleUtcDateTime -Value $NowUtc
    } else {
        $laptopReadingUtc = [DateTime]::UtcNow
    }

    return Build-HonestNow -NowUtc $laptopReadingUtc -SntpResult $resolvedSntp -Offline:$Offline -LeapTable $LeapTable -LeapTablePath $LeapTablePath
}
