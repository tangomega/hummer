<#
Script: shared/Ladder.ps1
What it does:
  Provides pure, offline calculations for "the ladder" (25 time units from yocto
  to the age of the universe) and the "all of time" log ruler, including:
    - 8 sub-second unit counts derived dynamically from live +- uncertainty
    - the second and 9 wall-clock calendar rungs counted from local midnight
    - NOAA Global Monitoring Laboratory solar sunrise/sunset (Kansas City stand-in)
    - Jean Meeus chapter 49 lunar age / next new moon and chapter 27 next solstice
    - ISO 8601 week dates and Gregorian ordinal decade/century/millennium spans
    - 7 rock and cosmos rungs loaded from shared/data/ladder-rungs.json
    - handover detection and the 1 ys .. universe log ruler
Inputs:
  UTC [DateTime], LocalUtcOffset [TimeSpan], live +- UncertaintySec [double or null],
  optional TT-UTC offset [double s], and shared/data/ladder-rungs.json.
Outputs:
  Ordered ladder hashtable containing all 25 rungs, shorter/longer slices, handover
  metadata, allOfTime log-ruler model, and TangoLint-clean TangoReading records.
Units:
  Durations in seconds (s), days (d), years (yr), millions of years (Ma), and
  billions of years (Ga); solar/lunar tolerances in minutes (min); angles in degrees.
Compatibility:
  Strictly read-only and 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7.
#>

if (-not (Get-Command New-TangoReading -ErrorAction SilentlyContinue)) {
    $tangoShellScriptPath = Join-Path $PSScriptRoot 'TangoShell.ps1'
    . $tangoShellScriptPath
}
if (-not (Get-Command ConvertTo-TimeScaleUtcDateTime -ErrorAction SilentlyContinue)) {
    $timeScalesScriptPath = Join-Path $PSScriptRoot 'TimeScales.ps1'
    . $timeScalesScriptPath
}

$Script:LadderDir = $PSScriptRoot
$Script:LadderDefaultDataPath = Join-Path (Join-Path $PSScriptRoot 'data') 'ladder-rungs.json'

# Exact SI/astronomical day and Julian-year conversion constants.
# Source: IAU 1976 / BIPM SI day = 86400 s; Julian year = 365.25 d = 31557600 s.
$Script:LadderSecondsPerMinute = 60.0
$Script:LadderSecondsPerHour = 3600.0
$Script:LadderSecondsPerDay = 86400.0
$Script:LadderSecondsPerWeek = 604800.0
$Script:LadderDaysPerJulianYear = 365.25
$Script:LadderSecondsPerJulianYear = 31557600.0
$Script:LadderDegreesToRadians = [Math]::PI / 180.0
$Script:LadderRadiansToDegrees = 180.0 / [Math]::PI

# Standard apparent zenith angle at sunrise/sunset (90 deg 50 arcmin = 90.833 deg),
# accounting for 34 arcmin atmospheric refraction and 16 arcmin solar semi-diameter.
# Source: NOAA Global Monitoring Laboratory Solar Calculation Details.
$Script:LadderNoaaSunriseZenithDeg = 90.833

# Julian Day of Unix epoch (1970-01-01T00:00:00Z = JD 2440587.5) and J2000.0 (2451545.0).
# Source: IAU SOFA time conventions.
$Script:LadderUnixEpochJd = 2440587.5
$Script:LadderUnixEpochUtc = New-Object DateTime(1970, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)

# Sub-second SI prefixes ordered top-to-bottom for the "shorter" view (yocto at top, milli above second).
# Source: BIPM SI Brochure, 9th edition (2019), section 3 (SI prefixes).
$Script:LadderSubSecondUnits = @(
    [ordered]@{ id = 'yocto'; name = 'yoctosecond'; symbol = 'ys'; exponent = 24; unitSeconds = 1e-24; keeper = 'SI prefix (10^-24 s)' },
    [ordered]@{ id = 'zepto'; name = 'zeptosecond'; symbol = 'zs'; exponent = 21; unitSeconds = 1e-21; keeper = 'SI prefix (10^-21 s)' },
    [ordered]@{ id = 'atto';  name = 'attosecond';  symbol = 'as'; exponent = 18; unitSeconds = 1e-18; keeper = 'SI prefix (10^-18 s)' },
    [ordered]@{ id = 'femto'; name = 'femtosecond'; symbol = 'fs'; exponent = 15; unitSeconds = 1e-15; keeper = 'SI prefix (10^-15 s)' },
    [ordered]@{ id = 'pico';  name = 'picosecond';  symbol = 'ps'; exponent = 12; unitSeconds = 1e-12; keeper = 'SI prefix (10^-12 s)' },
    [ordered]@{ id = 'nano';  name = 'nanosecond';  symbol = 'ns'; exponent = 9;  unitSeconds = 1e-9;  keeper = 'SI prefix (10^-9 s)' },
    [ordered]@{ id = 'micro'; name = 'microsecond'; symbol = 'us'; exponent = 6;  unitSeconds = 1e-6;  keeper = 'SI prefix (10^-6 s)' },
    [ordered]@{ id = 'milli'; name = 'millisecond'; symbol = 'ms'; exponent = 3;  unitSeconds = 1e-3;  keeper = 'SI prefix (10^-3 s)' }
)

function Get-LadderRungsData {
    <#
    What it does:
      Loads and validates the offline rock, cosmos, stand-in location, and all-of-time
      reference file from shared/data/ladder-rungs.json.
    Inputs:
      DataPath [string] - optional override path to ladder-rungs.json.
    Outputs:
      Deserialized JSON object containing solarStandIn, allOfTimeBounds, and rungs.
    Units:
      Geologic and cosmic ages in years (b2k), Ma (10^6 yr), or Ga (10^9 yr).
    #>
    param([string]$DataPath = '')

    $resolvedDataPath = if ([string]::IsNullOrWhiteSpace($DataPath)) {
        $Script:LadderDefaultDataPath
    } else {
        $DataPath
    }
    if (-not (Test-Path -LiteralPath $resolvedDataPath)) {
        throw "Ladder data file not found: $resolvedDataPath"
    }
    $rawJsonText = [System.IO.File]::ReadAllText($resolvedDataPath, [System.Text.Encoding]::UTF8)
    $parsedData = $rawJsonText | ConvertFrom-Json
    if ($null -eq $parsedData.rungs -or @($parsedData.rungs).Count -eq 0) {
        throw "Ladder data file contains no rungs: $resolvedDataPath"
    }
    return $parsedData
}

function ConvertFrom-LadderUtcToJulianDay {
    <#
    What it does:
      Converts a UTC DateTime into astronomical Julian Day (JD) using exact Unix-epoch offset.
    Inputs:
      Utc [DateTime] - timestamp in UTC.
    Outputs:
      [double] Julian Day (days).
    Units:
      Days (d).
    #>
    param([Parameter(Mandatory = $true)][DateTime]$Utc)

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    $daysSinceUnixEpoch = ($utcDateTime - $Script:LadderUnixEpochUtc).TotalDays
    return $Script:LadderUnixEpochJd + $daysSinceUnixEpoch
}

function ConvertFrom-LadderJdeToUtc {
    <#
    What it does:
      Converts an astronomical ephemeris Julian Day (JDE in TT/TDT) into UTC DateTime
      by subtracting the dynamical-time offset (TT - UTC).
    Inputs:
      Jde [double] - Julian Ephemeris Day in Terrestrial Time (TT).
      TtMinusUtcSeconds [double] - TT - UTC offset in seconds (default 69.184 s for 2026).
    Outputs:
      [DateTime] UTC timestamp.
    Units:
      JDE in days (d); TtMinusUtcSeconds in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)][double]$Jde,
        [double]$TtMinusUtcSeconds = 69.184
    )

    $ttDaysSinceUnixEpoch = $Jde - $Script:LadderUnixEpochJd
    $ttDateTime = $Script:LadderUnixEpochUtc.AddDays($ttDaysSinceUnixEpoch)
    $ttShiftTicks = [int64][Math]::Round(
        $TtMinusUtcSeconds * [double]$Script:TimeScaleTicksPerSecond,
        0,
        [System.MidpointRounding]::AwayFromZero
    )
    return $ttDateTime.AddTicks(-1L * $ttShiftTicks)
}

function Format-LadderCountInUncertainty {
    <#
    What it does:
      Computes how many copies of a sub-second unit fit inside the live +- uncertainty
      (e.g. at +- 0.02 s: 20 ms, 2 x 10^4 us, 2 x 10^7 ns, ..., 2 x 10^22 ys).
    Inputs:
      UncertaintySec [double] - positive live uncertainty in seconds (s).
      Exponent [int] - negative power-of-10 magnitude of the unit (3 for ms .. 24 for ys).
      UnitSymbol [string] - ASCII unit symbol ('ms', 'us', 'ns', 'ps', 'fs', 'as', 'zs', 'ys').
    Outputs:
      [string] formatted unit count within live +-.
    Units:
      Count of sub-second units per live +- interval.
    #>
    param(
        [Parameter(Mandatory = $true)][double]$UncertaintySec,
        [Parameter(Mandatory = $true)][int]$Exponent,
        [Parameter(Mandatory = $true)][string]$UnitSymbol
    )

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $unitCount = $UncertaintySec * [Math]::Pow(10.0, [double]$Exponent)

    if ($unitCount -lt 1000.0) {
        if ($unitCount -ge 10.0) {
            $roundedCount = [Math]::Round($unitCount, 0, [System.MidpointRounding]::AwayFromZero)
            return "$($roundedCount.ToString('0', $invariantCulture)) $UnitSymbol"
        }
        $roundedSmall = [Math]::Round($unitCount, 1, [System.MidpointRounding]::AwayFromZero)
        return "$($roundedSmall.ToString('0.#', $invariantCulture)) $UnitSymbol"
    }

    $powerExponent = [int][Math]::Floor([Math]::Log10($unitCount))
    $mantissaValue = $unitCount / [Math]::Pow(10.0, [double]$powerExponent)
    $roundedMantissa = [Math]::Round($mantissaValue, 1, [System.MidpointRounding]::AwayFromZero)
    # Carry mantissa 10.0 cleanly into 1 x 10^(exponent+1).
    if ($roundedMantissa -ge 10.0) {
        $roundedMantissa = 1.0
        $powerExponent++
    }
    $mantissaText = $roundedMantissa.ToString('0.#', $invariantCulture)
    return "$mantissaText x 10^$powerExponent $UnitSymbol"
}

