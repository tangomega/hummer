<#
Script: 02-since-breakfast/since-breakfast-service.ps1
What it does:
  The always-on house service: every -IntervalSeconds it runs one tick (HouseService.ps1): stamp
  the moment with HonestNow, read the live sources that can run here, append to the ledger, and
  write any new texts to the local outbox file. Nothing is ever sent. One line per tick.
Inputs:
  -Root [string] service folder (default this folder: ledger/ and outbox/, both git-ignored),
  -IntervalSeconds [int] (default 600, at least 60), -Once (one tick, then exit), -Ticks [int]
  (stop after this many), -Offline (no network: no time server, no weather station), -Plain,
  -Json (one JSON object per tick).
Outputs:
  One status line (or JSON object) per tick; exit 0 (ok), 1 (a tick had a reading with no value),
  2 (usage), 4 (crashed). Ctrl+C stops the loop between ticks.
Units:
  Seconds; degrees Celsius.
Compatibility:
  Writes only under -Root. Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7.
#>

param(
    [string]$Root = '',
    [int]$IntervalSeconds = 600,
    [switch]$Once,
    [int]$Ticks = 0,
    [switch]$Offline,
    [switch]$Plain,
    [switch]$Json
)

$Script:ServiceDir = $PSScriptRoot
$Script:ServiceSharedDir = Join-Path (Join-Path $PSScriptRoot '..') 'shared'
. (Join-Path $Script:ServiceSharedDir 'TangoShell.ps1')
. (Join-Path $Script:ServiceSharedDir 'HonestNow.ps1')
. (Join-Path $Script:ServiceSharedDir 'Ledger.ps1')
. (Join-Path $Script:ServiceDir 'HouseReading.ps1')
. (Join-Path $Script:ServiceDir 'Breakfast.ps1')
. (Join-Path $Script:ServiceDir 'TextRules.ps1')
. (Join-Path $Script:ServiceDir 'SourceRegistry.ps1')
foreach ($pluginFile in (Get-SourcePluginFiles)) { . $pluginFile }
. (Join-Path $Script:ServiceDir 'HouseService.ps1')

function Format-ServiceTickLine {
    <#
    What it does:
      One plain line for a tick: local time, readings appended, readings with no value, new
      texts, and the clock stamp's bound and source.
    Inputs:
      Tick [hashtable] (Invoke-HouseServiceTick output).
    Outputs:
      [string]
    #>
    param([Parameter(Mandatory = $true)]$Tick)
    $midDot = ' ' + [string][char]0x00B7 + ' '
    $unknownCount = @($Tick.readings | Where-Object { $null -eq $_.celsius }).Count
    $clockText = 'clock ' + [string][char]0x00B1 + ' -- (' + [string]$Tick.stamp.uncertainty_reason + ')'
    if ($null -ne $Tick.stamp.uncertainty_s -and -not ($Tick.stamp.uncertainty_s -is [string])) {
        $clockText = 'clock ' + [string][char]0x00B1 + ' ' + (Format-TangoPrecisionValue -Value ([double]$Tick.stamp.uncertainty_s) -Uncertainty ([double]$Tick.stamp.uncertainty_s)) + ' s (' + [string]$Tick.stamp.source + ')'
    }
    return ('tick ' + [DateTime]::Now.ToString('HH:mm:ss', [System.Globalization.CultureInfo]::InvariantCulture) + $midDot + [string]$Tick.appended + ' readings' + $midDot + [string]$unknownCount + ' with no value' + $midDot + [string]@($Tick.texts).Count + ' new texts' + $midDot + $clockText)
}

if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = 0
    try {
        if ($IntervalSeconds -lt 60) {
            Write-Output ([string][char]0x2715 + ' usage')
            Write-Output 'why ..... an interval under 60 s would ask the time servers too often'
            Write-Output 'try ..... -IntervalSeconds 600'
            exit 2
        }
        $serviceRoot = $Script:ServiceDir
        if ($Root -ne '') { $serviceRoot = $Root }
        $config = $null
        $configPath = Join-Path $Script:ServiceDir 'config.json'
        if (Test-Path -LiteralPath $configPath) { $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json }
        $tickCount = 0
        while ($true) {
            $tick = Invoke-HouseServiceTick -Root $serviceRoot -Config $config -Offline:$Offline
            $tickCount++
            if (@($tick.readings | Where-Object { $null -eq $_.celsius }).Count -gt 0) { $exitCode = 1 }
            if ($Json) {
                Write-Output (ConvertTo-Json -Compress -Depth 8 -InputObject ([ordered]@{ tick = $tickCount; appended = $tick.appended; texts = @($tick.texts); readings = @($tick.readings); stamp_utc = [string]$tick.stamp.utc; stamp_uncertainty_s = $(if ($tick.stamp.uncertainty_s -is [string]) { $null } else { $tick.stamp.uncertainty_s }) }))
            } else {
                Write-Output (Format-ServiceTickLine -Tick $tick)
            }
            if ($Once -or ($Ticks -gt 0 -and $tickCount -ge $Ticks)) { break }
            Start-Sleep -Seconds $IntervalSeconds
        }
        exit $exitCode
    } catch {
        Write-Output 'exit 4 . crashed'
        Write-Output ('why ..... ' + ($_.Exception.Message -replace '\r?\n', ' '))
        exit 4
    }
}
