<#
Script: 02-since-breakfast/sources/WeatherGovSource.ps1
What it does:
  Source plugin "WeatherGov" for chapter 2 (since breakfast). It reads the latest outside air
  temperature observed at the nearest US National Weather Service (NWS) station, using the public
  NWS API at api.weather.gov. The flow is three requests:
    1. GET {base}/points/{lat},{lon}                       -> properties.observationStations (a URL)
    2. GET that stations URL                               -> features[0].properties.stationIdentifier
    3. GET {base}/stations/{id}/observations/latest        -> properties.temperature, properties.timestamp
  The reading is labelled 'S' (stated by someone else: the NWS station). Its age comes from the
  observation's own timestamp, not from the instant this laptop received it.
Inputs:
  A location (latitude and longitude in decimal degrees) passed as parameters or as the config
  hashtable key `location` = @{ latitude = ..; longitude = .. }. There is NO default location:
  with none configured the reading is $null with the reason 'location not set'.
Outputs:
  Hashtable readings from New-HouseReading (see HouseReading.ps1). Never throws from the live
  function; every failure becomes one reading with celsius = $null and a reason.
Units:
  Degrees Celsius (C) in readings. Coordinates in decimal degrees, rounded to 2 decimals before
  being sent (about 1 km), so the laptop does not reveal a precise home position.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command New-HouseReading -ErrorAction SilentlyContinue)) {
    $weatherGovSourceDir = $PSScriptRoot
    . (Join-Path (Join-Path $weatherGovSourceDir '..') 'HouseReading.ps1')
}

# Generic client name sent with every request. The NWS API documentation says "A User Agent is
# required to identify your application" (https://www.weather.gov/documentation/services-web-api).
# It carries no email, name or place on purpose (chapter rule: no personal data in requests).
$Script:WeatherGovUserAgent = 'hummer-since-breakfast/0.1 (personal project)'

# Production API root. Tests pass -BaseUrl to point at a loopback fake instead.
$Script:WeatherGovDefaultBaseUrl = 'https://api.weather.gov'

# Decimals kept on coordinates before sending. 2 decimals is about 1.1 km of latitude, enough to
# pick the nearest station and no finer than needed.
$Script:WeatherGovCoordinateDecimals = 2

# Absolute-bound table for ASOS ambient (air) temperature, from the ASOS User's Guide (NOAA, DoD,
# FAA, US Navy; March 1998), Table 1 "Temperature Sensor--Range, Accuracy Resolution":
#   -80 F to -58 F : RMSE 1.8 F, max error +-3.6 F
#   -58 F to +122 F: RMSE 0.9 F, max error +-1.8 F
#  +122 F to +130 F: RMSE 1.8 F, max error +-3.6 F
# The bound used here is the MAX error (an absolute bound), not the RMSE. A difference of 1.8 F is
# exactly 1.0 K (1 K = 1.8 F), so +-1.8 F = +-1.0 C and +-3.6 F = +-2.0 C.
# Each row: low and high of the range in F, and the max error converted to C-sized degrees.
$Script:WeatherGovAsosAirBounds = @(
    @{ LowF = -80.0;  HighF = -58.0;  MaxErrorC = 2.0 },
    @{ LowF = -58.0;  HighF = 122.0;  MaxErrorC = 1.0 },
    @{ LowF = 122.0;  HighF = 130.0;  MaxErrorC = 2.0 }
)

function ConvertTo-WeatherGovCoordinateText {
    <#
    What it does:
      Rounds one coordinate to the configured decimals and writes it with a '.' decimal point
      whatever the machine's culture is.
    Inputs:
      Value [double] - degrees.
    Outputs:
      [string] such as '39.12' or '-94.58'.
    #>
    param([Parameter(Mandatory = $true)][double]$Value)
    $rounded = [Math]::Round($Value, $Script:WeatherGovCoordinateDecimals, [System.MidpointRounding]::AwayFromZero)
    $text = $rounded.ToString('F' + $Script:WeatherGovCoordinateDecimals, [System.Globalization.CultureInfo]::InvariantCulture)
    if ($text -eq ('-0.' + ('0' * $Script:WeatherGovCoordinateDecimals))) { $text = $text.Substring(1) }
    return $text
}