function Format-LadderPercent {
    <#
    What it does:
      Formats a percentage value to match the precision supported by UncertaintyPercent,
      or rounds to whole percent when no live uncertainty is available (offline).
    Inputs:
      Percent [double or null] - percentage elapsed (0..100).
      UncertaintyPercent [double or null] - +- uncertainty in percentage points.
      TargetDecimals [int] - desired display decimals when supported by UncertaintyPercent.
    Outputs:
      [string] formatted percentage ending in ' %', or '--' when Percent is null.
    Units:
      Percent (%).
    #>
    param(
        $Percent,
        $UncertaintyPercent = $null,
        [int]$TargetDecimals = 2
    )

    if ($null -eq $Percent) {
        return '--'
    }

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $percentValue = [double]$Percent

    if ($null -eq $UncertaintyPercent -or ($UncertaintyPercent -is [string]) -or [double]$UncertaintyPercent -le 0.0) {
        # Without numeric uncertainty, degrade fractional percentages to whole digits rather than inventing decimals.
        $wholePercent = [Math]::Round($percentValue, 0, [System.MidpointRounding]::AwayFromZero)
        return "$($wholePercent.ToString('0', $invariantCulture)) %"
    }

    $supportedDecimals = Get-TimeScaleDecimalPlaces -Uncertainty ([double]$UncertaintyPercent) -MaxDecimals 6
    $displayDecimals = [Math]::Min($TargetDecimals, $supportedDecimals)
    if ($displayDecimals -lt 0) {
        $displayDecimals = 0
    }
    $roundedPercent = [Math]::Round($percentValue, $displayDecimals, [System.MidpointRounding]::AwayFromZero)
    if ($displayDecimals -eq 0) {
        $formatPattern = '0'
    } else {
        $formatPattern = '0.' + ('0' * $displayDecimals)
    }
    return "$($roundedPercent.ToString($formatPattern, $invariantCulture)) %"
}

function Get-LadderIsoWeekInfo {
    <#
    What it does:
      Computes ISO 8601 week-year, week number, day-of-week (Monday = 1 .. Sunday = 7),
      Monday 00:00 local start boundary, and formatted tag (e.g. '2026-W50-5').
    Inputs:
      LocalDateTime [DateTime] - local wall-clock timestamp.
    Outputs:
      Ordered hashtable with isoYear, isoWeek, isoDayOfWeek, weekStartLocal, weekEndLocal, label.
    Units:
      Days and ISO ordinal week numbers (1..53).
    #>
    param([Parameter(Mandatory = $true)][DateTime]$LocalDateTime)

    # Convert .NET DayOfWeek (Sunday=0..Saturday=6) to ISO 8601 (Monday=1..Sunday=7).
    $dotNetDay = [int]$LocalDateTime.DayOfWeek
    if ($dotNetDay -eq 0) {
        $isoDayOfWeek = 7
    } else {
        $isoDayOfWeek = $dotNetDay
    }

    # ISO 8601 rule: a week belongs to the calendar year containing its Thursday (day 4).
    $localMidnight = $LocalDateTime.Date
    $thursdayDate = $localMidnight.AddDays(4 - $isoDayOfWeek)
    $isoYear = $thursdayDate.Year
    $isoYearFirstDay = New-Object DateTime($isoYear, 1, 1, 0, 0, 0, $LocalDateTime.Kind)
    $daysIntoIsoYear = ($thursdayDate - $isoYearFirstDay).TotalDays
    $isoWeek = [int][Math]::Floor($daysIntoIsoYear / 7.0) + 1

    $weekStartLocal = $localMidnight.AddDays(-1 * ($isoDayOfWeek - 1))
    $weekEndLocal = $weekStartLocal.AddDays(7)
    $formattedLabel = "{0:D4}-W{1:D2}-{2}" -f $isoYear, $isoWeek, $isoDayOfWeek

    return [ordered]@{
        isoYear        = $isoYear
        isoWeek        = $isoWeek
        isoDayOfWeek   = $isoDayOfWeek
        weekStartLocal = $weekStartLocal
        weekEndLocal   = $weekEndLocal
        label          = $formattedLabel
    }
}

function Get-LadderNoaaSolarEventMinutes {
    <#
    What it does:
      Evaluates one iteration of the NOAA solar equations for sunrise or sunset in
      UTC minutes past 00:00 UTC on the given Julian Day.
    Inputs:
      JulianDay0Utc [double] - Julian Day at 00:00 UTC for the target date.
      LatitudeDeg [double] - observer latitude in decimal degrees (+North).
      LongitudeDeg [double] - observer longitude in decimal degrees (+East, -West).
      IsSunrise [bool] - $true for sunrise, $false for sunset.
    Outputs:
      Ordered hashtable with valid [bool], utcMinutes [double], and reason [string].
    Units:
      Angles in degrees/radians; time in minutes (min).
    #>
    param(
        [Parameter(Mandatory = $true)][double]$JulianDay0Utc,
        [Parameter(Mandatory = $true)][double]$LatitudeDeg,
        [Parameter(Mandatory = $true)][double]$LongitudeDeg,
        [Parameter(Mandatory = $true)][bool]$IsSunrise
    )

    $degToRad = $Script:LadderDegreesToRadians
    $radToDeg = $Script:LadderRadiansToDegrees

    # Julian centuries from J2000.0 (JD 2451545.0). Source: NOAA Solar Calculation Details.
    $julianCenturyT = ($JulianDay0Utc - 2451545.0) / 36525.0

    # Geometric mean longitude of the Sun (deg), wrapped into [0, 360).
    $geomMeanLongDeg = (280.46646 + $julianCenturyT * (36000.76983 + $julianCenturyT * 0.0003032)) % 360.0
    if ($geomMeanLongDeg -lt 0.0) {
        $geomMeanLongDeg += 360.0
    }

    # Geometric mean anomaly of the Sun (deg).
    $geomMeanAnomDeg = 357.52911 + $julianCenturyT * (35999.05029 - 0.0001537 * $julianCenturyT)
    $geomMeanAnomRad = $geomMeanAnomDeg * $degToRad

    # Eccentricity of Earth's orbit (dimensionless).
    $earthEccentricity = 0.016708634 - $julianCenturyT * (0.000042037 + 0.0000001267 * $julianCenturyT)

    # Sun equation of center (deg), true longitude, and apparent longitude (aberration + nutation).
    $sunEqOfCenterDeg = ([Math]::Sin($geomMeanAnomRad) * (1.914602 - $julianCenturyT * (0.004817 + 0.000014 * $julianCenturyT))) +
        ([Math]::Sin(2.0 * $geomMeanAnomRad) * (0.019993 - 0.000101 * $julianCenturyT)) +
        ([Math]::Sin(3.0 * $geomMeanAnomRad) * 0.000289)
    $sunTrueLongDeg = $geomMeanLongDeg + $sunEqOfCenterDeg
    $lunarNodeOmegaDeg = 125.04 - 1934.136 * $julianCenturyT
    $sunAppLongDeg = $sunTrueLongDeg - 0.00569 - 0.00478 * [Math]::Sin($lunarNodeOmegaDeg * $degToRad)

    # Mean obliquity of the ecliptic (Meeus 22.2) corrected for nutation.
    $meanObliqArcsec = 21.448 - $julianCenturyT * (46.8150 + $julianCenturyT * (0.00059 - $julianCenturyT * 0.001813))
    $meanObliqDeg = 23.0 + (26.0 + ($meanObliqArcsec / 60.0)) / 60.0
    $obliqCorrDeg = $meanObliqDeg + 0.00256 * [Math]::Cos($lunarNodeOmegaDeg * $degToRad)

    $obliqCorrRad = $obliqCorrDeg * $degToRad
    $sunAppLongRad = $sunAppLongDeg * $degToRad
    $declinationRad = [Math]::Asin([Math]::Sin($obliqCorrRad) * [Math]::Sin($sunAppLongRad))

    # Equation of time in minutes of time (NOAA formula).
    $varY = [Math]::Tan($obliqCorrRad / 2.0) * [Math]::Tan($obliqCorrRad / 2.0)
    $geomMeanLongRad = $geomMeanLongDeg * $degToRad
    $eqOfTimeMinutes = 4.0 * $radToDeg * (
        ($varY * [Math]::Sin(2.0 * $geomMeanLongRad)) -
        (2.0 * $earthEccentricity * [Math]::Sin($geomMeanAnomRad)) +
        (4.0 * $earthEccentricity * $varY * [Math]::Sin($geomMeanAnomRad) * [Math]::Cos(2.0 * $geomMeanLongRad)) -
        (0.5 * $varY * $varY * [Math]::Sin(4.0 * $geomMeanLongRad)) -
        (1.25 * $earthEccentricity * $earthEccentricity * [Math]::Sin(2.0 * $geomMeanAnomRad))
    )

    # Hour angle at apparent zenith 90.833 deg (refraction + solar disc radius).
    $latitudeRad = $LatitudeDeg * $degToRad
    $zenithRad = $Script:LadderNoaaSunriseZenithDeg * $degToRad
    $cosHourAngle = ([Math]::Cos($zenithRad) / ([Math]::Cos($latitudeRad) * [Math]::Cos($declinationRad))) -
        ([Math]::Tan($latitudeRad) * [Math]::Tan($declinationRad))

    if ($cosHourAngle -gt 1.0) {
        return [ordered]@{ valid = $false; utcMinutes = $null; reason = 'polar night (sun stays below horizon)' }
    }
    if ($cosHourAngle -lt -1.0) {
        return [ordered]@{ valid = $false; utcMinutes = $null; reason = 'polar day (sun stays above horizon)' }
    }

    $hourAngleDeg = [Math]::Acos($cosHourAngle) * $radToDeg
    if ($IsSunrise) {
        $signedHourAngleDeg = $hourAngleDeg
    } else {
        $signedHourAngleDeg = -1.0 * $hourAngleDeg
    }

    # NOAA UTC event time in minutes: 720 - 4 * (longitudeDeg + hourAngleDeg) - eqOfTime.
    $utcEventMinutes = 720.0 - 4.0 * ($LongitudeDeg + $signedHourAngleDeg) - $eqOfTimeMinutes
    return [ordered]@{ valid = $true; utcMinutes = $utcEventMinutes; reason = '' }
}

