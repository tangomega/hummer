<#
Script: shared/TimeScales.ps1
What it does:
  Provides pure, offline astronomical and atomic time-scale conversions shared
  across hummer instruments: UTC -> TAI -> TT -> TCB, Julian Date (JD),
  J2000.0 day, IAU 2000 Earth Rotation Angle (ERA) turns, and SI caesium-133
  cycle counts since J2000.0, with full +- uncertainty propagation.
Inputs:
  UTC [DateTime] timestamps, optional local TimeSpan offset, optional +-
  uncertainty in seconds [double], and the offline leap-second JSON table.
Outputs:
  Structured ordered hashtables carrying converted values, +- bounds, M/C/S
  provenance, table age, explicit -- degradation on expired tables or missing
  uncertainty, and canonical TangoReading records.
Units:
  Timestamps in ISO-8601 (UTC/TAI/TT/TCB); offsets and uncertainties in seconds
  (s) or days (d); Earth rotation in turns; caesium frequency in Hz (s^-1);
  .NET DateTime ticks in 100-ns units (10,000,000 ticks per second).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $sharedScriptPath = Join-Path $PSScriptRoot 'TangoShell.ps1'
    . $sharedScriptPath
}

$Script:TimeScaleDir = $PSScriptRoot
$Script:TimeScaleDefaultLeapPath = Join-Path (Join-Path $PSScriptRoot 'data') 'leap-seconds.json'

# Fundamental time-unit conversion factors used to avoid floating-point drift on ticks.
# Source: .NET System.DateTime specification (1 tick = 100 ns) and SI/IAU 86400 s day.
$Script:TimeScaleTicksPerSecond = 10000000L
$Script:TimeScaleSecondsPerDay = 86400.0

# Exact defining offset TT - TAI = 32.184 s preserving continuity with Ephemeris Time.
# Source: IAU 2000 Resolution B1.9 and IERS Conventions (2010), section 10.1.
$Script:TimeScaleTtMinusTaiSec = 32.184
# Exact tick count for 32.184 s so TT shifts never lose sub-millisecond ticks in .NET AddSeconds.
$Script:TimeScaleTtMinusTaiTicks = 321840000L

# Standard astronomical epoch J2000.0 = JD 2451545.0 = 2000-01-01 12:00:00 TT.
# Source: IAU SOFA (DJ00 = 2451545.0) and IERS Conventions (2010), section 1.2.
$Script:TimeScaleJ2000Jd = 2451545.0
$Script:TimeScaleJ2000EpochDt = New-Object DateTime(2000, 1, 1, 12, 0, 0, [DateTimeKind]::Utc)

# At J2000.0 (2000-01-01), TAI-UTC was 32 s (effective 1999-01-01): the 10 s offset UTC started with
# on 1972-01-01 plus 22 leap seconds inserted since.
# Source: IERS Bulletin C / leap-seconds.list.
$Script:TimeScaleJ2000TaiMinusUtcSec = 32

# On 1972-01-01, when UTC switched to whole SI seconds, TAI-UTC was set to exactly 10 s.
# Every second added to TAI-UTC after that is one inserted leap second, so
# leap seconds so far = (TAI-UTC) - 10. Today TAI-UTC = 37 s, so 27 leap seconds.
# Source: IERS leap-seconds.list (first entry: 1972-01-01, 10 s); IERS Bulletin C.
$Script:TimeScaleTaiMinusUtcAt1972Sec = 10

# IAU 2000 Earth Rotation Angle: theta(UT1) = 2*pi*(0.7790572732640 + 1.00273781191135448 * Tu) rad.
# Source: IAU 2000 Resolution B1.8 and IERS Conventions (2010), equation 5.15.
$Script:TimeScaleEraPhaseTurns = 0.7790572732640
$Script:TimeScaleEraRatePerUt1Day = 1.00273781191135448

# When DUT1 = UT1 - UTC is not fetched, UTC rules historically bound |DUT1| < 0.9 s.
# Source: IERS Bulletin C / ITU-R TF.460-6 (0.9 s threshold prior to May 2027 CGPM change).
$Script:TimeScaleDut1MaxBoundSec = 0.9

# IAU 2006 Resolution B3 defining rate L_B between TCB and TDB/TT and anchor epoch T0.
# Source: IAU 2006 Resolution B3 (L_B = 1.550519768e-8, T0 = 1977-01-01 00:00:32.184 TT = 00:00:00 TAI).
$Script:TimeScaleIau2006Lb = 1.550519768e-8
# 0.184 s = 1,840,000 ticks added to 1977-01-01T00:00:32Z because DateTime constructor takes integer ms only.
$Script:TimeScaleIau2006T0Ticks = (New-Object DateTime(1977, 1, 1, 0, 0, 32, [DateTimeKind]::Utc)).Ticks + 1840000L
$Script:TimeScaleIau2006T0Tt = New-Object DateTime($Script:TimeScaleIau2006T0Ticks, [DateTimeKind]::Utc)

# SI defining constant for the unperturbed ground-state hyperfine transition of caesium-133.
# Source: BIPM SI Brochure, 9th edition (2019), section 2.3.1 (exact 9 192 631 770 Hz).
$Script:TimeScaleCaesiumHz = 9192631770L

function ConvertTo-TimeScaleUtcDateTime {
    <#
    What it does:
      Normalizes a DateTime or ISO-8601 string into a UTC DateTime across PowerShell 5.1 and 7.
    Inputs:
      Value [DateTime or string] - timestamp to normalize.
    Outputs:
      [DateTime] with Kind = Utc.
    #>
    param([Parameter(Mandatory = $true)]$Value)

    if ($Value -is [DateTime]) {
        # PowerShell 7 ConvertFrom-Json auto-parses ISO strings into DateTime, sometimes Unspecified.
        if ($Value.Kind -eq [DateTimeKind]::Unspecified) {
            return [DateTime]::SpecifyKind($Value, [DateTimeKind]::Utc)
        }
        return $Value.ToUniversalTime()
    }

    # PowerShell 5.1 leaves JSON dates as strings; AssumeUniversal prevents local timezone shift.
    $parseStyles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    return [DateTime]::Parse(
        [string]$Value,
        [System.Globalization.CultureInfo]::InvariantCulture,
        $parseStyles
    )
}

function Get-TimeScaleDecimalPlaces {
    <#
    What it does:
      Computes the count of decimal places supported by a positive numeric uncertainty bound.
    Inputs:
      Uncertainty [numeric or null] - +- uncertainty in the same unit as the value to display.
      MaxDecimals [int] - upper cap on decimal places (default 9 for sub-microsecond days).
    Outputs:
      [int] in 0..MaxDecimals, or $null when uncertainty is missing, non-positive, or string '--'.
    #>
    param(
        $Uncertainty,
        [int]$MaxDecimals = 9
    )

    if ($null -eq $Uncertainty -or $Uncertainty -is [string]) {
        return $null
    }

    $uncertaintyValue = [double]$Uncertainty
    if ($uncertaintyValue -le 0.0 -or [double]::IsNaN($uncertaintyValue) -or [double]::IsInfinity($uncertaintyValue)) {
        return $null
    }

    # Ceiling(-log10(u)) keeps one significant uncertainty digit visible (e.g. 0.02 -> 2 decimals, 2.3e-7 -> 7).
    $rawExponent = -1.0 * [Math]::Log10($uncertaintyValue)
    $decimalPlaces = [int][Math]::Ceiling($rawExponent)
    if ($decimalPlaces -lt 0) {
        return 0
    }
    if ($decimalPlaces -gt $MaxDecimals) {
        return $MaxDecimals
    }
    return $decimalPlaces
}

