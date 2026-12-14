<#
Script: 02-since-breakfast/sources/PeerSource.ps1
What it does:
  Peer source plugin (see FORMAT.md): reads another machine in the house that runs since breakfast
  with -Serve (a spare laptop or the Pi), from its /model.json, and takes only the live readings
  it measured itself: label 'M' in its model. Its 'C' readings are left out, because their inputs
  are only names and this machine cannot check that each was measured there; its 'S' readings are
  left out (someone else's statement, passed on); so is any reading whose source starts with
  'peer ' (a relay from another peer), every replay row and every unknown quantity. What is taken
  was measured there, not here, so it is labelled S (stated by the peer, which is named) and keeps
  the peer's own bound, reason and observation time, so its age is honest.
  One reading this machine cannot accept (New-HouseReading refuses it, or its time does not parse)
  is skipped and stands as one reading with no value and 'peer reading rejected: <why>'; the rest
  of the peer is kept. A reading stamped more than 60 s after it arrived here means the peer's
  clock is ahead, so its true age cannot be known: it keeps its place with no value and the reason
  'peer clock ahead by N s' (the receive time as its time), rather than a value whose age would be
  invented.
Inputs:
  config.json (one folder up) 'peers': [{ "name": "spare laptop", "url": "http://<address>:8643" }].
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
# A peer reading stamped further than this after it arrived here is from a clock that runs ahead.
# WHY: a few seconds of drift between two clocks, plus the round trip, is not worth dropping a
# reading for; a stamp a whole minute ahead is a clock that is wrong, not drift.
$Script:PeerSourceClockAheadSeconds = 60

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
      Pure. Turns one peer's /model.json text into readings labelled S with the peer named. Takes
      only the peer's own live M readings of a known quantity, never a relay ('peer ...' source).
      A reading that cannot be accepted becomes one no-value reading 'peer reading rejected: ...';
      a reading stamped more than 60 s after ObservedUtc becomes a no-value reading 'peer clock
      ahead by N s' stamped ObservedUtc.
    Inputs:
      JsonText [string], PeerName [string], RoundTripSeconds [double or $null], ObservedUtc
      [DateTime] (when the answer arrived here, UTC; used when the peer gave no time, and as the
      reference for a clock that is ahead).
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
    $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
    $receivedUtc = $ObservedUtc.ToUniversalTime()
    foreach ($peerReading in @($model.here.readings)) {
        if ($null -eq $peerReading) { continue }
        if ([string]$peerReading.kind -eq 'replay') { continue }
        # Only what the peer measured itself: M there, and not passed on from another peer.
        if ([string]$peerReading.label -cne 'M') { continue }
        if (([string]$peerReading.source).StartsWith('peer ')) { continue }
        $quantityName = [string]$peerReading.quantity
        if ($Script:PeerSourceQuantities -notcontains $quantityName) { continue }
        $roomText = $PeerName + ' ' + [string]$peerReading.room
        $sensorText = [string]$peerReading.sensor
        if ([string]::IsNullOrWhiteSpace($sensorText)) { $sensorText = 'none' }
        $sourceText = 'peer ' + $PeerName + ' (' + [string]$peerReading.label + ' there, ' + [string]$peerReading.source + ')' + $tripText
        try {
            $observedValue = $receivedUtc
            if ($null -ne $peerReading.observed_utc -and -not [string]::IsNullOrWhiteSpace([string]$peerReading.observed_utc)) {
                $observedValue = $peerReading.observed_utc
                # PowerShell 7's ConvertFrom-Json gives a DateTime, Windows PowerShell 5.1 a string.
                # A stamp with no zone is taken as UTC on both engines, as the string parse does.
                if ($observedValue -is [DateTime]) {
                    if ($observedValue.Kind -eq [DateTimeKind]::Unspecified) { $observedValue = [DateTime]::SpecifyKind($observedValue, [DateTimeKind]::Utc) }
                    $observedValue = $observedValue.ToUniversalTime()
                } else {
                    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
                    $observedValue = [DateTime]::Parse([string]$observedValue, $invariantCulture, $styles)
                }
            }
            $aheadSeconds = ($observedValue - $receivedUtc).TotalSeconds
            if ($aheadSeconds -gt $Script:PeerSourceClockAheadSeconds) {
                $aheadText = ([Math]::Round($aheadSeconds)).ToString('0', $invariantCulture)
                $readingList.Add((New-HouseReading -Room $roomText -Sensor $sensorText -Quantity $quantityName -Reason ('peer clock ahead by ' + $aheadText + ' s') `
                            -Label 'S' -Source $sourceText -Kind 'live' -ObservedUtc $receivedUtc -StepC $peerReading.step_c))
                continue
            }
            $readingList.Add((New-HouseReading -Room $roomText -Sensor $sensorText -Quantity $quantityName `
                        -Celsius $peerReading.celsius -UncertaintyC $peerReading.uncertainty_c -UncertaintyReason ([string]$peerReading.uncertainty_reason) `
                        -Reason ([string]$peerReading.reason) -StepC $peerReading.step_c -Label 'S' -Source $sourceText -Kind 'live' -ObservedUtc $observedValue -Note ([string]$peerReading.note)))
        } catch {
            $rejectText = 'peer reading rejected: ' + ($_.Exception.Message -replace '\r?\n', ' ')
            $readingList.Add((New-HouseReading -Room $roomText -Sensor $sensorText -Quantity $quantityName -Reason $rejectText `
                        -Label 'S' -Source $sourceText -Kind 'live' -ObservedUtc $receivedUtc))
        }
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