function Get-LadderNoaaSunriseSunset {
    <#
    What it does:
      Computes sunrise and sunset in local wall time for a date and geographic coordinate
      using the NOAA Global Monitoring Laboratory solar algorithm with two-pass refinement.
    Inputs:
      LocalDate [DateTime] - local calendar date.
      LatitudeDeg [double] - latitude in degrees (+North).
      LongitudeDeg [double] - longitude in degrees (+East, -West).
      UtcOffset [TimeSpan] - local timezone offset from UTC.
    Outputs:
      Ordered hashtable with valid, sunriseLocal, sunsetLocal, sunriseText, sunsetText,
      uncertaintyMinutes (2), provenance ('C'), and reason.
    Units:
      Angles in degrees; uncertainty in minutes (2 min).
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$LocalDate,
        [Parameter(Mandatory = $true)][double]$LatitudeDeg,
        [Parameter(Mandatory = $true)][double]$LongitudeDeg,
        [Parameter(Mandatory = $true)][TimeSpan]$UtcOffset
    )

    $localMidnight = $LocalDate.Date
    $utcAnchor = [DateTime]::SpecifyKind($localMidnight.Subtract($UtcOffset), [DateTimeKind]::Utc)
    $utcNoonGuess = $utcAnchor.AddHours(12)
    $julianDayBase = ConvertFrom-LadderUtcToJulianDay -Utc $utcNoonGuess

    # First pass at approximate local noon; second pass evaluates solar longitude at the event instant.
    $sunrisePass1 = Get-LadderNoaaSolarEventMinutes -JulianDay0Utc $julianDayBase -LatitudeDeg $LatitudeDeg -LongitudeDeg $LongitudeDeg -IsSunrise $true
    $sunsetPass1 = Get-LadderNoaaSolarEventMinutes -JulianDay0Utc $julianDayBase -LatitudeDeg $LatitudeDeg -LongitudeDeg $LongitudeDeg -IsSunrise $false

    if (-not $sunrisePass1.valid -or -not $sunsetPass1.valid) {
        $failureReason = if (-not $sunrisePass1.valid) { $sunrisePass1.reason } else { $sunsetPass1.reason }
        return [ordered]@{
            valid              = $false
            sunriseLocal       = $null
            sunsetLocal        = $null
            sunriseText        = '--'
            sunsetText         = '--'
            uncertaintyMinutes = 2
            provenance         = 'C'
            reason             = $failureReason
        }
    }

    $utcDateMidnight = New-Object DateTime($utcNoonGuess.Year, $utcNoonGuess.Month, $utcNoonGuess.Day, 0, 0, 0, [DateTimeKind]::Utc)
    $julianDayMidnight = ConvertFrom-LadderUtcToJulianDay -Utc $utcDateMidnight

    $sunrisePass2 = Get-LadderNoaaSolarEventMinutes -JulianDay0Utc ($julianDayMidnight + ($sunrisePass1.utcMinutes / 1440.0)) -LatitudeDeg $LatitudeDeg -LongitudeDeg $LongitudeDeg -IsSunrise $true
    $sunsetPass2 = Get-LadderNoaaSolarEventMinutes -JulianDay0Utc ($julianDayMidnight + ($sunsetPass1.utcMinutes / 1440.0)) -LatitudeDeg $LatitudeDeg -LongitudeDeg $LongitudeDeg -IsSunrise $false

    if (-not $sunrisePass2.valid -or -not $sunsetPass2.valid) {
        $failureReason = if (-not $sunrisePass2.valid) { $sunrisePass2.reason } else { $sunsetPass2.reason }
        return [ordered]@{
            valid              = $false
            sunriseLocal       = $null
            sunsetLocal        = $null
            sunriseText        = '--'
            sunsetText         = '--'
            uncertaintyMinutes = 2
            provenance         = 'C'
            reason             = $failureReason
        }
    }

    $sunriseUtc = $utcDateMidnight.AddMinutes($sunrisePass2.utcMinutes)
    $sunsetUtc = $utcDateMidnight.AddMinutes($sunsetPass2.utcMinutes)
    $sunriseLocal = [DateTime]::SpecifyKind($sunriseUtc.Add($UtcOffset), [DateTimeKind]::Unspecified)
    $sunsetLocal = [DateTime]::SpecifyKind($sunsetUtc.Add($UtcOffset), [DateTimeKind]::Unspecified)

    # Round to nearest minute because NOAA solar refraction uncertainty is +- 2 minutes.
    $sunriseRounded = $sunriseLocal.AddSeconds(30)
    $sunsetRounded = $sunsetLocal.AddSeconds(30)
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture

    return [ordered]@{
        valid              = $true
        sunriseLocal       = $sunriseLocal
        sunsetLocal        = $sunsetLocal
        sunriseText        = $sunriseRounded.ToString('HH:mm', $invariantCulture)
        sunsetText         = $sunsetRounded.ToString('HH:mm', $invariantCulture)
        uncertaintyMinutes = 2
        provenance         = 'C'
        reason             = ''
    }
}

function Get-LadderMeeusNewMoonJde {
    <#
    What it does:
      Computes the Julian Ephemeris Day (JDE, TT) of the New Moon for integer lunation k
      (k = 0 is the New Moon of 2000 January 6) using Jean Meeus, Astronomical Algorithms
      (2nd ed.), chapter 49 (equations 49.1 - 49.7 and planetary terms A1..A14).
    Inputs:
      LunationK [int] - integer lunation index relative to 2000 January 6.
    Outputs:
      [double] Julian Ephemeris Day (JDE) in Terrestrial Time (TT).
    Units:
      Julian Ephemeris Days (d).
    #>
    param([Parameter(Mandatory = $true)][int]$LunationK)

    $degToRad = $Script:LadderDegreesToRadians
    $lunationFloat = [double]$LunationK
    # Equation 49.3: time T in Julian centuries since J2000.0 (synodic month = 29.530588861 d).
    $centuriesT = $lunationFloat / 1236.85
    $centuriesT2 = $centuriesT * $centuriesT
    $centuriesT3 = $centuriesT2 * $centuriesT
    $centuriesT4 = $centuriesT3 * $centuriesT

    # Equation 49.1: mean time of New Moon JDE0.
    $meanJde0 = 2451550.09766 +
        (29.530588861 * $lunationFloat) +
        (0.00015437 * $centuriesT2) -
        (0.000000150 * $centuriesT3) +
        (0.00000000073 * $centuriesT4)

    # Equations 49.4 - 49.7: Sun mean anomaly M, Moon mean anomaly M', Moon argument of latitude F, ascending node Omega.
    $eccentricityFactorE = 1.0 - (0.002516 * $centuriesT) - (0.0000074 * $centuriesT2)
    $eccentricityFactorE2 = $eccentricityFactorE * $eccentricityFactorE

    $sunAnomalyRad = (2.5534 + (29.10535670 * $lunationFloat) - (0.0000014 * $centuriesT2) - (0.00000011 * $centuriesT3)) * $degToRad
    $moonAnomalyRad = (201.5643 + (385.81693528 * $lunationFloat) + (0.0107582 * $centuriesT2) + (0.00001238 * $centuriesT3) - (0.000000058 * $centuriesT4)) * $degToRad
    $latitudeArgRad = (160.7108 + (390.67050284 * $lunationFloat) - (0.0016118 * $centuriesT2) - (0.00000227 * $centuriesT3) + (0.000000011 * $centuriesT4)) * $degToRad
    $nodeOmegaRad = (124.7746 - (1.56375588 * $lunationFloat) + (0.0020672 * $centuriesT2) + (0.00000215 * $centuriesT3)) * $degToRad

    # Meeus ch. 49 New Moon periodic correction table (25 terms; E multiplies terms with |i_M| = 1, E^2 with |i_M| = 2).
    $periodicSum = (-0.40720 * [Math]::Sin($moonAnomalyRad)) +
        (0.17241 * $eccentricityFactorE * [Math]::Sin($sunAnomalyRad)) +
        (0.01608 * [Math]::Sin(2.0 * $moonAnomalyRad)) +
        (0.01039 * [Math]::Sin(2.0 * $latitudeArgRad)) +
        (0.00739 * $eccentricityFactorE * [Math]::Sin($moonAnomalyRad - $sunAnomalyRad)) -
        (0.00514 * $eccentricityFactorE * [Math]::Sin($moonAnomalyRad + $sunAnomalyRad)) +
        (0.00208 * $eccentricityFactorE2 * [Math]::Sin(2.0 * $sunAnomalyRad)) -
        (0.00111 * [Math]::Sin($moonAnomalyRad - 2.0 * $latitudeArgRad)) -
        (0.00057 * [Math]::Sin($moonAnomalyRad + 2.0 * $latitudeArgRad)) +
        (0.00056 * $eccentricityFactorE * [Math]::Sin(2.0 * $moonAnomalyRad + $sunAnomalyRad)) -
        (0.00042 * [Math]::Sin(3.0 * $moonAnomalyRad)) +
        (0.00042 * $eccentricityFactorE * [Math]::Sin($sunAnomalyRad + 2.0 * $latitudeArgRad)) +
        (0.00038 * $eccentricityFactorE * [Math]::Sin($sunAnomalyRad - 2.0 * $latitudeArgRad)) -
        (0.00024 * $eccentricityFactorE * [Math]::Sin(2.0 * $moonAnomalyRad - $sunAnomalyRad)) -
        (0.00017 * [Math]::Sin($nodeOmegaRad)) -
        (0.00007 * [Math]::Sin($moonAnomalyRad + 2.0 * $sunAnomalyRad)) +
        (0.00004 * [Math]::Sin(2.0 * $moonAnomalyRad - 2.0 * $latitudeArgRad)) +
        (0.00004 * [Math]::Sin(3.0 * $sunAnomalyRad)) +
        (0.00003 * [Math]::Sin($moonAnomalyRad + $sunAnomalyRad - 2.0 * $latitudeArgRad)) +
        (0.00003 * [Math]::Sin(2.0 * $moonAnomalyRad + 2.0 * $latitudeArgRad)) -
        (0.00003 * [Math]::Sin($moonAnomalyRad + $sunAnomalyRad + 2.0 * $latitudeArgRad)) +
        (0.00003 * [Math]::Sin($moonAnomalyRad - $sunAnomalyRad + 2.0 * $latitudeArgRad)) -
        (0.00002 * [Math]::Sin($moonAnomalyRad - $sunAnomalyRad - 2.0 * $latitudeArgRad)) -
        (0.00002 * [Math]::Sin(3.0 * $moonAnomalyRad + $sunAnomalyRad)) +
        (0.00002 * [Math]::Sin(4.0 * $moonAnomalyRad))

    # Planetary arguments A1..A14 (Meeus ch. 49, page 351-352).
    $argA1Rad = (299.77 + 0.107408 * $lunationFloat - 0.009173 * $centuriesT2) * $degToRad
    $argA2Rad = (251.88 + 0.016321 * $lunationFloat) * $degToRad
    $argA3Rad = (251.83 + 26.651886 * $lunationFloat) * $degToRad
    $argA4Rad = (349.42 + 36.412478 * $lunationFloat) * $degToRad
    $argA5Rad = (84.66 + 18.206239 * $lunationFloat) * $degToRad
    $argA6Rad = (141.74 + 53.303771 * $lunationFloat) * $degToRad
    $argA7Rad = (207.14 + 2.453732 * $lunationFloat) * $degToRad
    $argA8Rad = (154.84 + 7.306860 * $lunationFloat) * $degToRad
    $argA9Rad = (34.52 + 27.261239 * $lunationFloat) * $degToRad
    $argA10Rad = (207.19 + 0.121824 * $lunationFloat) * $degToRad
    $argA11Rad = (291.34 + 1.844379 * $lunationFloat) * $degToRad
    $argA12Rad = (161.72 + 24.198154 * $lunationFloat) * $degToRad
    $argA13Rad = (239.56 + 25.513099 * $lunationFloat) * $degToRad
    $argA14Rad = (331.55 + 3.592518 * $lunationFloat) * $degToRad

    $planetarySum = (0.000325 * [Math]::Sin($argA1Rad)) +
        (0.000165 * [Math]::Sin($argA2Rad)) +
        (0.000164 * [Math]::Sin($argA3Rad)) +
        (0.000126 * [Math]::Sin($argA4Rad)) +
        (0.000110 * [Math]::Sin($argA5Rad)) +
        (0.000062 * [Math]::Sin($argA6Rad)) +
        (0.000060 * [Math]::Sin($argA7Rad)) +
        (0.000056 * [Math]::Sin($argA8Rad)) +
        (0.000047 * [Math]::Sin($argA9Rad)) +
        (0.000042 * [Math]::Sin($argA10Rad)) +
        (0.000040 * [Math]::Sin($argA11Rad)) +
        (0.000037 * [Math]::Sin($argA12Rad)) +
        (0.000035 * [Math]::Sin($argA13Rad)) +
        (0.000023 * [Math]::Sin($argA14Rad))

    return $meanJde0 + $periodicSum + $planetarySum
}