function Format-TimeScaleDecimal {
    <#
    What it does:
      Formats a numeric value to match its Uncertainty decimal precision without inventing digits.
    Inputs:
      Value [numeric or null] - quantity to format (unit matches Uncertainty).
      Uncertainty [numeric or null] - positive +- bound in the same unit.
      MaxDecimals [int] - maximum decimal places (default 9).
      Signed [switch] - prepend '+' when the rounded value is >= 0.
    Outputs:
      [string] formatted number, or '--' if Value or Uncertainty is unavailable.
    #>
    param(
        $Value,
        $Uncertainty,
        [int]$MaxDecimals = 9,
        [switch]$Signed
    )

    if ($null -eq $Value) {
        return '--'
    }

    $decimalPlaces = Get-TimeScaleDecimalPlaces -Uncertainty $Uncertainty -MaxDecimals $MaxDecimals
    if ($null -eq $decimalPlaces) {
        return '--'
    }

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $numericValue = [double]$Value
    $roundedValue = [Math]::Round($numericValue, $decimalPlaces, [System.MidpointRounding]::AwayFromZero)
    # Collapse IEEE-754 negative zero (-0.0) so we never print '-0.00'.
    if ($roundedValue -eq 0.0) {
        $roundedValue = 0.0
    }

    if ($decimalPlaces -eq 0) {
        $formatPattern = '0'
    } else {
        $formatPattern = '0.' + ('0' * $decimalPlaces)
    }

    $formattedString = $roundedValue.ToString($formatPattern, $invariantCulture)
    if ($Signed -and $roundedValue -ge 0.0) {
        return '+' + $formattedString
    }
    return $formattedString
}

