<#
Script: 02-since-breakfast/since-breakfast.ps1
What it does:
  Main entry point for chapter 2 ("is the kitchen colder than it was at breakfast?"). Builds the
  house model (HouseModel.ps1) and shows it as 100-column screens: home (the answer), rooms,
  the day so far, floor plan, how we know, the house as a heat machine, ladder of warmth and
  sensors. -Json prints the model itself; the screens are views of it.
Inputs:
  -Plain, -Json, -Width [int], -NoAnim, -Strict, -Version, -Offline (no network sources),
  -Screen ('', 'home', 'rooms', 'day', 'floor', 'know', 'heat', 'ladder', 'sensors', 'all'),
  -ReplayDay 'yyyy-MM-dd' (which recorded day to replay; default 2016-01-12),
  -ReplayTime 'HH:mm' (replay cursor time; default this machine's clock time),
  -Serve [-Port 8643] (phone page on the same Wi-Fi; stop with ctrl+c).
Outputs:
  24-bit ANSI screens, -Plain text screens, or the -Json model; exits 0 (ok), 1 (warn: an
  answer or a live source is '--'), 2 (usage), 3 (warn under -Strict), 4 (crashed).
Units:
  Degrees Celsius; time constants in hours; ladder in kelvin; widths in columns.
Compatibility:
  Read-only except the derived-results cache in 02-since-breakfast/cache/. Strictly 7-bit
  ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

param(
    [switch]$Plain,
    [switch]$Json,
    [int]$Width = 0,
    [switch]$NoAnim,
    [switch]$Strict,
    [switch]$Version,
    [switch]$Offline,
    [string]$Screen = '',
    [string]$ReplayDay = '',
    [string]$ReplayTime = '',
    # Phone page: serve since breakfast to a phone on the same Wi-Fi (HousePhonePage.ps1).
    [switch]$Serve,
    [int]$Port = 8643
)

$Script:SinceBreakfastDir = $PSScriptRoot
$Script:SinceBreakfastRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$Script:SinceBreakfastSharedDir = Join-Path $Script:SinceBreakfastRepoRoot 'shared'
$Script:SinceBreakfastScreenIds = @('home', 'rooms', 'day', 'floor', 'know', 'heat', 'ladder', 'sensors')

# Load everything at script scope: a plugin dot-sourced inside a function would only define its
# functions inside that function (see SourceRegistry.ps1).
. (Join-Path $Script:SinceBreakfastSharedDir 'TangoShell.ps1')
. (Join-Path $Script:SinceBreakfastSharedDir 'TangoScreen.ps1')
. (Join-Path $Script:SinceBreakfastDir 'HouseReading.ps1')
. (Join-Path $Script:SinceBreakfastDir 'Breakfast.ps1')
. (Join-Path $Script:SinceBreakfastDir 'HeatMachine.ps1')
. (Join-Path $Script:SinceBreakfastDir 'SourceRegistry.ps1')
foreach ($pluginFile in (Get-SourcePluginFiles)) { . $pluginFile }
. (Join-Path $Script:SinceBreakfastSharedDir 'Ledger.ps1')
. (Join-Path $Script:SinceBreakfastDir 'HouseService.ps1')
. (Join-Path $Script:SinceBreakfastDir 'LiveRoom.ps1')
. (Join-Path $Script:SinceBreakfastDir 'HouseModel.ps1')
. (Join-Path $Script:SinceBreakfastDir 'SinceBreakfastScreens.ps1')
. (Join-Path $Script:SinceBreakfastDir 'HousePhonePage.ps1')
# Chapter 1's phone page lists this machine's Wi-Fi addresses; reused, not copied.
. (Join-Path (Join-Path $Script:SinceBreakfastRepoRoot '01-fraction-clock') 'PhonePage.ps1')

function Get-SinceBreakfastExitCode {
    <#
    What it does:
      Exit code from the model: 1 (warn) when the kitchen answer is '--' or any live reading has
      no value; 3 instead of 1 under -Strict; else 0.
    Inputs:
      Model [hashtable], Strict [switch].
    Outputs:
      [int] 0, 1 or 3.
    #>
    param([Parameter(Mandatory = $true)]$Model, [switch]$Strict)
    $hasWarning = $false
    if ($Model.replay.rooms[0].answer.verdict -eq 'unknown' -or $null -eq $Model.replay.rooms[0].answer.change_c) { $hasWarning = $true }
    # A source left unset on purpose (no location typed, -Offline) is a choice, not a failure.
    foreach ($liveReading in $Model.here.readings) {
        if ($null -ne $liveReading.celsius) { continue }
        if ([string]$liveReading.reason -eq 'location not set' -or ([string]$liveReading.reason).StartsWith('not asked')) { continue }
        $hasWarning = $true
    }
    if (-not $hasWarning) { return 0 }
    if ($Strict) { return 3 }
    return 1
}

function Write-SinceBreakfastUsageError {
    <#
    What it does:
      Builds a usage error in the house style ('x usage', why, try); the caller prints it and exits 2.
    Inputs:
      Why [string], Try [string], Json [switch], Plain [switch].
    Outputs:
      [string[]] lines.
    #>
    param([string]$Why, [string]$Try, [switch]$Json, [switch]$Plain)
    if ($Json) {
        return @(ConvertTo-Json -InputObject ([ordered]@{ app = 'since breakfast'; exit_code = 2; error = 'usage'; why = $Why; try = $Try }) -Depth 4)
    }
    $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
    Write-Output (Format-TangoInk -Text ([string][char]0x2715 + ' usage') -Ink 'fail' -ColorEnabled:$colorEnabled)
    foreach ($ledgerLine in (Format-TangoLedgerLine -Key 'why' -Value $Why -Width 100 -ValueInk 'bone' -ColorEnabled:$colorEnabled)) { Write-Output $ledgerLine }
    foreach ($ledgerLine in (Format-TangoLedgerLine -Key 'try' -Value $Try -Width 100 -ValueInk 'bone' -ColorEnabled:$colorEnabled)) { Write-Output $ledgerLine }
    Write-Output (Format-TangoExitLine -ExitCode 2 -ColorEnabled:$colorEnabled)
}

if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = 4
    try {
        Set-TangoConsoleUtf8
        $invariantCulture = [System.Globalization.CultureInfo]::InvariantCulture
        $appVersion = Get-SinceBreakfastVersion
        if ($Version) {
            if ($Json) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ app = 'since breakfast'; version = $appVersion }) -Depth 3) } else { Write-Output ('since breakfast ' + $appVersion) }
            exit 0
        }
        if ($Screen -ne '' -and -not (($Script:SinceBreakfastScreenIds + @('all')) -contains $Screen)) {
            Write-SinceBreakfastUsageError -Why ('no screen named "' + $Screen + '"') -Try ('-Screen ' + (($Script:SinceBreakfastScreenIds + @('all')) -join ', ')) -Json:$Json -Plain:$Plain; exit 2
        }
        $nowLocal = [DateTime]::Now
        $replayDayValue = $null
        if ($ReplayDay -ne '') {
            $parsedDay = [DateTime]::MinValue
            if (-not [DateTime]::TryParseExact($ReplayDay, 'yyyy-MM-dd', $invariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsedDay)) {
                Write-SinceBreakfastUsageError -Why ('replay day "' + $ReplayDay + '" is not yyyy-MM-dd') -Try '-ReplayDay 2016-01-12' -Json:$Json -Plain:$Plain; exit 2
            }
            $replayDayValue = $parsedDay
        }
        if ($ReplayTime -ne '') {
            $parsedTime = [DateTime]::MinValue
            if (-not [DateTime]::TryParseExact($ReplayTime, 'HH:mm', $invariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$parsedTime)) {
                Write-SinceBreakfastUsageError -Why ('replay time "' + $ReplayTime + '" is not HH:mm') -Try '-ReplayTime 11:30' -Json:$Json -Plain:$Plain; exit 2
            }
            # The cursor rule takes this machine's clock time of day; -ReplayTime replaces only that.
            $nowLocal = $nowLocal.Date.AddHours($parsedTime.Hour).AddMinutes($parsedTime.Minute)
        }

        # Interactive runs show the logo while the model builds (several seconds on a cold cache).
        $isRedirectedEarly = $false
        try { $isRedirectedEarly = [Console]::IsOutputRedirected } catch { $isRedirectedEarly = $true }
        $isInteractive = (-not $Json -and -not $Plain -and $Screen -eq '' -and -not $isRedirectedEarly -and [string]::IsNullOrEmpty($env:NO_COLOR))
        if ($isInteractive) {
            $null = Show-SinceBreakfastLogoDrop -Version $appVersion -NoAnim:$NoAnim
            Write-Output ('reading the replay house and this machine')
        }

        $configPath = Join-Path $Script:SinceBreakfastDir 'config.json'
        $config = $null
        if (Test-Path -LiteralPath $configPath) { $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json }

        if ($Serve) {
            $phoneModelBuilder = {
                # Every live plugin that runs here (room sensors too), never peers: a peer that
                # asks this page must not get back readings relayed from another peer.
                $phoneRegistry = @(Get-SourceRegistry | Where-Object { [string]$_.name -ne 'Peer' })
                if ($Offline) { $phoneRegistry = @($phoneRegistry | Where-Object { [string]$_.name -ne 'WeatherGov' }) }
                $phoneLive = @(Read-HouseServiceLiveReadings -Registry $phoneRegistry -Config $config)
                $phoneModel = Build-HouseModel -Config $config -NowLocal ([DateTime]::Now) -ReplayDay $replayDayValue -LiveReadings $phoneLive -Version $appVersion
                $phoneModel['live_room'] = Build-LiveRoom -LedgerRoot (Get-HouseServicePaths -Root $Script:SinceBreakfastDir).ledger -NowLocal ([DateTime]::Now) -BreakfastTime ([string]$phoneModel.breakfast_time)
                return $phoneModel
            }
            Start-HousePhoneServer -ModelBuilder $phoneModelBuilder -Port $Port -Version $appVersion
            exit 0
        }

        $liveReadings = New-Object System.Collections.Generic.List[object]
        if (Test-TangoIsWindows) {
            foreach ($liveReading in @(Read-WindowsThermalZoneSource)) { $liveReadings.Add($liveReading) }
        } else {
            foreach ($liveReading in @(Read-LinuxSysfsSource)) { $liveReadings.Add($liveReading) }
        }
        if ($Offline) {
            $liveReadings.Add((New-HouseReading -Room 'outside' -Sensor 'weather.gov' -Quantity 'outside air' -Reason 'not asked: -Offline' -Label 'S' -Source 'weather.gov' -Kind 'live' -ObservedUtc ([DateTime]::UtcNow)))
        } else {
            # With no location in config.json this returns '-- (location not set)' without any request.
            foreach ($liveReading in @(Read-WeatherGovSource -Config $config)) { $liveReadings.Add($liveReading) }
            # Other machines in the house running -Serve, only when config.json names them.
            if (@(Get-PeerSourceList -Config $config).Count -gt 0) {
                foreach ($liveReading in @(Read-PeerSource -Config $config)) { $liveReadings.Add($liveReading) }
            }
        }

        $needsHeat = ($Json -or $Screen -eq '' -or $Screen -eq 'all' -or $Screen -eq 'heat')
        $model = Build-HouseModel -Config $config -NowLocal $nowLocal -ReplayDay $replayDayValue -LiveReadings $liveReadings.ToArray() -IncludeHeat:$needsHeat -Version $appVersion
        # The LIVE test room: this machine's own sensors from the service's ledger, same rules.
        # It always uses the real clock: -ReplayTime moves only the replay cursor.
        $model['live_room'] = Build-LiveRoom -LedgerRoot (Get-HouseServicePaths -Root $Script:SinceBreakfastDir).ledger -NowLocal ([DateTime]::Now) -BreakfastTime ([string]$model.breakfast_time)
        $exitCode = Get-SinceBreakfastExitCode -Model $model -Strict:$Strict

        if ($Json) {
            $model['exit_code'] = $exitCode
            Write-Output (ConvertTo-Json -InputObject $model -Depth 12)
            exit $exitCode
        }

        $effectiveWidth = 100
        if ($Width -gt 0) { $effectiveWidth = $Width }
        $cursorValue = [DateTime]::ParseExact([string]$model.replay.cursor, 'yyyy-MM-dd HH:mm:ss', $invariantCulture)
        $dayReadings = @(Read-ReplaySource -FromLocal $cursorValue.Date -ToLocal $cursorValue)
        $nowUtc = [DateTime]::UtcNow
        $screens = [ordered]@{
            home    = Build-SinceBreakfastHomeScreen -Model $model -Width $effectiveWidth -NowUtc $nowUtc
            rooms   = Build-SinceBreakfastRoomsScreen -Model $model -Width $effectiveWidth
            day     = Build-SinceBreakfastDayScreen -Model $model -DayReadings $dayReadings -Width $effectiveWidth
            floor   = Build-SinceBreakfastFloorScreen -Model $model -Width $effectiveWidth
            know    = Build-SinceBreakfastKnowScreen -Model $model -Width $effectiveWidth
            heat    = Build-SinceBreakfastHeatScreen -Model $model -Width $effectiveWidth
            ladder  = Build-SinceBreakfastLadderScreen -Model $model -Width $effectiveWidth
            sensors = Build-SinceBreakfastSensorsScreen -Model $model -Registry @(Get-SourceRegistry) -Width $effectiveWidth
        }

        $isRedirected = $false
        try { $isRedirected = [Console]::IsOutputRedirected } catch { $isRedirected = $true }
        $plainMode = ($Plain -or $isRedirected -or -not [string]::IsNullOrEmpty($env:NO_COLOR))
        if ($plainMode -or $Screen -ne '') {
            $shownIds = @('home')
            if ($Screen -eq 'all') { $shownIds = $Script:SinceBreakfastScreenIds } elseif ($Screen -ne '') { $shownIds = @($Screen) }
            $isFirst = $true
            foreach ($screenId in $shownIds) {
                if (-not $isFirst) { Write-Output '' }
                $isFirst = $false
                foreach ($renderedRow in (Render-TangoScreen -Screen $screens[$screenId] -Width $effectiveWidth -Plain:$plainMode)) { Write-Output $renderedRow }
            }
            exit $exitCode
        }

        $null = Invoke-TangoScreenSession -Screens @($screens.Values) -Width $effectiveWidth -NoAnim:$NoAnim
        exit $exitCode
    } catch {
        $crashMessage = 'unhandled runtime exception'
        if (-not [string]::IsNullOrWhiteSpace($_.Exception.Message)) { $crashMessage = ($_.Exception.Message -replace '\r?\n', ' ') }
        if ($Json) {
            Write-Output (ConvertTo-Json -InputObject ([ordered]@{ app = 'since breakfast'; exit_code = 4; crashed = $true; why = $crashMessage }) -Depth 3)
        } else {
            $colorEnabled = Test-TangoColorEnabled -Plain:$Plain
            Write-Output (Format-TangoExitLine -ExitCode 4 -ColorEnabled:$colorEnabled)
            foreach ($whyLine in (Format-TangoLedgerLine -Key 'why' -Value $crashMessage -Width 100 -ValueInk 'bone' -ColorEnabled:$colorEnabled)) { Write-Output $whyLine }
        }
        exit 4
    }
}
