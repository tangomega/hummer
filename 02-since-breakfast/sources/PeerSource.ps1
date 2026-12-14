<#
Script: 02-since-breakfast/sources/PeerSource.ps1
What it does:
  Peer source plugin (see FORMAT.md): reads another machine in the house that runs since breakfast
  with -Serve (a spare laptop or the Pi), from its /model.json, and takes the live readings it
  measured itself ('here' in its model). They were measured there, not here, so they are labelled
  S (stated by the peer, which is named) and keep the peer's own bound, reason and observation
  time, so their age is honest. Replay rows are never taken from a peer.
Inputs:
  config.json (one folder up) 'peers': [{ "name": "spare laptop", "url": "http://192.168.1.20:8643" }].
Outputs:
  New-HouseReading hashtables; room is '<peer name> <room>'.
Units:
  Degrees Celsius; seconds for the round trip.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7. Requests go only to addresses typed
  into config.json, with a generic client name and no personal data.
#>

# 5 s: a machine on the same Wi-Fi answers in well under a second; longer means it is not there.
$Script:PeerSourceTimeoutSeconds = 5
$Script:PeerSourceUserAgent = 'hummer-since-breakfast/0.1 (personal project)'
$Script:PeerSourceQuantities = @('air', 'outside air', 'chip', 'battery', 'board')

function Get-PeerSourceInfo {
    <#
    What it does:
      Describes this source for the registry.
    Inputs:
      none.
    Outputs:
      Ordered hashtable (FORMAT.md rule 1).
    #>
    return [ordered]@{
        name         = 'peer machines in the house'
        kind         = 'live'
        label        = 'S'
        quantity     = 'chip'
        bound        = $null
        bound_source = 'each reading keeps the bound its own machine gives'
        platforms    = @('windows', 'linux')
        needs        = 'a peer address in config.json'
    }
}

function Get-PeerSourceList {
    <#
    What it does:
      The peers typed into config.json, as {name, url}; empty when none.
    Inputs:
      Config [object or $null] (read from config.json when $null).
    Outputs:
      [object[]]
    #>
    param($Config = $null)
    $configValue = $Config
    if ($null -eq $configValue) {
        $configFile = Join-Path (Join-Path $PSScriptRoot '..') 'config.json'
        if (Test-Path -LiteralPath $configFile) { $configValue = Get-Content -LiteralPath $configFile -Raw | ConvertFrom-Json }
    }
    $peerList = New-Object System.Collections.Generic.List[object]
    if ($null -eq $configValue -or $null -eq $configValue.peers) { return @() }
    foreach ($peerEntry in @($configValue.peers)) {
        if ([string]::IsNullOrWhiteSpace([string]$peerEntry.url)) { continue }
        $peerName = [string]$peerEntry.name
        if ([string]::IsNullOrWhiteSpace($peerName)) { $peerName = 'peer' }
        $peerList.Add([ordered]@{ name = $peerName; url = ([string]$peerEntry.url).TrimEnd('/') })
    }
    return $peerList.ToArray()
}

function Test-PeerSourceAvailable {
    <#
    What it does:
      Available when config.json names at least one peer. No network call.
    Inputs:
      none.
    Outputs:
      [ordered]@{ available; reason }. Never throws.
    #>
    try {
        $peers = @(Get-PeerSourceList)
        if ($peers.Count -eq 0) { return [ordered]@{ available = $false; reason = 'no peer set' } }
        return [ordered]@{ available = $true; reason = ([string]$peers.Count + ' peer(s) set') }
    } catch {
        return [ordered]@{ available = $false; reason = ('config.json not readable: ' + $_.Exception.Message) }
    }
}