function Format-TimeScaleGroupedNumber {
    <#
    What it does:
      Formats a floating-point number with ASCII space thousands grouping on the integer part.
    Inputs:
      Value [double] - numeric value to format.
      Decimals [int] - count of fractional digits to display (>= 0).
    Outputs:
      [string] formatted number with space-separated 3-digit integer groups (e.g. '7 816 436 666.1').
    #>
    param(
        [Parameter(Mandatory = $true)][double]$Value,
        [int]$Decimals = 0
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $roundedValue = [Math]::Round($Value, $Decimals, [System.MidpointRounding]::AwayFromZero)
    $signPrefix = ''
    if ($roundedValue -lt 0.0) {
        $signPrefix = '-'
    }

    $absoluteValue = [Math]::Abs($roundedValue)
    if ($Decimals -le 0) {
        $formatPattern = '0'
    } else {
        $formatPattern = '0.' + ('0' * $Decimals)
    }

    $rawText = $absoluteValue.ToString($formatPattern, $invariantCulture)
    $splitParts = $rawText.Split('.')
    $integerDigits = $splitParts[0]

    # Walk right-to-left in 3-digit groups using plain ASCII spaces (no locale commas).
    $digitGroups = New-Object System.Collections.Generic.List[string]
    $cursorPosition = $integerDigits.Length
    while ($cursorPosition -gt 3) {
        $digitGroups.Insert(0, $integerDigits.Substring($cursorPosition - 3, 3))
        $cursorPosition -= 3
    }
    $digitGroups.Insert(0, $integerDigits.Substring(0, $cursorPosition))
    $groupedInteger = ($digitGroups.ToArray()) -join ' '

    if ($splitParts.Count -gt 1) {
        return $signPrefix + $groupedInteger + '.' + $splitParts[1]
    }
    return $signPrefix + $groupedInteger
}

function Format-TimeScaleTimestamp {
    <#
    What it does:
      Formats a DateTime either to whole seconds (when UncertaintySec is null) or to the
      sub-second decimal precision supported by UncertaintySec, without float tick loss.
    Inputs:
      DateTime [DateTime] - timestamp to format.
      UncertaintySec [double or null] - +- uncertainty in seconds (s).
      Suffix [string] - trailing zone or time-scale tag (e.g. 'Z', ' TAI', ' TT', ' TCB').
    Outputs:
      [string] ISO-8601 timestamp string followed by Suffix.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$DateTime,
        $UncertaintySec = $null,
        [string]$Suffix = ''
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $decimalPlaces = Get-TimeScaleDecimalPlaces -Uncertainty $UncertaintySec -MaxDecimals 6
    if ($null -eq $decimalPlaces) {
        # No numeric uncertainty: emit whole seconds only so we never invent sub-second digits.
        $wholeSecondDt = New-Object DateTime(
            $DateTime.Year,
            $DateTime.Month,
            $DateTime.Day,
            $DateTime.Hour,
            $DateTime.Minute,
            $DateTime.Second,
            $DateTime.Kind
        )
        return $wholeSecondDt.ToString('yyyy-MM-ddTHH:mm:ss', $invariantCulture) + $Suffix
    }

    # Split sub-second ticks away from baseTicks (~6.39e17 in 2026, which exceeds 53-bit double precision)
    # so rounding sub-second digits never drops ~64 ticks and turns .500 into .499.
    $subSecondTicks = $DateTime.Ticks % $Script:TimeScaleTicksPerSecond
    $baseWholeTicks = $DateTime.Ticks - $subSecondTicks

    if ($decimalPlaces -eq 0) {
        $halfSecondTicks = $Script:TimeScaleTicksPerSecond / 2L
        $carryTicks = 0L
        if ($subSecondTicks -ge $halfSecondTicks) {
            $carryTicks = $Script:TimeScaleTicksPerSecond
        }
        $roundedDateTime = New-Object DateTime(($baseWholeTicks + $carryTicks), $DateTime.Kind)
        return $roundedDateTime.ToString('yyyy-MM-ddTHH:mm:ss', $invariantCulture) + $Suffix
    }

    $subSecondScale = [int64][Math]::Pow(10, $decimalPlaces)
    $ticksPerDisplayUnit = [int64]($Script:TimeScaleTicksPerSecond / $subSecondScale)
    $roundedUnits = [int64][Math]::Round(
        ([double]$subSecondTicks) / [double]$ticksPerDisplayUnit,
        0,
        [System.MidpointRounding]::AwayFromZero
    )

    # Carry a rounded-up .999 -> 1.000 cleanly into the whole-second tick counter.
    $carryTicks = 0L
    if ($roundedUnits -ge $subSecondScale) {
        $roundedUnits -= $subSecondScale
        $carryTicks = $Script:TimeScaleTicksPerSecond
    }

    $roundedTicks = $baseWholeTicks + $carryTicks + ($roundedUnits * $ticksPerDisplayUnit)
    $roundedDateTime = New-Object DateTime($roundedTicks, $DateTime.Kind)
    $fractionFormat = 'f' * $decimalPlaces
    return $roundedDateTime.ToString("yyyy-MM-ddTHH:mm:ss.$fractionFormat", $invariantCulture) + $Suffix
}

function Get-TimeScaleLeapTable {
    <#
    What it does:
      Loads and normalizes the IERS Bulletin C / leap-seconds.json TAI - UTC step table.
    Inputs:
      TablePath [string] - optional override JSON file path (defaults to shared/data/leap-seconds.json).
    Outputs:
      Ordered hashtable with source, sourceUrl, issuedUtc, validUntilUtc, notes, and sorted entries
      (each entry has effectiveUtc [DateTime] and taiMinusUtcSeconds [int] in seconds).
    #>
    param([string]$TablePath = '')

    if ([string]::IsNullOrWhiteSpace($TablePath)) {
        $resolvedPath = $Script:TimeScaleDefaultLeapPath
    } else {
        $resolvedPath = $TablePath
    }

    if (-not (Test-Path -LiteralPath $resolvedPath)) {
        throw "Leap-second table not found at '$resolvedPath'."
    }

    $rawTable = [System.IO.File]::ReadAllText($resolvedPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $issuedUtc = ConvertTo-TimeScaleUtcDateTime -Value $rawTable.issuedUtc
    $validUntilUtc = ConvertTo-TimeScaleUtcDateTime -Value $rawTable.validUntilUtc

    $normalizedEntries = New-Object System.Collections.Generic.List[object]
    foreach ($rawEntry in @($rawTable.entries)) {
        $normalizedEntries.Add([ordered]@{
            effectiveUtc       = (ConvertTo-TimeScaleUtcDateTime -Value $rawEntry.effectiveUtc)
            taiMinusUtcSeconds = [int]$rawEntry.taiMinusUtcSeconds
        })
    }
    $sortedEntries = @($normalizedEntries | Sort-Object { $_.effectiveUtc })

    return [ordered]@{
        path          = $resolvedPath
        source        = [string]$rawTable.source
        sourceUrl     = [string]$rawTable.sourceUrl
        issuedUtc     = $issuedUtc
        validUntilUtc = $validUntilUtc
        notes         = [string]$rawTable.notes
        entries       = $sortedEntries
    }
}

function ConvertFrom-UtcToTai {
    <#
    What it does:
      Converts a UTC instant to International Atomic Time (TAI) using the IERS leap-second table,
      returning -- with an explicit reason if Utc predates 1972 or exceeds validUntilUtc.
    Inputs:
      Utc [DateTime] - UTC instant to convert.
      UncertaintySec [double or null] - +- uncertainty on Utc in seconds (s).
      Table [hashtable or null] - preloaded leap-second table from Get-TimeScaleLeapTable.
      TablePath [string] - optional path if Table is omitted.
    Outputs:
      Ordered hashtable: valid [bool], taiDateTime [DateTime or null], taiMinusUtcSeconds [int s or null],
      uncertaintySec [double s or null], provenance ('S'), source, table age (seconds and text), and reason.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        $UncertaintySec = $null,
        $Table = $null,
        [string]$TablePath = ''
    )

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    if ($null -ne $Table) {
        $leapTable = $Table
    } else {
        $leapTable = Get-TimeScaleLeapTable -TablePath $TablePath
    }

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $issuedDateText = $leapTable.issuedUtc.ToString('yyyy-MM-dd', $invariantCulture)
    $validUntilDateText = $leapTable.validUntilUtc.ToString('yyyy-MM-dd', $invariantCulture)
    $tableAgeSeconds = [Math]::Max(0.0, ($utcDateTime - $leapTable.issuedUtc).TotalSeconds)
    $tableAgeText = Format-TangoAge -AgeSeconds $tableAgeSeconds

    $numericUncertaintySec = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $numericUncertaintySec = [double]$UncertaintySec
    }

    # An offline instrument cannot know whether a leap second occurred after the bulletin expiration date.
    if ($utcDateTime -gt $leapTable.validUntilUtc) {
        return [ordered]@{
            valid               = $false
            utc                 = $utcDateTime
            taiDateTime         = $null
            taiMinusUtcSeconds  = $null
            uncertaintySec      = $null
            provenance          = 'S'
            source              = "$($leapTable.source) ($issuedDateText)"
            tableSource         = $leapTable.source
            tableIssuedDate     = $issuedDateText
            tableIssuedUtc      = $leapTable.issuedUtc
            tableValidUntilDate = $validUntilDateText
            tableAgeSeconds     = $tableAgeSeconds
            tableAgeText        = $tableAgeText
            reason              = "leap-second table expired $validUntilDateText ($($leapTable.source))"
        }
    }

    # The modern integer leap-second system started on 1972-01-01 with TAI - UTC = 10 s (IERS Bulletin C).
    if ($leapTable.entries.Count -eq 0 -or $utcDateTime -lt $leapTable.entries[0].effectiveUtc) {
        return [ordered]@{
            valid               = $false
            utc                 = $utcDateTime
            taiDateTime         = $null
            taiMinusUtcSeconds  = $null
            uncertaintySec      = $null
            provenance          = 'S'
            source              = "$($leapTable.source) ($issuedDateText)"
            tableSource         = $leapTable.source
            tableIssuedDate     = $issuedDateText
            tableIssuedUtc      = $leapTable.issuedUtc
            tableValidUntilDate = $validUntilDateText
            tableAgeSeconds     = $tableAgeSeconds
            tableAgeText        = $tableAgeText
            reason              = 'before 1972-01-01 UTC leap-second table start'
        }
    }

    $activeEntry = $leapTable.entries[0]
    foreach ($candidateEntry in $leapTable.entries) {
        if ($utcDateTime -ge $candidateEntry.effectiveUtc) {
            $activeEntry = $candidateEntry
        } else {
            break
        }
    }

    $offsetSeconds = [int]$activeEntry.taiMinusUtcSeconds
    # Use exact integer ticks so adding leap seconds preserves sub-second precision exactly.
    $taiDateTime = $utcDateTime.AddTicks([int64]$offsetSeconds * $Script:TimeScaleTicksPerSecond)

    return [ordered]@{
        valid               = $true
        utc                 = $utcDateTime
        taiDateTime         = $taiDateTime
        taiMinusUtcSeconds  = $offsetSeconds
        effectiveSinceDate  = $activeEntry.effectiveUtc.ToString('yyyy-MM-dd', $invariantCulture)
        uncertaintySec      = $numericUncertaintySec
        provenance          = 'S'
        source              = "$($leapTable.source) ($issuedDateText)"
        tableSource         = $leapTable.source
        tableIssuedDate     = $issuedDateText
        tableIssuedUtc      = $leapTable.issuedUtc
        tableValidUntilDate = $validUntilDateText
        tableAgeSeconds     = $tableAgeSeconds
        tableAgeText        = $tableAgeText
        reason              = ''
    }
}

function ConvertFrom-TaiToTt {
    <#
    What it does:
      Computes Terrestrial Time TT = TAI + 32.184 s exactly (defined by IAU 2000 Resolution B1.9).
    Inputs:
      TaiDateTime [DateTime or null] - TAI timestamp.
      UncertaintySec [double or null] - +- uncertainty in seconds (s).
      InvalidReason [string] - reason propagated when TaiDateTime is null.
    Outputs:
      Ordered hashtable: valid [bool], ttDateTime [DateTime or null], ttMinusTaiSeconds (32.184 s),
      uncertaintySec [double s or null], defined ($true), provenance ('C'), and reason.
    #>
    param(
        $TaiDateTime,
        $UncertaintySec = $null,
        [string]$InvalidReason = 'TAI unavailable'
    )

    if ($null -eq $TaiDateTime) {
        return [ordered]@{
            valid             = $false
            ttDateTime        = $null
            ttMinusTaiSeconds = $Script:TimeScaleTtMinusTaiSec
            uncertaintySec    = $null
            defined           = $true
            provenance        = 'C'
            reason            = $InvalidReason
        }
    }

    $taiNormalized = ConvertTo-TimeScaleUtcDateTime -Value $TaiDateTime
    # Add exact 321,840,000 ticks (32.184 s) to avoid .NET DateTime.AddSeconds double truncation (32.1839999 s).
    $ttDateTime = $taiNormalized.AddTicks($Script:TimeScaleTtMinusTaiTicks)

    $numericUncertaintySec = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $numericUncertaintySec = [double]$UncertaintySec
    }

    return [ordered]@{
        valid             = $true
        ttDateTime        = $ttDateTime
        ttMinusTaiSeconds = $Script:TimeScaleTtMinusTaiSec
        uncertaintySec    = $numericUncertaintySec
        defined           = $true
        provenance        = 'C'
        reason            = ''
    }
}