function Get-LadderLunarPhaseMeeus {
    <#
    What it does:
      Finds the bracketing New Moon pair around Utc using Meeus chapter 49 and returns
      lunar age (days), lunation duration, cycle fraction, and next New Moon timestamp.
    Inputs:
      Utc [DateTime] - instant in UTC.
      TtMinusUtcSeconds [double] - dynamical-time offset TT - UTC in seconds (default 69.184 s).
    Outputs:
      Ordered hashtable with lastNewMoonUtc, nextNewMoonUtc, ageDays, lunationDays,
      fraction, percent, uncertaintyMinutes (2), provenance ('C').
    Units:
      Age and lunation in days (d); fraction dimensionless (0..1); uncertainty in minutes (2 min).
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        [double]$TtMinusUtcSeconds = 69.184
    )

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    $decimalYear = [double]$utcDateTime.Year + ([double]($utcDateTime.DayOfYear - 1) / 365.25)
    # Equation 49.2 estimate: k ~ (year - 2000) * 12.3685 lunations/yr.
    $lunationGuess = [int][Math]::Round(($decimalYear - 2000.0) * 12.3685)

    $currentK = $lunationGuess
    $candidateUtc = ConvertFrom-LadderJdeToUtc -Jde (Get-LadderMeeusNewMoonJde -LunationK $currentK) -TtMinusUtcSeconds $TtMinusUtcSeconds
    while ($candidateUtc -gt $utcDateTime) {
        $currentK--
        $candidateUtc = ConvertFrom-LadderJdeToUtc -Jde (Get-LadderMeeusNewMoonJde -LunationK $currentK) -TtMinusUtcSeconds $TtMinusUtcSeconds
    }
    while ($true) {
        $nextCandidateUtc = ConvertFrom-LadderJdeToUtc -Jde (Get-LadderMeeusNewMoonJde -LunationK ($currentK + 1)) -TtMinusUtcSeconds $TtMinusUtcSeconds
        if ($nextCandidateUtc -gt $utcDateTime) {
            break
        }
        $currentK++
        $candidateUtc = $nextCandidateUtc
    }

    $lastNewMoonUtc = $candidateUtc
    $nextNewMoonUtc = $nextCandidateUtc
    $ageDays = ($utcDateTime - $lastNewMoonUtc).TotalDays
    $lunationDays = ($nextNewMoonUtc - $lastNewMoonUtc).TotalDays
    $cycleFraction = $ageDays / $lunationDays

    return [ordered]@{
        lastNewMoonUtc     = $lastNewMoonUtc
        nextNewMoonUtc     = $nextNewMoonUtc
        ageDays            = $ageDays
        lunationDays       = $lunationDays
        fraction           = $cycleFraction
        percent            = $cycleFraction * 100.0
        uncertaintyMinutes = 2
        provenance         = 'C'
    }
}

function Get-LadderMeeusSolsticeJde {
    <#
    What it does:
      Computes the Julian Ephemeris Day (JDE, TT) of either the June or December solstice
      for a given year using Jean Meeus, Astronomical Algorithms (2nd ed.), chapter 27
      (Table 27.B polynomials for years +1000..+3000 and Table 27.C periodic terms).
    Inputs:
      Year [int] - calendar year (+1000..+3000).
      MonthKind [string] - 'June' or 'December'.
    Outputs:
      [double] Julian Ephemeris Day (JDE) in Terrestrial Time (TT).
    Units:
      Julian Ephemeris Days (d).
    #>
    param(
        [Parameter(Mandatory = $true)][int]$Year,
        [Parameter(Mandatory = $true)][ValidateSet('June', 'December')][string]$MonthKind
    )

    $degToRad = $Script:LadderDegreesToRadians
    # Table 27.B argument: Y = (Year - 2000) / 1000.
    $millenniaY = ([double]$Year - 2000.0) / 1000.0
    $millenniaY2 = $millenniaY * $millenniaY
    $millenniaY3 = $millenniaY2 * $millenniaY
    $millenniaY4 = $millenniaY3 * $millenniaY

    if ($MonthKind -eq 'June') {
        $meanJde0 = 2451716.56767 +
            (365241.62603 * $millenniaY) +
            (0.00325 * $millenniaY2) +
            (0.00888 * $millenniaY3) -
            (0.00030 * $millenniaY4)
    } else {
        $meanJde0 = 2451900.05952 +
            (365242.74049 * $millenniaY) -
            (0.06223 * $millenniaY2) -
            (0.00823 * $millenniaY3) +
            (0.00032 * $millenniaY4)
    }

    # Julian centuries from J2000.0 for Table 27.C arguments.
    $centuriesT = ($meanJde0 - 2451545.0) / 36525.0
    $orbitalAngleW = (35999.373 * $centuriesT) - 2.47
    $deltaLambda = 1.0 + (0.0334 * [Math]::Cos($orbitalAngleW * $degToRad)) + (0.0007 * [Math]::Cos(2.0 * $orbitalAngleW * $degToRad))

    # Table 27.C (24 planetary/lunar periodic terms A, B, C): S = sum(A * cos((B + C * T) deg)).
    $table27C = @(
        @(485.0, 324.96, 1934.136),
        @(203.0, 337.23, 32964.467),
        @(199.0, 342.08, 20.186),
        @(182.0, 27.85, 445267.112),
        @(156.0, 73.14, 45036.886),
        @(136.0, 171.52, 22518.443),
        @(77.0, 222.54, 65928.934),
        @(74.0, 296.72, 3034.906),
        @(70.0, 243.58, 9037.513),
        @(58.0, 119.81, 33718.147),
        @(52.0, 297.17, 150.678),
        @(50.0, 21.02, 2281.226),
        @(45.0, 247.54, 29929.562),
        @(44.0, 325.15, 31555.956),
        @(29.0, 60.93, 4443.417),
        @(18.0, 155.12, 67555.328),
        @(17.0, 288.79, 4562.452),
        @(16.0, 198.04, 62894.029),
        @(14.0, 199.76, 31436.921),
        @(12.0, 95.39, 14577.848),
        @(12.0, 287.11, 31931.756),
        @(12.0, 320.81, 34777.259),
        @(9.0, 227.73, 1222.114),
        @(8.0, 15.45, 16859.074)
    )

    $periodicSum = 0.0
    foreach ($termRow in $table27C) {
        $phaseRad = ($termRow[1] + ($termRow[2] * $centuriesT)) * $degToRad
        $periodicSum += $termRow[0] * [Math]::Cos($phaseRad)
    }

    return $meanJde0 + ((0.00001 * $periodicSum) / $deltaLambda)
}