function Get-WeatherGovPointsPath {
    <#
    What it does:
      Builds the URL path for step 1, with both coordinates rounded to 2 decimals.
    Inputs:
      Latitude [double] (-90..90), Longitude [double] (-180..180), in decimal degrees.
    Outputs:
      [string] such as '/points/39.12,-94.58'.
    #>
    param(
        [Parameter(Mandatory = $true)][double]$Latitude,
        [Parameter(Mandatory = $true)][double]$Longitude
    )
    return '/points/' + (ConvertTo-WeatherGovCoordinateText -Value $Latitude) + ',' + (ConvertTo-WeatherGovCoordinateText -Value $Longitude)
}

function Get-WeatherGovLocation {
    <#
    What it does:
      Pulls a usable location out of a config object. No default is ever supplied.
    Inputs:
      Config - a hashtable or PSCustomObject that may have a `location` key holding latitude and
               longitude (numbers or numeric text, decimal degrees); or $null.
    Outputs:
      Ordered hashtable { ok = $bool; latitude; longitude; reason }. ok is $false with reason
      'location not set' when absent, or a specific reason when present but invalid.
    #>
    param($Config = $null)
    $notSet = [ordered]@{ ok = $false; latitude = $null; longitude = $null; reason = 'location not set' }
    if ($null -eq $Config) { return $notSet }
    $locationValue = $null
    if ($Config -is [System.Collections.IDictionary]) {
        if ($Config.Contains('location')) { $locationValue = $Config['location'] }
    } elseif ($null -ne $Config.PSObject.Properties['location']) {
        $locationValue = $Config.location
    }
    if ($null -eq $locationValue) { return $notSet }
    $latRaw = $null
    $lonRaw = $null
    if ($locationValue -is [System.Collections.IDictionary]) {
        if ($locationValue.Contains('latitude')) { $latRaw = $locationValue['latitude'] }
        if ($locationValue.Contains('longitude')) { $lonRaw = $locationValue['longitude'] }
    } else {
        if ($null -ne $locationValue.PSObject.Properties['latitude']) { $latRaw = $locationValue.latitude }
        if ($null -ne $locationValue.PSObject.Properties['longitude']) { $lonRaw = $locationValue.longitude }
    }
    if ($null -eq $latRaw -or $null -eq $lonRaw) { return $notSet }
    $latitude = 0.0
    $longitude = 0.0
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $numberStyle = [System.Globalization.NumberStyles]::Float
    if (-not [double]::TryParse(([string]$latRaw), $numberStyle, $inv, [ref]$latitude) -or
        -not [double]::TryParse(([string]$lonRaw), $numberStyle, $inv, [ref]$longitude)) {
        return [ordered]@{ ok = $false; latitude = $null; longitude = $null; reason = 'location is not a pair of numbers' }
    }
    # Valid ranges of geographic coordinates: latitude -90..90, longitude -180..180 degrees.
    if ([double]::IsNaN($latitude) -or [double]::IsNaN($longitude) -or $latitude -lt -90.0 -or $latitude -gt 90.0 -or $longitude -lt -180.0 -or $longitude -gt 180.0) {
        return [ordered]@{ ok = $false; latitude = $null; longitude = $null; reason = 'location is outside -90..90 / -180..180 degrees' }
    }
    return [ordered]@{ ok = $true; latitude = $latitude; longitude = $longitude; reason = '' }
}

function Get-WeatherGovAirBoundC {
    <#
    What it does:
      Looks up the ASOS stated maximum error for an ambient temperature, using the table above.
    Inputs:
      Celsius [double] - the observed air temperature in C.
    Outputs:
      [double] bound in C-sized degrees, or $null when the value lies outside the specified
      -80 F .. +130 F range (the guide states nothing there).
    #>
    param([Parameter(Mandatory = $true)][double]$Celsius)
    $fahrenheit = ($Celsius * 1.8) + 32.0
    # Check the widest-accuracy edge rows last so the central row wins on the shared edges.
    foreach ($row in @($Script:WeatherGovAsosAirBounds[1], $Script:WeatherGovAsosAirBounds[0], $Script:WeatherGovAsosAirBounds[2])) {
        if ($fahrenheit -ge $row.LowF -and $fahrenheit -le $row.HighF) { return [double]$row.MaxErrorC }
    }
    return $null
}