function ConvertTo-JulianDate {
    <#
    What it does:
      Computes continuous Julian Date (JD = 2451545.0 at 2000-01-01 12:00) and converts +- uncertainty to days.
    Inputs:
      DateTime [DateTime] - timestamp on the target scale (e.g. UTC or TT).
      UncertaintySec [double or null] - +- uncertainty in seconds (s).
    Outputs:
      Ordered hashtable: valid, julianDate [double days], daysSinceJ2000 [double days],
      uncertaintySec [double s or null], uncertaintyDays [double days or null], provenance ('C').
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$DateTime,
        $UncertaintySec = $null
    )

    $normalizedDateTime = ConvertTo-TimeScaleUtcDateTime -Value $DateTime
    $daysSinceJ2000 = ($normalizedDateTime - $Script:TimeScaleJ2000EpochDt).TotalDays
    # IAU SOFA DJ00 = 2451545.0 defines JD at 2000-01-01 12:00.
    $julianDate = $Script:TimeScaleJ2000Jd + $daysSinceJ2000

    $resolvedUncertaintySec = $null
    $uncertaintyDays = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $resolvedUncertaintySec = [double]$UncertaintySec
        $uncertaintyDays = $resolvedUncertaintySec / $Script:TimeScaleSecondsPerDay
    }

    return [ordered]@{
        valid           = $true
        julianDate      = $julianDate
        daysSinceJ2000  = $daysSinceJ2000
        uncertaintySec  = $resolvedUncertaintySec
        uncertaintyDays = $uncertaintyDays
        provenance      = 'C'
    }
}

function ConvertTo-J2000Day {
    <#
    What it does:
      Computes the day count relative to J2000.0 (2000-01-01 12:00:00 TT) and propagates +- in days.
    Inputs:
      TtDateTime [DateTime or null] - Terrestrial Time timestamp.
      UncertaintySec [double or null] - +- uncertainty in seconds (s).
      InvalidReason [string] - reason propagated when TtDateTime is null.
    Outputs:
      Ordered hashtable: valid, j2000Day [double days], julianDateTt [double days],
      uncertaintyDays [double days or null], provenance ('C'), and reason.
    #>
    param(
        $TtDateTime,
        $UncertaintySec = $null,
        [string]$InvalidReason = 'TT unavailable'
    )

    if ($null -eq $TtDateTime) {
        return [ordered]@{
            valid           = $false
            j2000Day        = $null
            julianDateTt    = $null
            uncertaintyDays = $null
            provenance      = 'C'
            reason          = $InvalidReason
        }
    }

    $ttNormalized = ConvertTo-TimeScaleUtcDateTime -Value $TtDateTime
    # J2000.0 is defined on the TT scale at 2000-01-01 12:00:00 TT (IAU SOFA).
    $j2000Day = ($ttNormalized - $Script:TimeScaleJ2000EpochDt).TotalDays
    $uncertaintyDays = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $uncertaintyDays = [double]$UncertaintySec / $Script:TimeScaleSecondsPerDay
    }

    return [ordered]@{
        valid           = $true
        j2000Day        = $j2000Day
        julianDateTt    = ($Script:TimeScaleJ2000Jd + $j2000Day)
        uncertaintyDays = $uncertaintyDays
        provenance      = 'C'
        reason          = ''
    }
}

function ConvertTo-EraTurns {
    <#
    What it does:
      Computes IAU 2000 Earth Rotation Angle turns elapsed since J2000 using UT1 = UTC
      (because DUT1 is not fetched) and adds the historical |DUT1| < 0.9 s bound to the +- uncertainty.
    Inputs:
      Utc [DateTime] - UTC instant used as UT1 approximation.
      UncertaintySec [double or null] - +- uncertainty on Utc in seconds (s).
    Outputs:
      Ordered hashtable: valid, turnsSinceJ2000 [double turns], eraFractionTurns [double 0..1 turns],
      ut1EqualsUtc ($true), dut1BoundSeconds (0.9 s), ut1UncertaintySec [double s or null],
      uncertaintyTurns [double turns or null], ratePerUt1Day, provenance ('C').
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        $UncertaintySec = $null
    )

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    # Approximating UT1 = UTC because IERS Bulletin A DUT1 is not fetched over the network.
    $ut1DaysSinceJ2000 = ($utcDateTime - $Script:TimeScaleJ2000EpochDt).TotalDays
    # IAU 2000 Resolution B1.8 rate: 1.00273781191135448 Earth revolutions per UT1 solar day.
    $turnsSinceJ2000 = $ut1DaysSinceJ2000 * $Script:TimeScaleEraRatePerUt1Day
    $totalEraTurns = $Script:TimeScaleEraPhaseTurns + $turnsSinceJ2000
    $eraFractionTurns = $totalEraTurns - [Math]::Floor($totalEraTurns)

    $ut1UncertaintySec = $null
    $uncertaintyTurns = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        # Add |DUT1| < 0.9 s directly to UTC uncertainty so ERA +- honestly reflects missing DUT1.
        $ut1UncertaintySec = [double]$UncertaintySec + $Script:TimeScaleDut1MaxBoundSec
        $uncertaintyTurns = ($ut1UncertaintySec / $Script:TimeScaleSecondsPerDay) * $Script:TimeScaleEraRatePerUt1Day
    }

    return [ordered]@{
        valid             = $true
        turnsSinceJ2000   = $turnsSinceJ2000
        eraFractionTurns  = $eraFractionTurns
        ut1EqualsUtc      = $true
        dut1BoundSeconds  = $Script:TimeScaleDut1MaxBoundSec
        ut1UncertaintySec = $ut1UncertaintySec
        uncertaintyTurns  = $uncertaintyTurns
        ratePerUt1Day     = $Script:TimeScaleEraRatePerUt1Day
        provenance        = 'C'
    }
}

