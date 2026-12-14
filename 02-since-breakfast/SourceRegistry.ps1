<#
Script: 02-since-breakfast/SourceRegistry.ps1
What it does:
  Finds every source plugin in 02-since-breakfast/sources/ (one '<Name>Source.ps1' file each,
  see sources/FORMAT.md), loads it, and lists what each one is, whether it can run on this
  machine, and why not. Adding a sensor means adding one file; nothing here changes.
Inputs:
  The sources folder (default: next to this script).
Outputs:
  Ordered hashtables {name, file, info, available, reason}.
Units:
  None.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$Script:SourceRegistryDir = Join-Path $PSScriptRoot 'sources'

function Get-SourcePluginFiles {
    <#
    What it does:
      Lists the plugin files. Callers dot-source them at script scope with
      'foreach ($pluginFile in (Get-SourcePluginFiles)) { . $pluginFile }', because a file
      dot-sourced inside a function only defines its functions inside that function.
    Inputs:
      SourcesDir [string] - optional override.
    Outputs:
      [string[]] full paths, sorted by name.
    #>
    param([string]$SourcesDir = '')
    $folderPath = $Script:SourceRegistryDir
    if (-not [string]::IsNullOrWhiteSpace($SourcesDir)) { $folderPath = $SourcesDir }
    return @(Get-ChildItem -LiteralPath $folderPath -Filter '*Source.ps1' | Sort-Object Name | ForEach-Object { $_.FullName })
}

function Get-SourceRegistry {
    <#
    What it does:
      Asks each loaded plugin for its info and availability. A plugin whose functions are missing
      or throw is listed with the reason, never hidden.
    Inputs:
      SourcesDir [string] - optional override.
    Outputs:
      [object[]] of ordered hashtables {name, file, info, available, reason}, sorted by name.
    #>
    param([string]$SourcesDir = '')
    $folderPath = $Script:SourceRegistryDir
    if (-not [string]::IsNullOrWhiteSpace($SourcesDir)) { $folderPath = $SourcesDir }
    $registryList = New-Object System.Collections.Generic.List[object]
    foreach ($sourceFile in (Get-ChildItem -LiteralPath $folderPath -Filter '*Source.ps1' | Sort-Object Name)) {
        # The plugin's name is the file name without 'Source.ps1' (FORMAT.md rule 1).
        $pluginName = $sourceFile.Name.Substring(0, $sourceFile.Name.Length - 'Source.ps1'.Length)
        $entry = [ordered]@{ name = $pluginName; file = $sourceFile.Name; info = $null; available = $false; reason = '' }
        try {
            $entry.info = & ("Get-{0}SourceInfo" -f $pluginName)
            $availability = & ("Test-{0}SourceAvailable" -f $pluginName)
            $entry.available = [bool]$availability.available
            $entry.reason = [string]$availability.reason
        } catch {
            $entry.reason = 'plugin did not answer: ' + $_.Exception.Message
        }
        $registryList.Add($entry)
    }
    return $registryList.ToArray()
}