function New-WeatherGovFailureReading {
    <#
    What it does:
      Builds the single "unknown" reading every failure path returns.
    Inputs:
      Reason [string] - why there is no value. StationId [string] - station if known.
      ObservedUtc - receive instant, or $null.
    Outputs:
      A New-HouseReading hashtable with celsius = $null.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Reason,
        [string]$StationId = '',
        [string]$Provider = '',
        $ObservedUtc = $null
    )
    $sensorName = 'nws:unknown'
    $sourceText = 'US National Weather Service (api.weather.gov)'
    if (-not [string]::IsNullOrWhiteSpace($StationId)) {
        $sensorName = 'nws:' + $StationId
        $sourceText = "US National Weather Service, station $StationId"
    }
    return (New-HouseReading -Room 'outside' -Sensor $sensorName -Quantity 'outside air' `
            -Celsius $null -Reason $Reason -Label 'S' -Source $sourceText -Kind 'live' -ObservedUtc $ObservedUtc)
}

function Get-WeatherGovSourceInfo {
    <#
    What it does:
      Describes this source for the registry (see FORMAT.md).
    Inputs:
      none.
    Outputs:
      Ordered hashtable name, kind, label, quantity, bound, bound_source, platforms, needs.
    #>
    return [ordered]@{
        name         = 'nws outside air'
        kind         = 'live'
        label        = 'S'
        quantity     = 'outside air'
        bound        = 1.0
        bound_source = "ASOS User's Guide (1998) table 1: max error 1.8 F (1.0 C) from -58 to 122 F; ASOS stations only"
        platforms    = @('windows', 'linux')
        needs        = 'a location'
    }
}

function Test-WeatherGovSourceAvailable {
    <#
    What it does:
      Reports whether the source can run: only when config.json (one folder up) holds a location.
      Quick and read-only: it reads one small file and makes no network call.
    Inputs:
      none.
    Outputs:
      [ordered]@{ available = $bool; reason = '...' }. Never throws.
    #>
    try {
        $configFile = Join-Path (Join-Path $PSScriptRoot '..') 'config.json'
        if (-not (Test-Path -LiteralPath $configFile)) {
            return [ordered]@{ available = $false; reason = 'location not set' }
        }
        $configObject = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
        $location = Get-WeatherGovLocation -Config $configObject
        return [ordered]@{ available = [bool]$location.ok; reason = $location.reason }
    } catch {
        return [ordered]@{ available = $false; reason = 'config.json could not be read' }
    }
}

function Build-WeatherGovReadings {
    <#
    What it does:
      Pure. Turns the text of one NWS observations/latest response into one house reading.
    Inputs:
      ObservationJson [string] - the response body.
      StationId [string]       - the station the observation came from (e.g. 'KXYZ').
      Provider [string]        - the station record's 'provider' (e.g. 'ASOS-HFM', 'MesoWest'). The
                                 ASOS accuracy is used only when it starts with 'ASOS'; any other
                                 or no provider gives the bound '--' with that reason.
      ObservedUtc [DateTime]   - the instant this machine received the response. Kept only in the
                                 note; the reading's own time is the observation timestamp.
    Outputs:
      A one-element array holding a New-HouseReading hashtable. celsius is $null with a reason
      when the value, its unit, or its timestamp is missing or not understood.
    Units:
      Input value in degrees C (unitCode wmoUnit:degC is the only unit handled; any other unit
      gives $null with a reason, because no other unit is documented for this field here).
    #>
    param(
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$ObservationJson,
        [string]$StationId = '',
        [string]$Provider = '',
        $ObservedUtc = $null
    )
    $parsed = $null
    try {
        $parsed = $ObservationJson | ConvertFrom-Json
    } catch {
        return @(New-WeatherGovFailureReading -Reason 'station answer was not valid json' -StationId $StationId -ObservedUtc $ObservedUtc)
    }
    if ($null -eq $parsed -or $null -eq $parsed.properties) {
        return @(New-WeatherGovFailureReading -Reason 'station answer had no observation' -StationId $StationId -ObservedUtc $ObservedUtc)
    }
    $properties = $parsed.properties

    # Observation time: pwsh 7 turns ISO text into DateTime while 5.1 leaves a string; accept both.
    $observationTimeUtc = $null
    $timestampRaw = $properties.timestamp
    if ($timestampRaw -is [DateTime]) {
        $observationTimeUtc = ([DateTime]$timestampRaw).ToUniversalTime()
    } elseif (-not [string]::IsNullOrWhiteSpace([string]$timestampRaw)) {
        $parsedOffset = [DateTimeOffset]::MinValue
        $styles = [System.Globalization.DateTimeStyles]::AssumeUniversal
        if ([DateTimeOffset]::TryParse([string]$timestampRaw, [System.Globalization.CultureInfo]::InvariantCulture, $styles, [ref]$parsedOffset)) {
            $observationTimeUtc = $parsedOffset.UtcDateTime
        }
    }

    $stationText = $StationId
    if ([string]::IsNullOrWhiteSpace($stationText) -and -not [string]::IsNullOrWhiteSpace([string]$properties.stationId)) {
        $stationText = [string]$properties.stationId
    }

    $temperature = $properties.temperature
    if ($null -eq $temperature -or $null -eq $temperature.value) {
        return @(New-WeatherGovFailureReading -Reason 'station reported no temperature' -StationId $stationText -ObservedUtc $observationTimeUtc)
    }
    if ($null -eq $observationTimeUtc) {
        # A value with no observation time cannot be aged, so it must not be shown as current.
        return @(New-WeatherGovFailureReading -Reason 'station gave no observation time' -StationId $stationText -ObservedUtc $null)
    }
    $unitCode = [string]$temperature.unitCode
    if ($unitCode -ne 'wmoUnit:degC') {
        return @(New-WeatherGovFailureReading -Reason "temperature unit '$unitCode' not handled" -StationId $stationText -ObservedUtc $observationTimeUtc)
    }
    $celsius = 0.0
    $numberStyle = [System.Globalization.NumberStyles]::Float
    $valueText = [string]::Format([System.Globalization.CultureInfo]::InvariantCulture, '{0}', $temperature.value)
    if (-not [double]::TryParse($valueText, $numberStyle, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$celsius) -or [double]::IsNaN($celsius) -or [double]::IsInfinity($celsius)) {
        return @(New-WeatherGovFailureReading -Reason 'station temperature was not a number' -StationId $stationText -ObservedUtc $observationTimeUtc)
    }

    # QC flag X: the station's value failed NWS quality control, so it is not shown at all.
    if ([string]$temperature.qualityControl -eq 'X') {
        return @(New-WeatherGovFailureReading -Reason 'station value failed quality control (qc flag X)' -StationId $stationText -ObservedUtc $observationTimeUtc)
    }
    $boundC = $null
    $boundReason = ''
    if ($Provider -notmatch '^ASOS') {
        # weather.gov names the network only in the station record's provider field; the ASOS
        # guide's accuracy is not lent to other networks (see research/weather-gov.md).
        if ([string]::IsNullOrWhiteSpace($Provider)) { $boundReason = 'station network not stated, so the ASOS accuracy is not assumed' }
        else { $boundReason = 'accuracy not stated for ' + $Provider + ' stations' }
    } else {
        $boundC = Get-WeatherGovAirBoundC -Celsius $celsius
        if ($null -eq $boundC) { $boundReason = 'outside the -80 to 130 F range the ASOS guide gives accuracy for' }
    }

    $noteParts = @()
    if (-not [string]::IsNullOrWhiteSpace([string]$temperature.qualityControl)) {
        $noteParts += ('qc flag ' + [string]$temperature.qualityControl)
    }
    if ($null -ne $ObservedUtc) {
        $noteParts += ('received ' + ([DateTime]$ObservedUtc).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture))
    }

    $sensorName = 'nws:unknown'
    $sourceText = 'US National Weather Service (api.weather.gov)'
    if (-not [string]::IsNullOrWhiteSpace($stationText)) {
        $sensorName = 'nws:' + $stationText
        $sourceText = "US National Weather Service, station $stationText"
    }
    return @(New-HouseReading -Room 'outside' -Sensor $sensorName -Quantity 'outside air' `
            -Celsius $celsius -UncertaintyC $boundC -UncertaintyReason $boundReason `
            -Label 'S' -Source $sourceText -Kind 'live' -ObservedUtc $observationTimeUtc `
            -Note ($noteParts -join '; '))
}