function ConvertFrom-TtToTcb {
    <#
    What it does:
      Computes Barycentric Coordinate Time (TCB) from TT using the defined secular IAU 2006 B3
      rate L_B = 1.550519768e-8 anchored at T0 = 1977-01-01 00:00:32.184 TT (= 00:00:00 TAI).
    Inputs:
      TtDateTime [DateTime or null] - Terrestrial Time timestamp.
      UncertaintySec [double or null] - +- uncertainty on TT in seconds (s).
      InvalidReason [string] - reason propagated when TtDateTime is null.
    Outputs:
      Ordered hashtable: valid, tcbDateTime [DateTime or null], tcbMinusTtSeconds [double s or null],
      uncertaintySec [double s or null], defined ($true), lB, t0Tai, provenance ('C'), and reason.
    #>
    param(
        $TtDateTime,
        $UncertaintySec = $null,
        [string]$InvalidReason = 'TT unavailable'
    )

    if ($null -eq $TtDateTime) {
        return [ordered]@{
            valid             = $false
            tcbDateTime       = $null
            tcbMinusTtSeconds = $null
            uncertaintySec    = $null
            defined           = $true
            lB                = $Script:TimeScaleIau2006Lb
            t0Tai             = '1977-01-01 00:00:32.184'
            provenance        = 'C'
            reason            = $InvalidReason
        }
    }

    $ttNormalized = ConvertTo-TimeScaleUtcDateTime -Value $TtDateTime
    $secondsSinceT0 = ($ttNormalized - $Script:TimeScaleIau2006T0Tt).TotalSeconds
    $barycentricRateLb = $Script:TimeScaleIau2006Lb

    # IAU 2006 Resolution B3 defines dTDB/dTCB = 1 - L_B; secular TCB - TT inverts that to L_B / (1 - L_B) * (TT - T0).
    # Periodic annual terms (~1.7 ms) are omitted because SNTP +- is typically 20 ms or wider.
    $tcbMinusTtSeconds = ($barycentricRateLb / (1.0 - $barycentricRateLb)) * $secondsSinceT0
    $tcbShiftTicks = [int64][Math]::Round(
        $tcbMinusTtSeconds * [double]$Script:TimeScaleTicksPerSecond,
        0,
        [System.MidpointRounding]::AwayFromZero
    )
    $tcbDateTime = $ttNormalized.AddTicks($tcbShiftTicks)

    $propagatedUncertaintySec = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $propagatedUncertaintySec = [double]$UncertaintySec * (1.0 + ($barycentricRateLb / (1.0 - $barycentricRateLb)))
    }

    return [ordered]@{
        valid             = $true
        tcbDateTime       = $tcbDateTime
        tcbMinusTtSeconds = $tcbMinusTtSeconds
        uncertaintySec    = $propagatedUncertaintySec
        defined           = $true
        lB                = $barycentricRateLb
        t0Tai             = '1977-01-01 00:00:32.184'
        provenance        = 'C'
        reason            = ''
    }
}

function ConvertTo-CaesiumCount {
    <#
    What it does:
      Computes SI caesium-133 oscillations elapsed since J2000.0 = (atomic seconds since J2000) x 9 192 631 770,
      formatted in units of 10^9 cycles at the precision permitted by the laptop's +- bound.
    Inputs:
      Utc [DateTime] - UTC instant.
      TaiMinusUtcSeconds [int or null] - integer leap-second offset TAI - UTC in seconds (s).
      UncertaintySec [double or null] - +- uncertainty on Utc in seconds (s).
      InvalidReason [string] - reason propagated when TaiMinusUtcSeconds is null.
    Outputs:
      Ordered hashtable: valid, utcSecondsSinceJ2000 [s], leapSecondsSinceJ2000 [s], atomicSecondsSinceJ2000 [s],
      cycles [double], cyclesInBillions [double x10^9], uncertaintyBillions [double x10^9 or null],
      formattedValue, formattedUncertainty, caesiumHz (9192631770 Hz), provenance ('C'), reason.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        $TaiMinusUtcSeconds,
        $UncertaintySec = $null,
        [string]$InvalidReason = 'leap-second table unavailable'
    )

    if ($null -eq $TaiMinusUtcSeconds) {
        return [ordered]@{
            valid                   = $false
            utcSecondsSinceJ2000    = $null
            leapSecondsSinceJ2000   = $null
            atomicSecondsSinceJ2000 = $null
            cycles                  = $null
            cyclesInBillions        = $null
            uncertaintyBillions     = $null
            formattedValue          = '--'
            formattedUncertainty    = '--'
            provenance              = 'C'
            reason                  = $InvalidReason
        }
    }

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    # J2000.0 (2000-01-01 12:00:00 TT) precedes 2000-01-01 12:00:00 UTC by (TAI-UTC = 32 s) + (TT-TAI = 32.184 s) = 64.184 s.
    $j2000OffsetFromNoonSec = [double]$Script:TimeScaleJ2000TaiMinusUtcSec + $Script:TimeScaleTtMinusTaiSec
    $j2000UtcInstant = $Script:TimeScaleJ2000EpochDt.AddSeconds(-1.0 * $j2000OffsetFromNoonSec)

    $utcSecondsSinceJ2000 = ($utcDateTime - $j2000UtcInstant).TotalSeconds
    $leapSecondsSinceJ2000 = [int]$TaiMinusUtcSeconds - $Script:TimeScaleJ2000TaiMinusUtcSec
    $atomicSecondsSinceJ2000 = $utcSecondsSinceJ2000 + [double]$leapSecondsSinceJ2000

    # Use [decimal] (28-29 digits) so ~7.8e18 cycles retains exact digits prior to uncertainty rounding.
    $cyclesDecimal = [decimal]$atomicSecondsSinceJ2000 * [decimal]$Script:TimeScaleCaesiumHz
    $cyclesInBillions = [double]($cyclesDecimal / [decimal]1000000000)

    $numericUncertaintySec = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $numericUncertaintySec = [double]$UncertaintySec
    }

    if ($null -ne $numericUncertaintySec) {
        $uncertaintyBillions = $numericUncertaintySec * ([double]$Script:TimeScaleCaesiumHz / 1.0e9)
        $decimalPlaces = Get-TimeScaleDecimalPlaces -Uncertainty $uncertaintyBillions -MaxDecimals 6
        $groupedCycles = Format-TimeScaleGroupedNumber -Value $cyclesInBillions -Decimals $decimalPlaces
        $uncertaintyString = Format-TimeScaleDecimal -Value $uncertaintyBillions -Uncertainty $uncertaintyBillions -MaxDecimals 6
        $formattedValue = "$groupedCycles x 10^9"
        $formattedUncertainty = "$uncertaintyString x 10^9"
    } else {
        # Offline mode has no numeric +- bound: round to whole billions so no sub-billion digit is invented.
        $uncertaintyBillions = $null
        $groupedCycles = Format-TimeScaleGroupedNumber -Value $cyclesInBillions -Decimals 0
        $formattedValue = "$groupedCycles x 10^9"
        $formattedUncertainty = '--'
    }

    return [ordered]@{
        valid                   = $true
        utcSecondsSinceJ2000    = $utcSecondsSinceJ2000
        leapSecondsSinceJ2000   = $leapSecondsSinceJ2000
        atomicSecondsSinceJ2000 = $atomicSecondsSinceJ2000
        cycles                  = [double]$cyclesDecimal
        cyclesInBillions        = $cyclesInBillions
        uncertaintyBillions     = $uncertaintyBillions
        formattedValue          = $formattedValue
        formattedUncertainty    = $formattedUncertainty
        caesiumHz               = $Script:TimeScaleCaesiumHz
        provenance              = 'C'
        reason                  = ''
    }
}

function Format-TimeScaleOffsetText {
    <#
    What it does:
      Formats a TimeSpan timezone offset as an ISO-8601 signed string [+-]HH:MM.
    Inputs:
      Offset [TimeSpan] - local offset relative to UTC.
    Outputs:
      [string] signed offset text (e.g. '-06:00' or '+05:30').
    #>
    param([TimeSpan]$Offset)

    $signCharacter = '+'
    if ($Offset.TotalMinutes -lt 0) {
        $signCharacter = '-'
    }
    $absoluteSpan = $Offset.Duration()
    return "{0}{1:D2}:{2:D2}" -f $signCharacter, $absoluteSpan.Hours, $absoluteSpan.Minutes
}