function Get-LadderNextSolsticeMeeus {
    <#
    What it does:
      Finds the earliest astronomical solstice (June or December) strictly after Utc
      using Meeus chapter 27.
    Inputs:
      Utc [DateTime] - instant in UTC.
      TtMinusUtcSeconds [double] - dynamical-time offset TT - UTC in seconds (default 69.184 s).
    Outputs:
      Ordered hashtable with kind ('June solstice'|'December solstice'), solsticeUtc,
      daysUntil, uncertaintyMinutes (2), provenance ('C').
    Units:
      Days until solstice in days (d); uncertainty in minutes (2 min).
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        [double]$TtMinusUtcSeconds = 69.184
    )

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    $candidateEvents = @(
        [ordered]@{ kind = 'June solstice';     jde = (Get-LadderMeeusSolsticeJde -Year $utcDateTime.Year -MonthKind 'June') },
        [ordered]@{ kind = 'December solstice'; jde = (Get-LadderMeeusSolsticeJde -Year $utcDateTime.Year -MonthKind 'December') },
        [ordered]@{ kind = 'June solstice';     jde = (Get-LadderMeeusSolsticeJde -Year ($utcDateTime.Year + 1) -MonthKind 'June') }
    )

    foreach ($candidate in $candidateEvents) {
        $eventUtc = ConvertFrom-LadderJdeToUtc -Jde $candidate.jde -TtMinusUtcSeconds $TtMinusUtcSeconds
        if ($eventUtc -gt $utcDateTime) {
            return [ordered]@{
                kind               = $candidate.kind
                solsticeUtc        = $eventUtc
                daysUntil          = ($eventUtc - $utcDateTime).TotalDays
                uncertaintyMinutes = 2
                provenance         = 'C'
            }
        }
    }

    # Fallback (unreachable for valid years): December solstice of Year + 1.
    $fallbackUtc = ConvertFrom-LadderJdeToUtc -Jde (Get-LadderMeeusSolsticeJde -Year ($utcDateTime.Year + 1) -MonthKind 'December') -TtMinusUtcSeconds $TtMinusUtcSeconds
    return [ordered]@{
        kind               = 'December solstice'
        solsticeUtc        = $fallbackUtc
        daysUntil          = ($fallbackUtc - $utcDateTime).TotalDays
        uncertaintyMinutes = 2
        provenance         = 'C'
    }
}