function Invoke-WeatherGovGet {
    <#
    What it does:
      One HTTP GET with the generic User-Agent and a timeout. Returns the body text.
    Inputs:
      Url [string] absolute http(s) URL. TimeoutSeconds [int] (default 10: long enough for a
      slow home link, short enough that a stuck server never hangs the screen).
    Outputs:
      [string] body. Throws on any HTTP or network error (callers catch and convert).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Url,
        [int]$TimeoutSeconds = 10
    )
    $headers = @{ 'User-Agent' = $Script:WeatherGovUserAgent; 'Accept' = 'application/geo+json' }
    $response = Invoke-WebRequest -Uri $Url -Headers $headers -UseBasicParsing -TimeoutSec $TimeoutSeconds -ErrorAction Stop
    # For content types it does not know (such as application/geo+json) Invoke-WebRequest hands back
    # raw bytes instead of text, so decode them as UTF-8, which JSON requires.
    if ($response.Content -is [byte[]]) {
        return [System.Text.Encoding]::UTF8.GetString([byte[]]$response.Content)
    }
    return [string]$response.Content
}

function ConvertTo-WeatherGovRebasedUrl {
    <#
    What it does:
      Keeps only the path and query of a URL the API handed back and puts it on our own base URL.
      This means the program only ever talks to the base it was told to use.
    Inputs:
      ReturnedUrl [string], BaseUrl [string].
    Outputs:
      [string] absolute URL, or $null when ReturnedUrl is not an absolute URL.
    #>
    param([string]$ReturnedUrl, [Parameter(Mandatory = $true)][string]$BaseUrl)
    $parsedUri = $null
    if (-not [Uri]::TryCreate($ReturnedUrl, [UriKind]::Absolute, [ref]$parsedUri)) { return $null }
    return ($BaseUrl.TrimEnd('/') + $parsedUri.PathAndQuery)
}