function Build-TimeScaleDescent {
    <#
    What it does:
      Runs all six time-scale conversions for one instant without network calls, building the
      seven-row "opinions taken off" stair, purple "- opinion" lines, and lint-clean TangoReadings.
    Inputs:
      Utc [DateTime] - single instant in UTC.
      LocalUtcOffset [TimeSpan] - host timezone offset from UTC.
      TimeZoneLabel [string] - display label for the timezone.
      UncertaintySec [double or null] - +- uncertainty on Utc in seconds (s), or $null if offline.
      UncertaintyReason [string] - explicit reason shown when UncertaintySec is $null.
      UtcProvenance [string] - 'M', 'C', or 'S'.
      UtcSource [string] - named source for the UTC instant.
      ObservedAtUtc [DateTime or null] - measurement timestamp for heat/age tracking.
      AgeSeconds [int] - age of the UTC measurement in seconds (s).
      Table [hashtable or null] - optional preloaded leap-second table.
      TablePath [string] - optional path to leap-seconds JSON file.
    Outputs:
      Ordered hashtable carrying converted structures, stair array (7 steps), and TangoReading array.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        [TimeSpan]$LocalUtcOffset = [TimeSpan]::Zero,
        [string]$TimeZoneLabel = 'UTC',
        $UncertaintySec = $null,
        [string]$UncertaintyReason = 'offline',
        [ValidateSet('M', 'C', 'S')][string]$UtcProvenance = 'M',
        [string]$UtcSource = 'host-clock',
        $ObservedAtUtc = $null,
        [int]$AgeSeconds = 0,
        $Table = $null,
        [string]$TablePath = ''
    )

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    if ($null -ne $ObservedAtUtc) {
        $observedDateTime = ConvertTo-TimeScaleUtcDateTime -Value $ObservedAtUtc
    } else {
        $observedDateTime = $utcDateTime
    }

    $plusMinusGlyph = [string][char]0x00B1
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture

    $numericUncertaintySec = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $numericUncertaintySec = [double]$UncertaintySec
    }

    $localWallDateTime = [DateTime]::SpecifyKind($utcDateTime.Add($LocalUtcOffset), [DateTimeKind]::Unspecified)
    $localOffsetText = Format-TimeScaleOffsetText -Offset $LocalUtcOffset
    $wallTimestampText = Format-TimeScaleTimestamp -DateTime $localWallDateTime -UncertaintySec $numericUncertaintySec -Suffix $localOffsetText
    $worldTimestampText = Format-TimeScaleTimestamp -DateTime $utcDateTime -UncertaintySec $numericUncertaintySec -Suffix 'Z'

    if ($null -ne $numericUncertaintySec) {
        $uncertaintySecText = Format-TimeScaleDecimal -Value $numericUncertaintySec -Uncertainty $numericUncertaintySec -MaxDecimals 6
        $uncertaintyTail = "$plusMinusGlyph $uncertaintySecText s"
    } else {
        $uncertaintySecText = '--'
        $uncertaintyTail = "$plusMinusGlyph -- ($UncertaintyReason)"
    }

    $wallLineText = "$wallTimestampText $uncertaintyTail ($TimeZoneLabel)"
    $worldLineText = "$worldTimestampText $uncertaintyTail"

    $julianDateResult = ConvertTo-JulianDate -DateTime $utcDateTime -UncertaintySec $numericUncertaintySec
    $eraResult = ConvertTo-EraTurns -Utc $utcDateTime -UncertaintySec $numericUncertaintySec
    if ($null -ne $numericUncertaintySec) {
        $julianValueText = Format-TimeScaleDecimal -Value $julianDateResult.julianDate -Uncertainty $julianDateResult.uncertaintyDays -MaxDecimals 9
        $julianUncText = Format-TimeScaleDecimal -Value $julianDateResult.uncertaintyDays -Uncertainty $julianDateResult.uncertaintyDays -MaxDecimals 9
        $eraValueText = Format-TimeScaleDecimal -Value $eraResult.turnsSinceJ2000 -Uncertainty $eraResult.uncertaintyTurns -MaxDecimals 9
        $eraUncText = Format-TimeScaleDecimal -Value $eraResult.uncertaintyTurns -Uncertainty $eraResult.uncertaintyTurns -MaxDecimals 9
        $dayCountLineText = "JD $julianValueText $plusMinusGlyph $julianUncText, $eraValueText turns $plusMinusGlyph $eraUncText (spin taken as UTC)"
    } else {
        $julianWholeDays = ([int64][Math]::Floor($julianDateResult.julianDate)).ToString('0', $invariantCulture)
        $eraWholeTurns = ([int64][Math]::Floor($eraResult.turnsSinceJ2000)).ToString('0', $invariantCulture)
        $dayCountLineText = "JD $julianWholeDays $plusMinusGlyph --, $eraWholeTurns turns $plusMinusGlyph -- (spin taken as UTC)"
    }

    $taiResult = ConvertFrom-UtcToTai -Utc $utcDateTime -UncertaintySec $numericUncertaintySec -Table $Table -TablePath $TablePath
    $ttResult = ConvertFrom-TaiToTt -TaiDateTime $taiResult.taiDateTime -UncertaintySec $numericUncertaintySec -InvalidReason $taiResult.reason
    $j2000Result = ConvertTo-J2000Day -TtDateTime $ttResult.ttDateTime -UncertaintySec $numericUncertaintySec -InvalidReason $ttResult.reason
    $tcbResult = ConvertFrom-TtToTcb -TtDateTime $ttResult.ttDateTime -UncertaintySec $numericUncertaintySec -InvalidReason $ttResult.reason
    $caesiumResult = ConvertTo-CaesiumCount -Utc $utcDateTime -TaiMinusUtcSeconds $taiResult.taiMinusUtcSeconds -UncertaintySec $numericUncertaintySec -InvalidReason $taiResult.reason

    if ($taiResult.valid) {
        $taiTimestampText = Format-TimeScaleTimestamp -DateTime $taiResult.taiDateTime -UncertaintySec $numericUncertaintySec -Suffix ' TAI'
        if ($null -ne $numericUncertaintySec) {
            $taiUncertaintyTail = "$plusMinusGlyph $uncertaintySecText s"
        } else {
            $taiUncertaintyTail = "$plusMinusGlyph --"
        }
        $atomsLineText = "$taiTimestampText $taiUncertaintyTail (TAI-UTC = $($taiResult.taiMinusUtcSeconds) s, IERS table $($taiResult.tableAgeText -replace ' ago$', ' old'))"
        # TAI-UTC (37 s) is not the leap-second count: subtract the 10 s UTC started with in 1972.
        $leapSecondsInsertedCount = [int]$taiResult.taiMinusUtcSeconds - $Script:TimeScaleTaiMinusUtcAt1972Sec
        $leapOpinionLine = "- leap seconds ($leapSecondsInsertedCount so far, since 1972)"
    } else {
        $atomsLineText = "-- ($($taiResult.reason))"
        $leapOpinionLine = '- leap seconds (-- table expired)'
    }

    if ($ttResult.valid -and $j2000Result.valid) {
        $ttTimestampText = Format-TimeScaleTimestamp -DateTime $ttResult.ttDateTime -UncertaintySec $numericUncertaintySec -Suffix ' TT'
        if ($null -ne $numericUncertaintySec) {
            $j2000ValueText = Format-TimeScaleDecimal -Value $j2000Result.j2000Day -Uncertainty $j2000Result.uncertaintyDays -MaxDecimals 9 -Signed
            $j2000UncText = Format-TimeScaleDecimal -Value $j2000Result.uncertaintyDays -Uncertainty $j2000Result.uncertaintyDays -MaxDecimals 9
            $astronomersLineText = "$ttTimestampText $plusMinusGlyph $uncertaintySecText s (J2000 $j2000ValueText $plusMinusGlyph $j2000UncText d)"
        } else {
            $j2000WholeDays = [int64][Math]::Floor($j2000Result.j2000Day)
            $j2000WholeText = $j2000WholeDays.ToString('0', $invariantCulture)
            $j2000SignPrefix = ''
            if ($j2000WholeDays -ge 0) {
                $j2000SignPrefix = '+'
            }
            $astronomersLineText = "$ttTimestampText $plusMinusGlyph -- (J2000 $j2000SignPrefix$j2000WholeText d $plusMinusGlyph --)"
        }
    } else {
        $astronomersLineText = "-- ($($ttResult.reason))"
    }

    if ($tcbResult.valid) {
        $tcbTimestampText = Format-TimeScaleTimestamp -DateTime $tcbResult.tcbDateTime -UncertaintySec $tcbResult.uncertaintySec -Suffix ' TCB'
        if ($null -ne $numericUncertaintySec) {
            $tcbUncText = Format-TimeScaleDecimal -Value $tcbResult.uncertaintySec -Uncertainty $tcbResult.uncertaintySec -MaxDecimals 6
            $tcbDiffText = Format-TimeScaleDecimal -Value $tcbResult.tcbMinusTtSeconds -Uncertainty $tcbResult.uncertaintySec -MaxDecimals 6 -Signed
            $sunFreeLineText = "$tcbTimestampText $plusMinusGlyph $tcbUncText s ($tcbDiffText s ahead of TT)"
        } else {
            $tcbWholeDiff = [int64][Math]::Round($tcbResult.tcbMinusTtSeconds, 0, [System.MidpointRounding]::AwayFromZero)
            $tcbDiffWholeText = $tcbWholeDiff.ToString('0', $invariantCulture)
            $tcbSignPrefix = ''
            if ([double]$tcbResult.tcbMinusTtSeconds -ge 0.0) {
                $tcbSignPrefix = '+'
            }
            $sunFreeLineText = "$tcbTimestampText $plusMinusGlyph -- ($tcbSignPrefix$tcbDiffWholeText s ahead of TT)"
        }
    } else {
        $sunFreeLineText = "-- ($($tcbResult.reason))"
    }

    if ($caesiumResult.valid) {
        # The count is TAI seconds since J2000 x 9 192 631 770, i.e. waves counted on Earth's atomic
        # clocks, not on TCB; say so on the line so it does not read as derived from the row above.
        $caesiumLineText = "$($caesiumResult.formattedValue) $plusMinusGlyph $($caesiumResult.formattedUncertainty) (TAI s since J2000 x 9 192 631 770)"
    } else {
        $caesiumLineText = "-- ($($caesiumResult.reason))"
    }

    $stairRows = @(
        [ordered]@{
            id           = 'wall'
            label        = 'wall'
            text         = $wallLineText
            provenance   = 'C'
            opinionAfter = '- your time zone'
        },
        [ordered]@{
            id           = 'world'
            label        = 'world'
            text         = $worldLineText
            provenance   = $UtcProvenance
            opinionAfter = '- months and years'
        },
        [ordered]@{
            id           = 'day-count'
            label        = 'day count'
            text         = $dayCountLineText
            provenance   = 'C'
            opinionAfter = $leapOpinionLine
        },
        [ordered]@{
            id           = 'atoms'
            label        = 'atoms'
            text         = $atomsLineText
            provenance   = 'S'
            opinionAfter = '+ 32.184 s, so TT carries on from the old ephemeris time'
        },
        [ordered]@{
            id           = 'astronomers'
            label        = 'astronomers'
            text         = $astronomersLineText
            provenance   = 'C'
            opinionAfter = "- the solar system's gravity and Earth's motion around the Sun"
        },
        [ordered]@{
            id           = 'sun-free'
            label        = 'sun-free'
            text         = $sunFreeLineText
            provenance   = 'C'
            opinionAfter = '- every human unit (back to TAI: count the caesium waves)'
        },
        [ordered]@{
            id           = 'caesium'
            label        = 'caesium'
            text         = $caesiumLineText
            provenance   = 'C'
            opinionAfter = ''
        }
    )

    $readingsList = New-Object System.Collections.Generic.List[object]
    if ($null -ne $numericUncertaintySec) {
        $readingUncertainty = $numericUncertaintySec
        $worldNote = "$AgeSeconds s ago"
    } else {
        $readingUncertainty = '--'
        $worldNote = $UncertaintyReason
    }

    $readingsList.Add((New-TangoReading `
        -Key 'wall' `
        -Value $wallTimestampText `
        -Uncertainty $readingUncertainty `
        -Provenance 'C' `
        -Inputs @('world_utc', 'timezone') `
        -Source 'dotnet:TimeZoneInfo' `
        -ObservedAtUtc $observedDateTime `
        -Note $TimeZoneLabel))

    $readingsList.Add((New-TangoReading `
        -Key 'world' `
        -Value $worldTimestampText `
        -Uncertainty $readingUncertainty `
        -Provenance $UtcProvenance `
        -Source $UtcSource `
        -ObservedAtUtc $observedDateTime `
        -ValiditySeconds 10 `
        -Note $worldNote))

    if ($null -ne $numericUncertaintySec) {
        $readingsList.Add((New-TangoReading `
            -Key 'julian date' `
            -Value ([double]$julianDateResult.julianDate) `
            -Unit 'd' `
            -Uncertainty ([double]$julianDateResult.uncertaintyDays) `
            -Provenance 'C' `
            -Inputs @('world_utc', 'j2000_jd') `
            -Source 'iau:sofa-jd' `
            -ObservedAtUtc $observedDateTime))

        $readingsList.Add((New-TangoReading `
            -Key 'earth turns' `
            -Value ([double]$eraResult.turnsSinceJ2000) `
            -Unit 'turns' `
            -Uncertainty ([double]$eraResult.uncertaintyTurns) `
            -Provenance 'C' `
            -Inputs @('world_utc', 'ut1_equals_utc', 'dut1_bound_0.9s') `
            -Source 'iau:2000-era' `
            -ObservedAtUtc $observedDateTime `
            -Note 'UT1 = UTC; |DUT1| < 0.9 s in +-'))
    } else {
        $jdOfflineString = "JD $([int64][Math]::Floor($julianDateResult.julianDate))"
        $readingsList.Add((New-TangoReading `
            -Key 'julian date' `
            -Value $jdOfflineString `
            -Uncertainty '--' `
            -Provenance 'C' `
            -Inputs @('world_utc', 'j2000_jd') `
            -Source 'iau:sofa-jd' `
            -ObservedAtUtc $observedDateTime `
            -Note $UncertaintyReason))

        $eraOfflineString = "$([int64][Math]::Floor($eraResult.turnsSinceJ2000)) turns"
        $readingsList.Add((New-TangoReading `
            -Key 'earth turns' `
            -Value $eraOfflineString `
            -Uncertainty '--' `
            -Provenance 'C' `
            -Inputs @('world_utc', 'ut1_equals_utc') `
            -Source 'iau:2000-era' `
            -ObservedAtUtc $observedDateTime `
            -Note "UT1 = UTC ($UncertaintyReason)"))
    }

    if ($taiResult.valid) {
        $readingsList.Add((New-TangoReading `
            -Key 'tai - utc' `
            -Value ([int]$taiResult.taiMinusUtcSeconds) `
            -Unit 's' `
            -Provenance 'S' `
            -Source $taiResult.source `
            -ObservedAtUtc $taiResult.tableIssuedUtc `
            -Note $taiResult.tableAgeText))

        $taiReadingText = Format-TimeScaleTimestamp -DateTime $taiResult.taiDateTime -UncertaintySec $numericUncertaintySec -Suffix ' TAI'
        $readingsList.Add((New-TangoReading `
            -Key 'atoms (TAI)' `
            -Value $taiReadingText `
            -Uncertainty $readingUncertainty `
            -Provenance 'S' `
            -Source $taiResult.source `
            -ObservedAtUtc $taiResult.tableIssuedUtc `
            -Note $taiResult.tableAgeText))
    } else {
        $readingsList.Add((New-TangoReading `
            -Key 'tai - utc' `
            -Value $null `
            -Provenance 'S' `
            -Source $taiResult.source `
            -ObservedAtUtc $taiResult.tableIssuedUtc `
            -Reason $taiResult.reason))

        $readingsList.Add((New-TangoReading `
            -Key 'atoms (TAI)' `
            -Value $null `
            -Provenance 'S' `
            -Source $taiResult.source `
            -ObservedAtUtc $taiResult.tableIssuedUtc `
            -Reason $taiResult.reason))
    }

    if ($ttResult.valid -and $j2000Result.valid) {
        $ttReadingText = Format-TimeScaleTimestamp -DateTime $ttResult.ttDateTime -UncertaintySec $numericUncertaintySec -Suffix ' TT'
        $readingsList.Add((New-TangoReading `
            -Key 'astronomers (TT)' `
            -Value $ttReadingText `
            -Uncertainty $readingUncertainty `
            -Provenance 'C' `
            -Inputs @('tai', 'tt_minus_tai_32.184s') `
            -Source 'iau:2000-b1.9' `
            -ObservedAtUtc $observedDateTime `
            -Note 'TT = TAI + 32.184 s defined'))

        if ($null -ne $numericUncertaintySec) {
            $readingsList.Add((New-TangoReading `
                -Key 'j2000 day' `
                -Value ([double]$j2000Result.j2000Day) `
                -Unit 'd' `
                -Uncertainty ([double]$j2000Result.uncertaintyDays) `
                -Provenance 'C' `
                -Inputs @('tt', 'j2000_epoch') `
                -Source 'iau:sofa-j2000' `
                -ObservedAtUtc $observedDateTime))
        } else {
            $j2000WholeInteger = [int64][Math]::Floor($j2000Result.j2000Day)
            $readingsList.Add((New-TangoReading `
                -Key 'j2000 day' `
                -Value ("$j2000WholeInteger d") `
                -Uncertainty '--' `
                -Provenance 'C' `
                -Inputs @('tt', 'j2000_epoch') `
                -Source 'iau:sofa-j2000' `
                -ObservedAtUtc $observedDateTime `
                -Note $UncertaintyReason))
        }
    } else {
        $readingsList.Add((New-TangoReading `
            -Key 'astronomers (TT)' `
            -Value $null `
            -Provenance 'C' `
            -Inputs @('tai', 'tt_minus_tai_32.184s') `
            -Source 'iau:2000-b1.9' `
            -ObservedAtUtc $observedDateTime `
            -Reason $ttResult.reason))

        $readingsList.Add((New-TangoReading `
            -Key 'j2000 day' `
            -Value $null `
            -Provenance 'C' `
            -Inputs @('tt', 'j2000_epoch') `
            -Source 'iau:sofa-j2000' `
            -ObservedAtUtc $observedDateTime `
            -Reason $j2000Result.reason))
    }

    if ($tcbResult.valid) {
        if ($null -ne $numericUncertaintySec) {
            $readingsList.Add((New-TangoReading `
                -Key 'sun-free (TCB - TT)' `
                -Value ([double]$tcbResult.tcbMinusTtSeconds) `
                -Unit 's' `
                -Uncertainty ([double]$tcbResult.uncertaintySec) `
                -Provenance 'C' `
                -Inputs @('tt', 'iau_2006_b3_lb', 'iau_2006_b3_t0') `
                -Source 'iau:2006-b3' `
                -ObservedAtUtc $observedDateTime `
                -Note 'defined IAU 2006 B3'))
        } else {
            $tcbOfflineText = Format-TimeScaleTimestamp -DateTime $tcbResult.tcbDateTime -UncertaintySec $null -Suffix ' TCB'
            $readingsList.Add((New-TangoReading `
                -Key 'sun-free (TCB - TT)' `
                -Value $tcbOfflineText `
                -Uncertainty '--' `
                -Provenance 'C' `
                -Inputs @('tt', 'iau_2006_b3_lb', 'iau_2006_b3_t0') `
                -Source 'iau:2006-b3' `
                -ObservedAtUtc $observedDateTime `
                -Note 'defined IAU 2006 B3'))
        }
    } else {
        $readingsList.Add((New-TangoReading `
            -Key 'sun-free (TCB - TT)' `
            -Value $null `
            -Provenance 'C' `
            -Inputs @('tt', 'iau_2006_b3_lb', 'iau_2006_b3_t0') `
            -Source 'iau:2006-b3' `
            -ObservedAtUtc $observedDateTime `
            -Reason $tcbResult.reason))
    }

    if ($caesiumResult.valid) {
        $readingsList.Add((New-TangoReading `
            -Key 'caesium count' `
            -Value $caesiumResult.formattedValue `
            -Uncertainty $caesiumResult.formattedUncertainty `
            -Provenance 'C' `
            -Inputs @('utc_seconds_since_j2000', 'leap_seconds_since_j2000', 'si_caesium_9192631770hz') `
            -Source 'bipm:si-second' `
            -ObservedAtUtc $observedDateTime `
            -Note 'since J2000'))
    } else {
        $readingsList.Add((New-TangoReading `
            -Key 'caesium count' `
            -Value $null `
            -Provenance 'C' `
            -Inputs @('utc_seconds_since_j2000', 'leap_seconds_since_j2000', 'si_caesium_9192631770hz') `
            -Source 'bipm:si-second' `
            -ObservedAtUtc $observedDateTime `
            -Reason $caesiumResult.reason))
    }

    return [ordered]@{
        utcIso            = $utcDateTime.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', $invariantCulture)
        uncertaintySec    = $numericUncertaintySec
        uncertaintyReason = $UncertaintyReason
        localOffset       = $localOffsetText
        timeZone          = $TimeZoneLabel
        julianDate        = $julianDateResult
        era               = $eraResult
        tai               = $taiResult
        tt                = $ttResult
        j2000Day          = $j2000Result
        tcb               = $tcbResult
        caesium           = $caesiumResult
        stair             = $stairRows
        readings          = $readingsList.ToArray()
    }
}