function New-LadderRungReading {
    <#
    What it does:
      Helper creating one TangoReading inside the ladder section while carrying provenance,
      inputs/source, uncertainty, and age.
    Inputs:
      Key [string] - rung reading key.
      Value [object or null] - numeric or formatted reading value.
      Unit [string] - optional unit string.
      Uncertainty [object or null] - positive numeric +- bound, '--', or $null.
      Provenance [string] - 'M', 'C', or 'S'.
      Source [string] - source identifier.
      Inputs [string[]] - input names when Provenance is 'C'.
      ObservedAtUtc [DateTime] - observation timestamp.
      ValiditySeconds [object or null] - validity period in seconds (s).
      Reason [string] - explicit reason when Value is $null.
      Note [string] - optional clarifying note.
    Outputs:
      Canonical TangoReading hashtable.
    Units:
      ValiditySeconds in seconds (s).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        $Value,
        [string]$Unit = '',
        $Uncertainty = $null,
        [Parameter(Mandatory = $true)][string]$Provenance,
        [Parameter(Mandatory = $true)][string]$Source,
        [string[]]$Inputs = @(),
        [Parameter(Mandatory = $true)][DateTime]$ObservedAtUtc,
        $ValiditySeconds = $null,
        [string]$Reason = '',
        [string]$Note = ''
    )

    return New-TangoReading `
        -Key $Key `
        -Value $Value `
        -Unit $Unit `
        -Uncertainty $Uncertainty `
        -Provenance $Provenance `
        -Source $Source `
        -Inputs $Inputs `
        -ObservedAtUtc $ObservedAtUtc `
        -ValiditySeconds $ValiditySeconds `
        -Reason $Reason `
        -Note $Note
}

function Build-LadderData {
    <#
    What it does:
      Computes all 25 rungs of "the ladder" (8 shorter sub-second units, the second,
      9 calendar/solar/lunar rungs from local midnight, and 7 rock/cosmos rungs),
      handover point, and the "all of time" log ruler model for one instant.
    Inputs:
      Utc [DateTime] - instant in UTC (with SNTP offset applied when available).
      LocalUtcOffset [TimeSpan] - local timezone offset from UTC.
      UncertaintySec [double or null] - live +- bound in seconds (s), or $null offline.
      UncertaintyReason [string] - reason shown when UncertaintySec is $null.
      ObservedAtUtc [DateTime or null] - measurement timestamp for reading age.
      AgeSeconds [int] - age of live measurement in seconds (s).
      Source [string] - UTC source label (e.g. 'sntp:time.nist.gov' or 'dotnet:DateTime.UtcNow').
      DataPath [string] - optional path override to shared/data/ladder-rungs.json.
      TtMinusUtcSeconds [double] - TT - UTC offset in seconds (default 69.184 s).
    Outputs:
      Ordered hashtable with allRungs (25), shorterRungs (8), secondRung, longerRungs (16),
      handover, decadeAlt, sunriseSunset, lunar, solstice, allOfTime, live timestamp fields,
      and readings.
    Units:
      Offsets/uncertainties in s or min; calendar fractions in 0..1 and %; rock/cosmos in yr, Ma, Ga.
    #>
    param(
        [Parameter(Mandatory = $true)][DateTime]$Utc,
        [TimeSpan]$LocalUtcOffset = [TimeSpan]::Zero,
        $UncertaintySec = $null,
        [string]$UncertaintyReason = 'offline',
        $ObservedAtUtc = $null,
        [int]$AgeSeconds = 0,
        [string]$Source = 'host-clock',
        [string]$DataPath = '',
        [double]$TtMinusUtcSeconds = 69.184
    )

    $utcDateTime = ConvertTo-TimeScaleUtcDateTime -Value $Utc
    if ($null -ne $ObservedAtUtc) {
        $observedDateTime = ConvertTo-TimeScaleUtcDateTime -Value $ObservedAtUtc
    } else {
        $observedDateTime = $utcDateTime
    }

    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $plusMinusGlyph = [string][char]0x00B1
    $midDotGlyph = [string][char]0x00B7

    $numericUncertaintySec = $null
    if ($null -ne $UncertaintySec -and -not ($UncertaintySec -is [string]) -and [double]$UncertaintySec -gt 0.0) {
        $numericUncertaintySec = [double]$UncertaintySec
    }

    $referenceData = Get-LadderRungsData -DataPath $DataPath
    $solarStandIn = $referenceData.solarStandIn
    $allOfTimeBounds = $referenceData.allOfTimeBounds

    # Local wall clock (counting runs from local midnight).
    $localWallDateTime = [DateTime]::SpecifyKind($utcDateTime.Add($LocalUtcOffset), [DateTimeKind]::Unspecified)
    $subSecondFraction = ([double]($localWallDateTime.Ticks % $Script:TimeScaleTicksPerSecond)) / [double]$Script:TimeScaleTicksPerSecond

    # 1. Shorter rungs (yocto .. milli, 8 rungs).
    $shorterRungs = New-Object System.Collections.Generic.List[object]
    $readingsList = New-Object System.Collections.Generic.List[object]

    foreach ($unitSpec in $Script:LadderSubSecondUnits) {
        if ($null -ne $numericUncertaintySec) {
            $unitFractionForBar = $null
            if ($numericUncertaintySec -ge [double]$unitSpec.unitSeconds) {
                # Clarity pass: the unit is finer than the reading's +-, so which one we are in is
                # unknowable. The value column says so; the count of units inside the +- lives only in
                # the +- column (it used to be printed twice, once as if it were the reading).
                $positionText = 'which one: --'
                $inUncertaintyCount = Format-LadderCountInUncertainty `
                    -UncertaintySec $numericUncertaintySec `
                    -Exponent ([int]$unitSpec.exponent) `
                    -UnitSymbol ([string]$unitSpec.symbol)
                $countText = "-- (finer than your $plusMinusGlyph)"
                $rungUncertaintyText = "$plusMinusGlyph $inUncertaintyCount"
            } else {
                $unitFraction = ($subSecondFraction / [double]$unitSpec.unitSeconds)
                $unitFraction = $unitFraction - [Math]::Floor($unitFraction)
                $unitUncPercent = ($numericUncertaintySec / [double]$unitSpec.unitSeconds) * 100.0
                $positionText = Format-LadderPercent -Percent ($unitFraction * 100.0) -UncertaintyPercent $unitUncPercent -TargetDecimals 1
                $countText = $positionText
                # Coarser than the +-: the position inside the unit is known, so the bar can be drawn.
                $unitFractionForBar = $unitFraction
                $rungUncertaintyText = "$plusMinusGlyph $(Format-LadderCountInUncertainty -UncertaintySec $numericUncertaintySec -Exponent ([int]$unitSpec.exponent) -UnitSymbol ([string]$unitSpec.symbol))"
            }
            $valueForReading = $countText
            $reasonForReading = ''
        } else {
            $unitFractionForBar = $null
            $positionText = 'which one: --'
            # The reason is said once at the top of the ladder; the row just says --.
            $countText = '--'
            $rungUncertaintyText = "$plusMinusGlyph --"
            $valueForReading = $null
            $reasonForReading = $UncertaintyReason
        }

        $shorterEntry = [ordered]@{
            id              = $unitSpec.id
            name            = $unitSpec.name
            group           = 'shorter'
            keeper          = $unitSpec.keeper
            unitSymbol      = $unitSpec.symbol
            unitSeconds     = $unitSpec.unitSeconds
            fraction        = $unitFractionForBar
            hasPosition     = ($null -ne $unitFractionForBar)
            positionText    = $positionText
            valueText       = $countText
            percentText     = $positionText
            uncertaintyText = $rungUncertaintyText
            provenance      = 'C'
            source          = "si-prefix+$Source"
            openEnded       = $false
            detailNote      = ''
        }
        $shorterRungs.Add($shorterEntry)
        $readingsList.Add((New-LadderRungReading `
            -Key "rung:$($unitSpec.id)" `
            -Value $valueForReading `
            -Uncertainty $null `
            -Provenance 'C' `
            -Source "si-prefix+$Source" `
            -Inputs @('sntp_unc_to_utc', 'si_prefix') `
            -ObservedAtUtc $observedDateTime `
            -ValiditySeconds 10 `
            -Reason $reasonForReading))
    }

    # 2. The second (home anchor rung).
    if ($null -ne $numericUncertaintySec) {
        $secondFraction = $subSecondFraction
        $secondUncPercent = ($numericUncertaintySec / 1.0) * 100.0
        $secondPercentText = Format-LadderPercent -Percent ($secondFraction * 100.0) -UncertaintyPercent $secondUncPercent -TargetDecimals 0
        $secondUncText = "$plusMinusGlyph $(Format-TimeScaleDecimal -Value $numericUncertaintySec -Uncertainty $numericUncertaintySec -MaxDecimals 6) s"
        $secondValueForReading = $secondPercentText
        $secondReason = ''
    } else {
        # Clarity pass: offline, place the second from the laptop's own reading with +- --,
        # the same rule the minute, hour and day rows already follow (they were placed while
        # the second alone was refused, which read as a contradiction).
        $secondFraction = $subSecondFraction
        $secondPercentText = Format-LadderPercent -Percent ($secondFraction * 100.0) -UncertaintyPercent $null -TargetDecimals 0
        $secondUncText = "$plusMinusGlyph --"
        $secondValueForReading = $null
        $secondReason = $UncertaintyReason
    }

    $secondRung = [ordered]@{
        id              = 'second'
        name            = 'second'
        group           = 'second'
        keeper          = 'Cs-133 (9 192 631 770 Hz)'
        unitSeconds     = 1.0
        fraction        = $secondFraction
        hasPosition     = ($null -ne $secondFraction)
        valueText       = $secondPercentText
        percentText     = $secondPercentText
        uncertaintyText = $secondUncText
        provenance      = 'C'
        source          = $Source
        openEnded       = $false
        detailNote      = ''
    }
    $readingsList.Add((New-LadderRungReading `
        -Key 'rung:second' `
        -Value $secondValueForReading `
        -Provenance 'C' `
        -Source $Source `
        -Inputs @('utc_now', 'sntp_unc_to_utc') `
        -ObservedAtUtc $observedDateTime `
        -ValiditySeconds 10 `
        -Reason $secondReason))

    # Helper text for live +- propagated into calendar rungs.
    if ($null -ne $numericUncertaintySec) {
        $liveUncSecText = Format-TimeScaleDecimal -Value $numericUncertaintySec -Uncertainty $numericUncertaintySec -MaxDecimals 6
        $calendarUncDisplay = "$plusMinusGlyph $liveUncSecText s"
        $effectiveWallSecondsUnc = $numericUncertaintySec
    } else {
        $calendarUncDisplay = "$plusMinusGlyph --"
        $effectiveWallSecondsUnc = $null
    }

    $longerRungs = New-Object System.Collections.Generic.List[object]

    # 3. Calendar rungs (minute .. millennium, 9 rungs) counted from local midnight.
    # Minute
    $minuteElapsedSec = [double]$localWallDateTime.Second + $subSecondFraction
    $minuteFraction = $minuteElapsedSec / $Script:LadderSecondsPerMinute
    $minuteUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $Script:LadderSecondsPerMinute) * 100.0 } else { $null }
    $minutePercentText = Format-LadderPercent -Percent ($minuteFraction * 100.0) -UncertaintyPercent $minuteUncPercent -TargetDecimals 2
    $longerRungs.Add([ordered]@{
        id = 'minute'; name = 'minute'; group = 'calendar'; keeper = 'wall clock'
        unitSeconds = $Script:LadderSecondsPerMinute; fraction = $minuteFraction; hasPosition = $true
        valueText = $minutePercentText; percentText = $minutePercentText; uncertaintyText = $calendarUncDisplay
        provenance = 'C'; source = "wall-clock+$Source"; openEnded = $false; detailNote = ''
    })

    # Hour
    $hourElapsedSec = ([double]$localWallDateTime.Minute * 60.0) + $minuteElapsedSec
    $hourFraction = $hourElapsedSec / $Script:LadderSecondsPerHour
    $hourUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $Script:LadderSecondsPerHour) * 100.0 } else { $null }
    $hourPercentText = Format-LadderPercent -Percent ($hourFraction * 100.0) -UncertaintyPercent $hourUncPercent -TargetDecimals 3
    $longerRungs.Add([ordered]@{
        id = 'hour'; name = 'hour'; group = 'calendar'; keeper = 'wall clock'
        unitSeconds = $Script:LadderSecondsPerHour; fraction = $hourFraction; hasPosition = $true
        valueText = $hourPercentText; percentText = $hourPercentText; uncertaintyText = $calendarUncDisplay
        provenance = 'C'; source = "wall-clock+$Source"; openEnded = $false; detailNote = ''
    })

    # Clarity pass: every clock time on the ladder names its zone as an offset from UTC
    # (e.g. UTC-06:00); "local" alone read wrong when the laptop runs on UTC.
    $offsetSign = if ($LocalUtcOffset -lt [TimeSpan]::Zero) { '-' } else { '+' }
    $offsetAbs = $LocalUtcOffset.Duration()
    $zoneLabelText = 'UTC' + $offsetSign + $offsetAbs.Hours.ToString('00', $invariantCulture) + ':' + $offsetAbs.Minutes.ToString('00', $invariantCulture)

    # Day (plus NOAA sunrise and sunset for Kansas City stand-in, +- 2 min)
    $dayElapsedSec = $localWallDateTime.TimeOfDay.TotalSeconds
    $dayFraction = $dayElapsedSec / $Script:LadderSecondsPerDay
    $dayUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $Script:LadderSecondsPerDay) * 100.0 } else { $null }
    $dayPercentText = Format-LadderPercent -Percent ($dayFraction * 100.0) -UncertaintyPercent $dayUncPercent -TargetDecimals 2
    $solarInfo = Get-LadderNoaaSunriseSunset `
        -LocalDate $localWallDateTime `
        -LatitudeDeg ([double]$solarStandIn.latitudeDeg) `
        -LongitudeDeg ([double]$solarStandIn.longitudeDeg) `
        -UtcOffset $LocalUtcOffset
    if ($solarInfo.valid) {
        # One separator style (mid-dot), the zone named, and the stand-in said in words.
        $solarDetailText = "sunrise $($solarInfo.sunriseText) $midDotGlyph sunset $($solarInfo.sunsetText) ($zoneLabelText, $plusMinusGlyph 2 min) $midDotGlyph $($solarStandIn.name) stands in for yours"
    } else {
        $solarDetailText = "sunrise/sunset -- ($($solarInfo.reason); $($solarStandIn.label))"
    }
    $longerRungs.Add([ordered]@{
        id = 'day'; name = 'day'; group = 'calendar'; keeper = 'Earth spin (NOAA sun)'
        unitSeconds = $Script:LadderSecondsPerDay; fraction = $dayFraction; hasPosition = $true
        valueText = $dayPercentText; percentText = $dayPercentText; uncertaintyText = $calendarUncDisplay
        provenance = 'C'; source = "wall-clock+$($solarStandIn.source)"; openEnded = $false
        detailNote = $solarDetailText; sunriseText = $solarInfo.sunriseText; sunsetText = $solarInfo.sunsetText
    })

    # Week (ISO 8601, Monday start)
    $isoWeekInfo = Get-LadderIsoWeekInfo -LocalDateTime $localWallDateTime
    $weekElapsedSec = ($localWallDateTime - $isoWeekInfo.weekStartLocal).TotalSeconds
    $weekFraction = $weekElapsedSec / $Script:LadderSecondsPerWeek
    $weekUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $Script:LadderSecondsPerWeek) * 100.0 } else { $null }
    $weekPercentText = Format-LadderPercent -Percent ($weekFraction * 100.0) -UncertaintyPercent $weekUncPercent -TargetDecimals 2
    $weekValueText = "$($isoWeekInfo.label) ($weekPercentText)"
    $longerRungs.Add([ordered]@{
        id = 'week'; name = 'week'; group = 'calendar'; keeper = 'ISO 8601 (Mon start)'
        unitSeconds = $Script:LadderSecondsPerWeek; fraction = $weekFraction; hasPosition = $true
        isoWeek = $isoWeekInfo.label; valueText = $weekValueText; percentText = $weekPercentText
        uncertaintyText = $calendarUncDisplay; provenance = 'C'; source = 'iso8601-week'
        openEnded = $false; detailNote = ''
    })

    # Month = the Moon (Meeus ch. 49, +- 2 min when live uncertainty is known; degrades to whole days/percent offline)
    $lunarInfo = Get-LadderLunarPhaseMeeus -Utc $utcDateTime -TtMinusUtcSeconds $TtMinusUtcSeconds
    $nextNewMoonLocal = [DateTime]::SpecifyKind($lunarInfo.nextNewMoonUtc.Add($LocalUtcOffset), [DateTimeKind]::Unspecified)
    $nextNewMoonText = $nextNewMoonLocal.ToString('yyyy-MM-dd HH:mm', $invariantCulture)
    if ($null -ne $effectiveWallSecondsUnc) {
        $lunarAgeSecUnc = [Math]::Max($effectiveWallSecondsUnc, 120.0)
        $lunarAgeDayUnc = $lunarAgeSecUnc / $Script:LadderSecondsPerDay
        $lunarAgeText = Format-TimeScaleDecimal -Value $lunarInfo.ageDays -Uncertainty $lunarAgeDayUnc -MaxDecimals 2
        $lunarUncPercent = ($lunarAgeSecUnc / ($lunarInfo.lunationDays * $Script:LadderSecondsPerDay)) * 100.0
        $lunarPercentText = Format-LadderPercent -Percent $lunarInfo.percent -UncertaintyPercent $lunarUncPercent -TargetDecimals 1
        $lunarUncText = "$plusMinusGlyph 2 min"
        $lunarDetailNote = "next new moon $nextNewMoonText ($zoneLabelText, $plusMinusGlyph 2 min)"
    } else {
        # Without a verified live clock +- bound, do not claim 2-minute precision or 2 decimal places.
        $wholeLunarDays = [Math]::Round($lunarInfo.ageDays, 0, [System.MidpointRounding]::AwayFromZero)
        $lunarAgeText = $wholeLunarDays.ToString('0', $invariantCulture)
        $lunarPercentText = Format-LadderPercent -Percent $lunarInfo.percent -UncertaintyPercent $null -TargetDecimals 2
        $lunarUncText = "$plusMinusGlyph --"
        $lunarDetailNote = "next new moon $nextNewMoonText ($zoneLabelText, $plusMinusGlyph 2 min)"
    }
    $longerRungs.Add([ordered]@{
        id = 'month'; name = 'month'; group = 'calendar'; keeper = 'Moon (Meeus ch. 49)'
        unitSeconds = ($lunarInfo.lunationDays * $Script:LadderSecondsPerDay); fraction = $lunarInfo.fraction; hasPosition = $true
        lunarAgeDays = $lunarInfo.ageDays; lunarAgeText = "$lunarAgeText d"; nextNewMoonLocal = $nextNewMoonText
        valueText = "$lunarAgeText d ($lunarPercentText)"; percentText = $lunarPercentText
        uncertaintyText = $lunarUncText; provenance = 'C'; source = 'meeus:ch49'
        openEnded = $false; detailNote = $lunarDetailNote
    })

    # Year (day N of 365/366 and %, plus next solstice by Meeus ch. 27)
    $yearStartLocal = New-Object DateTime($localWallDateTime.Year, 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $yearEndLocal = New-Object DateTime(($localWallDateTime.Year + 1), 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $yearTotalSeconds = ($yearEndLocal - $yearStartLocal).TotalSeconds
    $yearElapsedSeconds = ($localWallDateTime - $yearStartLocal).TotalSeconds
    $yearFraction = $yearElapsedSeconds / $yearTotalSeconds
    $yearTotalDays = if ([DateTime]::IsLeapYear($localWallDateTime.Year)) { 366 } else { 365 }
    $yearDayNumber = $localWallDateTime.DayOfYear
    $yearUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $yearTotalSeconds) * 100.0 } else { $null }
    $yearPercentText = Format-LadderPercent -Percent ($yearFraction * 100.0) -UncertaintyPercent $yearUncPercent -TargetDecimals 2
    $solsticeInfo = Get-LadderNextSolsticeMeeus -Utc $utcDateTime -TtMinusUtcSeconds $TtMinusUtcSeconds
    $solsticeLocal = [DateTime]::SpecifyKind($solsticeInfo.solsticeUtc.Add($LocalUtcOffset), [DateTimeKind]::Unspecified)
    $solsticeLocalText = $solsticeLocal.ToString('yyyy-MM-dd HH:mm', $invariantCulture)
    # Source: Dionysius Exiguus, Liber de Paschate (AD 525), anno Domini count from the Incarnation.
    $yearKeeperNote = "AD $($localWallDateTime.Year) $midDotGlyph anno Domini, `"in the year of the Lord`" $midDotGlyph years counted from the Incarnation (Dionysius Exiguus, AD 525)"
    $longerRungs.Add([ordered]@{
        id = 'year'; name = 'year'; group = 'calendar'; keeper = 'Earth orbit (Meeus ch. 27)'
        unitSeconds = $yearTotalSeconds; fraction = $yearFraction; hasPosition = $true
        dayOfYear = $yearDayNumber; daysInYear = $yearTotalDays
        valueText = "day $yearDayNumber/$yearTotalDays ($yearPercentText)"; percentText = $yearPercentText
        uncertaintyText = $calendarUncDisplay; provenance = 'C'; source = 'gregorian+meeus:ch27'
        openEnded = $false; detailNote = "next $($solsticeInfo.kind) $solsticeLocalText ($zoneLabelText, $plusMinusGlyph 2 min)"
        keeperNote = $yearKeeperNote
    })

    # Decade: cultural 2020-2029 plus dim line with ordinal 2021-2030 (no year 0).
    $decadeStartYear = [int][Math]::Floor($localWallDateTime.Year / 10.0) * 10
    $decadeStartLocal = New-Object DateTime($decadeStartYear, 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $decadeEndLocal = New-Object DateTime(($decadeStartYear + 10), 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $decadeTotalSeconds = ($decadeEndLocal - $decadeStartLocal).TotalSeconds
    $decadeFraction = ($localWallDateTime - $decadeStartLocal).TotalSeconds / $decadeTotalSeconds
    $decadeUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $decadeTotalSeconds) * 100.0 } else { $null }
    $decadePercentText = Format-LadderPercent -Percent ($decadeFraction * 100.0) -UncertaintyPercent $decadeUncPercent -TargetDecimals 2

    $altDecadeStartYear = ([int][Math]::Floor(($localWallDateTime.Year - 1) / 10.0) * 10) + 1
    $altDecadeEndYear = $altDecadeStartYear + 9
    $altDecadeStartLocal = New-Object DateTime($altDecadeStartYear, 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $altDecadeEndLocal = New-Object DateTime(($altDecadeStartYear + 10), 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $altDecadeTotalSeconds = ($altDecadeEndLocal - $altDecadeStartLocal).TotalSeconds
    $altDecadeFraction = ($localWallDateTime - $altDecadeStartLocal).TotalSeconds / $altDecadeTotalSeconds
    $altDecadeUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $altDecadeTotalSeconds) * 100.0 } else { $null }
    $altDecadePercentText = Format-LadderPercent -Percent ($altDecadeFraction * 100.0) -UncertaintyPercent $altDecadeUncPercent -TargetDecimals 2
    $altDecadeLabel = "$altDecadeStartYear-$altDecadeEndYear"

    $longerRungs.Add([ordered]@{
        id = 'decade'; name = 'decade'; group = 'calendar'; keeper = 'Gregorian calendar'
        unitSeconds = $decadeTotalSeconds; fraction = $decadeFraction; hasPosition = $true
        decadeName = "$($decadeStartYear)s"; valueText = "$($decadeStartYear)s ($decadePercentText)"
        percentText = $decadePercentText; uncertaintyText = $calendarUncDisplay
        provenance = 'C'; source = 'gregorian-calendar'; openEnded = $false
        detailNote = "or $altDecadeLabel (counting from year 1): $altDecadePercentText"
        altDecadeLabel = $altDecadeLabel; altDecadePercentText = $altDecadePercentText
    })

    # Century: ordinal 2001-2100 (no year 0).
    $centuryStartYear = ([int][Math]::Floor(($localWallDateTime.Year - 1) / 100.0) * 100) + 1
    $centuryEndYear = $centuryStartYear + 99
    $centuryStartLocal = New-Object DateTime($centuryStartYear, 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $centuryEndLocal = New-Object DateTime(($centuryStartYear + 100), 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $centuryTotalSeconds = ($centuryEndLocal - $centuryStartLocal).TotalSeconds
    $centuryFraction = ($localWallDateTime - $centuryStartLocal).TotalSeconds / $centuryTotalSeconds
    $centuryUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $centuryTotalSeconds) * 100.0 } else { $null }
    $centuryPercentText = Format-LadderPercent -Percent ($centuryFraction * 100.0) -UncertaintyPercent $centuryUncPercent -TargetDecimals 2
    $longerRungs.Add([ordered]@{
        id = 'century'; name = 'century'; group = 'calendar'; keeper = 'Gregorian calendar'
        unitSeconds = $centuryTotalSeconds; fraction = $centuryFraction; hasPosition = $true
        valueText = "$centuryStartYear-$centuryEndYear ($centuryPercentText)"; percentText = $centuryPercentText
        uncertaintyText = $calendarUncDisplay; provenance = 'C'; source = 'gregorian-calendar'
        openEnded = $false; detailNote = ''
    })

    # Millennium: ordinal 2001-3000 (no year 0).
    $millenniumStartYear = ([int][Math]::Floor(($localWallDateTime.Year - 1) / 1000.0) * 1000) + 1
    $millenniumEndYear = $millenniumStartYear + 999
    $millenniumStartLocal = New-Object DateTime($millenniumStartYear, 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $millenniumEndLocal = New-Object DateTime(($millenniumStartYear + 1000), 1, 1, 0, 0, 0, $localWallDateTime.Kind)
    $millenniumTotalSeconds = ($millenniumEndLocal - $millenniumStartLocal).TotalSeconds
    $millenniumFraction = ($localWallDateTime - $millenniumStartLocal).TotalSeconds / $millenniumTotalSeconds
    $millenniumUncPercent = if ($null -ne $effectiveWallSecondsUnc) { ($effectiveWallSecondsUnc / $millenniumTotalSeconds) * 100.0 } else { $null }
    $millenniumPercentText = Format-LadderPercent -Percent ($millenniumFraction * 100.0) -UncertaintyPercent $millenniumUncPercent -TargetDecimals 3
    $longerRungs.Add([ordered]@{
        id = 'millennium'; name = 'millennium'; group = 'calendar'; keeper = 'Gregorian calendar'
        unitSeconds = $millenniumTotalSeconds; fraction = $millenniumFraction; hasPosition = $true
        valueText = "$millenniumStartYear-$millenniumEndYear ($millenniumPercentText)"; percentText = $millenniumPercentText
        uncertaintyText = $calendarUncDisplay; provenance = 'C'; source = 'gregorian-calendar'
        openEnded = $false; detailNote = ''
    })

    foreach ($calendarEntry in $longerRungs) {
        $readingsList.Add((New-LadderRungReading `
            -Key "rung:$($calendarEntry.id)" `
            -Value $calendarEntry.valueText `
            -Provenance 'C' `
            -Source $calendarEntry.source `
            -Inputs @('wall_clock', $Source) `
            -ObservedAtUtc $observedDateTime `
            -ValiditySeconds 10))
    }

    # 4. Rock & cosmos rungs (age .. universe, 7 rungs) loaded from ladder-rungs.json.
    $nowDecimalYear = [double]$localWallDateTime.Year + $yearFraction
    foreach ($rockSpec in $referenceData.rungs) {
        $rockId = [string]$rockSpec.id
        $rockKind = [string]$rockSpec.kind
        $rockSource = [string]$rockSpec.source

        if ($rockKind -eq 'b2k') {
            # b2k = years before AD 2000.0 -> years_in = start_b2k + (now - 2000.0).
            $yearsIn = [double]$rockSpec.startB2kYears + ($nowDecimalYear - 2000.0)
            $yearsInRoundedText = Format-TimeScaleGroupedNumber -Value $yearsIn -Decimals 0
            $rockEntry = [ordered]@{
                id = $rockId; name = $rockId; labelName = [string]$rockSpec.name; group = 'rock'
                keeper = [string]$rockSpec.keeper; unitSeconds = ($yearsIn * $Script:LadderSecondsPerJulianYear)
                fraction = $null; hasPosition = $false; yearsIn = [int64][Math]::Round($yearsIn, 0, [System.MidpointRounding]::AwayFromZero)
                yearsInText = $yearsInRoundedText; valueText = "$($rockSpec.name) $yearsInRoundedText yr in"
                percentText = '--'; percentReason = 'no end defined'
                uncertaintyText = "$plusMinusGlyph $($rockSpec.uncertaintyYears) yr"
                uncertaintyYears = [double]$rockSpec.uncertaintyYears
                provenance = 'S'; source = $rockSource; openEnded = $true; detailNote = [string]$rockSpec.method
            }
            $longerRungs.Add($rockEntry)
            $readingsList.Add((New-LadderRungReading `
                -Key "rung:$rockId" `
                -Value $rockEntry.valueText `
                -Provenance 'S' `
                -Source $rockSource `
                -ObservedAtUtc $observedDateTime))
        } elseif ($rockKind -eq 'ma') {
            $startMaText = ([double]$rockSpec.startMa).ToString('0.##', $invariantCulture)
            if ($null -ne $rockSpec.uncertaintyMa) {
                $uncMaText = Format-TimeScaleDecimal -Value ([double]$rockSpec.uncertaintyMa) -Uncertainty ([double]$rockSpec.uncertaintyMa) -MaxDecimals 4
                $uncDisplay = "$plusMinusGlyph $uncMaText Ma"
                $detailNoteText = ''
            } else {
                # Clarity pass: say why in the +- column itself (17 columns) instead of a sub-line.
                $uncDisplay = "$plusMinusGlyph -- (none given)"
                $detailNoteText = [string]$rockSpec.uncertaintyReason
            }
            $rockEntry = [ordered]@{
                id = $rockId; name = $rockId; labelName = [string]$rockSpec.name; group = 'rock'
                keeper = [string]$rockSpec.keeper; unitSeconds = ([double]$rockSpec.startMa * 1e6 * $Script:LadderSecondsPerJulianYear)
                fraction = $null; hasPosition = $false
                valueText = "$($rockSpec.name) $startMaText Ma"
                percentText = '--'; percentReason = 'no end defined'
                uncertaintyText = $uncDisplay; uncertaintyReason = $detailNoteText
                provenance = 'S'; source = $rockSource; openEnded = $true; detailNote = $detailNoteText
            }
            $longerRungs.Add($rockEntry)
            $readingsList.Add((New-LadderRungReading `
                -Key "rung:$rockId" `
                -Value $rockEntry.valueText `
                -Provenance 'S' `
                -Source $rockSource `
                -ObservedAtUtc $observedDateTime `
                -Note $detailNoteText))
        } elseif ($rockKind -eq 'gigayear') {
            $solarAgeGa = [double]$rockSpec.ageMa / 1000.0
            $gigayearNumber = [int][Math]::Floor($solarAgeGa) + 1
            $gigayearFraction = $solarAgeGa - [Math]::Floor($solarAgeGa)
            $gigayearUncPercent = ([double]$rockSpec.uncertaintyMa / 1000.0) * 100.0
            $gigayearPercentText = Format-LadderPercent -Percent ($gigayearFraction * 100.0) -UncertaintyPercent $gigayearUncPercent -TargetDecimals 2
            $solarAgeMaText = ([double]$rockSpec.ageMa).ToString('0.0', $invariantCulture)
            $solarUncMaText = ([double]$rockSpec.uncertaintyMa).ToString('0.00', $invariantCulture)
            $rockEntry = [ordered]@{
                id = $rockId; name = $rockId; labelName = "$($gigayearNumber)th gigayear"; group = 'cosmos'
                keeper = [string]$rockSpec.keeper; unitSeconds = (1.0e9 * $Script:LadderSecondsPerJulianYear)
                fraction = $gigayearFraction; hasPosition = $true
                valueText = "$($gigayearNumber)th Ga ($gigayearPercentText)"
                percentText = $gigayearPercentText
                uncertaintyText = "$plusMinusGlyph $solarUncMaText Ma"
                provenance = 'S'; source = $rockSource; openEnded = $false
                detailNote = "solar system $solarAgeMaText $plusMinusGlyph $solarUncMaText Ma ($($rockSpec.method))"
            }
            $longerRungs.Add($rockEntry)
            $readingsList.Add((New-LadderRungReading `
                -Key "rung:$rockId" `
                -Value $rockEntry.valueText `
                -Provenance 'S' `
                -Source $rockSource `
                -ObservedAtUtc $observedDateTime))
        } elseif ($rockKind -eq 'ga') {
            $universeAgeGa = [double]$rockSpec.ageGa
            $universeUncGa = [double]$rockSpec.uncertaintyGa
            $universeAgeText = $universeAgeGa.ToString('0.000', $invariantCulture)
            $universeUncText = $universeUncGa.ToString('0.000', $invariantCulture)
            $leftEdgeText = "start $midDotGlyph --"
            $rockEntry = [ordered]@{
                id = $rockId; name = $rockId; labelName = [string]$rockSpec.name; group = 'cosmos'
                keeper = [string]$rockSpec.keeper; unitSeconds = ($universeAgeGa * 1e9 * $Script:LadderSecondsPerJulianYear)
                fraction = $null; hasPosition = $false; leftEdge = $leftEdgeText
                valueText = "$universeAgeText Ga"
                percentText = '--'; percentReason = 'no end defined'
                uncertaintyText = "$plusMinusGlyph $universeUncText Ga"
                provenance = 'S'; source = $rockSource; openEnded = $true
                detailNote = "$($rockSpec.note)"
            }
            $longerRungs.Add($rockEntry)
            $readingsList.Add((New-LadderRungReading `
                -Key "rung:$rockId" `
                -Value $rockEntry.valueText `
                -Provenance 'S' `
                -Source $rockSource `
                -ObservedAtUtc $observedDateTime `
                -Note ([string]$rockSpec.note)))
        }
    }

    # 5. Handover point: where rock uncertainty (> ~30 yr) overtakes laptop clock uncertainty.
    $ageRung = $longerRungs | Where-Object { $_.id -eq 'age' } | Select-Object -First 1
    $rockHandoverSec = if ($null -ne $ageRung -and $null -ne $ageRung.uncertaintyYears) {
        [double]$ageRung.uncertaintyYears * $Script:LadderSecondsPerJulianYear
    } else {
        30.0 * $Script:LadderSecondsPerJulianYear
    }
    if ($null -ne $numericUncertaintySec) {
        $laptopUncDisplay = "$plusMinusGlyph $liveUncSecText s"
        # Clarity pass: plain words for the handover (no "open-ended", no "vs"); kept short enough
        # that the 100-column divider keeps its trailing rule glyphs even with 3-4 decimal +- values.
        $handoverDescription = "from here up, rock dates ($plusMinusGlyph $($ageRung.uncertaintyYears) yr+) outweigh your laptop's $laptopUncDisplay; no end yet, so no %"
    } else {
        $handoverDescription = "from here up, dates come from rock and stars ($plusMinusGlyph $($ageRung.uncertaintyYears) yr or more); no end yet, so no %"
    }
    $handoverInfo = [ordered]@{
        beforeRungId    = 'age'
        rockUncSeconds  = $rockHandoverSec
        laptopUncSec    = $numericUncertaintySec
        description     = $handoverDescription
    }

    # 6. All of time (1 ys .. age of universe on one log ruler).
    $minSeconds = [double]$allOfTimeBounds.minSeconds
    $universeRung = $longerRungs | Where-Object { $_.id -eq 'universe' } | Select-Object -First 1
    $maxSeconds = [double]$universeRung.unitSeconds
    $logMin = [Math]::Log10($minSeconds)
    $logMax = [Math]::Log10($maxSeconds)
    $logSpan = $logMax - $logMin

    $oneSecondNormalized = (0.0 - $logMin) / $logSpan
    if ($null -ne $numericUncertaintySec -and $numericUncertaintySec -gt 0.0) {
        $liveUncNormalized = ([Math]::Log10($numericUncertaintySec) - $logMin) / $logSpan
        $liveUncLabelText = "$plusMinusGlyph $liveUncSecText s"
    } else {
        $liveUncNormalized = $null
        $liveUncLabelText = "$plusMinusGlyph -- ($UncertaintyReason)"
    }

    $allOfTimeData = [ordered]@{
        minSeconds           = $minSeconds
        maxSeconds           = $maxSeconds
        logMin               = $logMin
        logMax               = $logMax
        zBosonSeconds        = [double]$allOfTimeBounds.zBosonLifetimeSeconds
        zBosonSource         = [string]$allOfTimeBounds.zBosonSource
        leftBoundText        = '--'
        # Z lifetime = hbar / Gamma_Z = 6.582119569e-25 GeV s / (2.4955 +/- 0.0023 GeV) (PDG 2024)
        # = (2.638 +/- 0.002) x 10^-25 s; the +/- is carried from the measured width.
        # Said in yoctoseconds so it reads against the ruler's 1 ys edge: 0.2638 ys is left of it.
        leftBoundReason      = "the Z boson lives 0.2638 $plusMinusGlyph 0.0002 ys"
        rightBoundText       = '--'
        rightBoundReason     = 'before the universe began, as read through the standard model'
        oneSecondNormalized  = $oneSecondNormalized
        liveUncSeconds       = $numericUncertaintySec
        liveUncNormalized    = $liveUncNormalized
        liveUncText          = $liveUncLabelText
    }

    $allRungsList = New-Object System.Collections.Generic.List[object]
    foreach ($item in $shorterRungs) { $allRungsList.Add($item) }
    $allRungsList.Add($secondRung)
    foreach ($item in $longerRungs) { $allRungsList.Add($item) }

    return [ordered]@{
        totalRungs            = $allRungsList.Count
        allRungs              = $allRungsList.ToArray()
        shorterRungs          = $shorterRungs.ToArray()
        secondRung            = $secondRung
        longerRungs           = $longerRungs.ToArray()
        handover              = $handoverInfo
        solarStandIn          = $solarStandIn
        sunriseSunset         = $solarInfo
        lunar                 = $lunarInfo
        solstice              = $solsticeInfo
        isoWeek               = $isoWeekInfo
        decadeAlt             = [ordered]@{ label = $altDecadeLabel; percentText = $altDecadePercentText }
        allOfTime             = $allOfTimeData
        utcNow                = $utcDateTime
        localWallDateTime     = $localWallDateTime
        localUtcOffsetMinutes = [int]$LocalUtcOffset.TotalMinutes
        uncertaintyReason     = $UncertaintyReason
        observedAtUtc         = $observedDateTime
        ageSeconds            = $AgeSeconds
        readings              = $readingsList.ToArray()
    }
}