function Read-WeatherGovSource {
    <#
    What it does:
      Live read: location -> points -> stations -> latest observation -> reading.
    Inputs:
      Config [hashtable or object] - may hold `location`; if omitted, config.json one folder up
        is read. Latitude/Longitude [double] - override Config when both are given.
      BaseUrl [string] - API root; default https://api.weather.gov. Tests point it at a loopback.
      TimeoutSeconds [int] - per request timeout.
      NowUtc [DateTime] - receive instant, injectable for tests; default is the live clock.
    Outputs:
      An array with one reading. Never throws; on failure celsius is $null with the reason.
    #>
    param(
        $Config = $null,
        $Latitude = $null,
        $Longitude = $null,
        [string]$BaseUrl = $Script:WeatherGovDefaultBaseUrl,
        [int]$TimeoutSeconds = 10,
        $NowUtc = $null
    )
    $stationId = ''
    try {
        if ($null -ne $Latitude -and $null -ne $Longitude) {
            $Config = @{ location = @{ latitude = $Latitude; longitude = $Longitude } }
        } elseif ($null -eq $Config) {
            $configFile = Join-Path (Join-Path $PSScriptRoot '..') 'config.json'
            if (Test-Path -LiteralPath $configFile) {
                $Config = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json
            }
        }
        $location = Get-WeatherGovLocation -Config $Config
        if (-not $location.ok) {
            return @(New-WeatherGovFailureReading -Reason $location.reason)
        }

        $pointsUrl = $BaseUrl.TrimEnd('/') + (Get-WeatherGovPointsPath -Latitude $location.latitude -Longitude $location.longitude)
        $pointsJson = (Invoke-WeatherGovGet -Url $pointsUrl -TimeoutSeconds $TimeoutSeconds) | ConvertFrom-Json
        $stationsUrl = ConvertTo-WeatherGovRebasedUrl -ReturnedUrl ([string]$pointsJson.properties.observationStations) -BaseUrl $BaseUrl
        if ($null -eq $stationsUrl) {
            return @(New-WeatherGovFailureReading -Reason 'no station list for this location')
        }

        $stationsJson = (Invoke-WeatherGovGet -Url $stationsUrl -TimeoutSeconds $TimeoutSeconds) | ConvertFrom-Json
        $firstStation = @($stationsJson.features) | Select-Object -First 1
        if ($null -eq $firstStation -or [string]::IsNullOrWhiteSpace([string]$firstStation.properties.stationIdentifier)) {
            return @(New-WeatherGovFailureReading -Reason 'no station near this location')
        }
        $stationId = [string]$firstStation.properties.stationIdentifier
        # Station ids go into a URL path, so allow letters and digits only.
        if ($stationId -notmatch '^[A-Za-z0-9]{3,8}$') {
            return @(New-WeatherGovFailureReading -Reason 'station id was not understood')
        }

        $observationUrl = $BaseUrl.TrimEnd('/') + '/stations/' + $stationId + '/observations/latest'
        $observationJson = Invoke-WeatherGovGet -Url $observationUrl -TimeoutSeconds $TimeoutSeconds
        $receivedUtc = $NowUtc
        if ($null -eq $receivedUtc) { $receivedUtc = [DateTime]::UtcNow }
        return @(Build-WeatherGovReadings -ObservationJson $observationJson -StationId $stationId -Provider ([string]$firstStation.properties.provider) -ObservedUtc $receivedUtc)
    } catch {
        return @(New-WeatherGovFailureReading -Reason ('weather service not reachable: ' + $_.Exception.Message) -StationId $stationId)
    }
}