function Build-PeerReadings {
    <#
    What it does:
      Pure. Turns one peer's /model.json text into readings labelled S with the peer named.
    Inputs:
      JsonText [string], PeerName [string], RoundTripSeconds [double or $null], ObservedUtc
      [DateTime] (when the answer arrived here; used only when the peer gave no time).
    Outputs:
      [object[]] readings.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$JsonText,
        [Parameter(Mandatory = $true)][string]$PeerName,
        $RoundTripSeconds = $null,
        [Parameter(Mandatory = $true)][DateTime]$ObservedUtc
    )
    $model = $JsonText | ConvertFrom-Json
    $readingList = New-Object System.Collections.Generic.List[object]
    $tripText = ''
    if ($null -ne $RoundTripSeconds) { $tripText = '; fetched in ' + ([double]$RoundTripSeconds).ToString('0.0', [System.Globalization.CultureInfo]::InvariantCulture) + ' s' }
    foreach ($peerReading in @($model.here.readings)) {
        if ($null -eq $peerReading) { continue }
        if ([string]$peerReading.kind -eq 'replay') { continue }
        $quantityName = [string]$peerReading.quantity
        if ($Script:PeerSourceQuantities -notcontains $quantityName) { continue }
        $observedValue = $ObservedUtc
        if ($null -ne $peerReading.observed_utc -and -not [string]::IsNullOrWhiteSpace([string]$peerReading.observed_utc)) {
            $observedValue = $peerReading.observed_utc
            if (-not ($observedValue -is [DateTime])) {
                $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
                $observedValue = [DateTime]::Parse([string]$observedValue, [System.Globalization.CultureInfo]::InvariantCulture, $styles)
            }
        }
        $sourceText = 'peer ' + $PeerName + ' (' + [string]$peerReading.label + ' there, ' + [string]$peerReading.source + ')' + $tripText
        $readingList.Add((New-HouseReading -Room ($PeerName + ' ' + [string]$peerReading.room) -Sensor ([string]$peerReading.sensor) -Quantity $quantityName `
                    -Celsius $peerReading.celsius -UncertaintyC $peerReading.uncertainty_c -UncertaintyReason ([string]$peerReading.uncertainty_reason) `
                    -Reason ([string]$peerReading.reason) -StepC $peerReading.step_c -Label 'S' -Source $sourceText -Kind 'live' -ObservedUtc $observedValue -Note ([string]$peerReading.note)))
    }
    return $readingList.ToArray()
}

function Read-PeerSource {
    <#
    What it does:
      Live. Asks each peer once. A peer that does not answer gives one reading with celsius $null
      and the reason. Never throws.
    Inputs:
      Config [object or $null].
    Outputs:
      [object[]] readings.
    #>
    param($Config = $null)
    $readingList = New-Object System.Collections.Generic.List[object]
    $peers = @()
    try { $peers = @(Get-PeerSourceList -Config $Config) } catch { $peers = @() }
    if ($peers.Count -eq 0) {
        $readingList.Add((New-HouseReading -Room 'peer' -Sensor 'none' -Quantity 'chip' -Reason 'no peer set' -Label 'S' -Source 'peer' -Kind 'live' -ObservedUtc ([DateTime]::UtcNow)))
        return $readingList.ToArray()
    }
    foreach ($peer in $peers) {
        $startUtc = [DateTime]::UtcNow
        try {
            $response = Invoke-WebRequest -Uri ($peer.url + '/model.json') -UseBasicParsing -TimeoutSec $Script:PeerSourceTimeoutSeconds -UserAgent $Script:PeerSourceUserAgent -ErrorAction Stop
            $endUtc = [DateTime]::UtcNow
            foreach ($reading in @(Build-PeerReadings -JsonText ([string]$response.Content) -PeerName $peer.name -RoundTripSeconds ($endUtc - $startUtc).TotalSeconds -ObservedUtc $endUtc)) { $readingList.Add($reading) }
        } catch {
            $readingList.Add((New-HouseReading -Room ($peer.name) -Sensor 'none' -Quantity 'chip' -Reason ('peer did not answer: ' + ($_.Exception.Message -replace '\r?\n', ' ')) -Label 'S' -Source ('peer ' + $peer.name) -Kind 'live' -ObservedUtc ([DateTime]::UtcNow)))
        }
    }
    return $readingList.ToArray()
}
