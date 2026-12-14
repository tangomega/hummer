<#
Script: 02-since-breakfast/tests/SourceRegistry.Tests.ps1
What it does:
  Offline tests for 02-since-breakfast/SourceRegistry.ps1. Checks that Get-SourcePluginFiles
  lists every *Source.ps1 in sources/ (at least Replay, WindowsThermalZone, LinuxSysfs,
  WeatherGov, Sht45 and PvvxBle), sorted, and that after the plugins are dot-sourced at script
  scope Get-SourceRegistry returns one entry per plugin whose info carries name, kind, label,
  quantity, bound_source, platforms and needs, whose available is a bool and reason a string,
  and whose quantity is in the closed list of HouseReading.ps1. A temporary folder holding a
  broken plugin (its functions missing) is listed with a reason starting 'plugin did not answer'.
Inputs:
  The real sources folder (read only) and a temporary folder created and removed here. The
  availability checks only look at this machine quietly (files, counters); no Read-* live
  function is ever called, and nothing touches the network, the live clock, or a sensor.
Outputs:
  Test-Case [ OK ] / [FAIL] lines, a summary line, and the exit code (0 pass, 3 fail).
Units:
  None.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$sourcesDir = Join-Path $appDir 'sources'

. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HouseReading.ps1')
. (Join-Path $appDir 'SourceRegistry.ps1')

# Plugins are dot-sourced here at script scope (a function would keep them to itself).
foreach ($pluginFile in (Get-SourcePluginFiles)) { . $pluginFile }

Reset-TestSuite

$requiredPlugins = @('Replay', 'WindowsThermalZone', 'LinuxSysfs', 'WeatherGov', 'Sht45', 'PvvxBle')
$infoFields = @('name', 'kind', 'label', 'quantity', 'bound_source', 'platforms', 'needs')
$registry = @(Get-SourceRegistry)

Test-Case 'Get-SourcePluginFiles: lists every *Source.ps1 in sources, sorted, as full paths' {
    $expected = @(Get-ChildItem -LiteralPath $sourcesDir -Filter '*Source.ps1' | Sort-Object Name | ForEach-Object { $_.FullName })
    $listed = @(Get-SourcePluginFiles)
    Assert-Equal $expected.Count $listed.Count 'count'
    Assert-Equal ($expected -join '|') ($listed -join '|') 'same files in the same order'
    foreach ($path in $listed) {
        Assert-True (Test-Path -LiteralPath $path -PathType Leaf) "listed file exists: $path"
        Assert-Match ([System.IO.Path]::GetFileName($path)) 'Source\.ps1$' 'file name'
    }
}

Test-Case 'Get-SourcePluginFiles: includes at least the six known plugins' {
    $names = @(Get-SourcePluginFiles | ForEach-Object { [System.IO.Path]::GetFileName($_) })
    foreach ($plugin in $requiredPlugins) {
        Assert-True ($names -contains ($plugin + 'Source.ps1')) "missing plugin file $($plugin)Source.ps1"
    }
}

Test-Case 'Get-SourcePluginFiles: the explicit SourcesDir gives the same list as the default' {
    Assert-Equal ((Get-SourcePluginFiles) -join '|') ((Get-SourcePluginFiles -SourcesDir $sourcesDir) -join '|')
}

Test-Case 'Get-SourceRegistry: one entry per plugin file, named for the file, sorted' {
    $files = @(Get-SourcePluginFiles)
    Assert-Equal $files.Count $registry.Count 'entry count'
    for ($index = 0; $index -lt $files.Count; $index++) {
        $fileName = [System.IO.Path]::GetFileName($files[$index])
        Assert-Equal $fileName $registry[$index].file "file of entry $index"
        Assert-Equal $fileName.Substring(0, $fileName.Length - 'Source.ps1'.Length) $registry[$index].name "name of entry $index"
    }
    foreach ($plugin in $requiredPlugins) {
        Assert-True (@($registry | Where-Object { $_.name -eq $plugin }).Count -eq 1) "registry has $plugin once"
    }
}

Test-Case 'Get-SourceRegistry: every entry answered with an info that has all the required fields' {
    foreach ($entry in $registry) {
        Assert-True ($null -ne $entry.info) ("info present for " + $entry.name + ' (reason: ' + $entry.reason + ')')
        foreach ($field in $infoFields) {
            Assert-True ($entry.info.Contains($field)) ($entry.name + ' info lacks field ' + $field)
        }
        foreach ($textField in @('name', 'kind', 'label', 'quantity', 'bound_source', 'needs')) {
            Assert-False ([string]::IsNullOrWhiteSpace([string]$entry.info[$textField])) ($entry.name + ' info.' + $textField + ' is empty')
        }
        Assert-True (@($entry.info.platforms).Count -ge 1) ($entry.name + ' lists at least one platform')
        foreach ($platform in @($entry.info.platforms)) {
            Assert-True (@('windows', 'linux') -contains $platform) ($entry.name + ' platform ' + $platform)
        }
        Assert-True (@('live', 'replay', 'fixture') -contains $entry.info.kind) ($entry.name + ' kind')
        Assert-True (@('M', 'C', 'S') -contains $entry.info.label) ($entry.name + ' label')
    }
}

Test-Case 'Get-SourceRegistry: available is a bool and reason is a string on every entry' {
    foreach ($entry in $registry) {
        Assert-True ($entry.available -is [bool]) ($entry.name + ' available is not a bool')
        Assert-True ($entry.reason -is [string]) ($entry.name + ' reason is not a string')
        if (-not $entry.available) {
            Assert-False ([string]::IsNullOrWhiteSpace($entry.reason)) ($entry.name + ' is unavailable with no reason')
        }
    }
}

Test-Case 'Get-SourceRegistry: no plugin quantity is outside the closed list, and no plugin failed to answer' {
    foreach ($entry in $registry) {
        Assert-True ($Script:HouseQuantities -contains $entry.info.quantity) ($entry.name + " quantity '" + $entry.info.quantity + "' is not in the closed list")
        Assert-NotMatch $entry.reason '^plugin did not answer' ($entry.name + ' did not answer')
    }
}

Test-Case 'Get-SourceRegistry: a broken plugin in a temporary folder is listed with a plugin did not answer reason' {
    $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-registry-test-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $tempDir)
    try {
        $brokenPath = Join-Path $tempDir 'BrokenSource.ps1'
        [System.IO.File]::WriteAllText($brokenPath, "# a plugin with none of its functions`r`n")
        $notAPlugin = Join-Path $tempDir 'Notes.ps1'
        [System.IO.File]::WriteAllText($notAPlugin, "# not a source file`r`n")
        $listedFiles = @(Get-SourcePluginFiles -SourcesDir $tempDir)
        Assert-Equal 1 $listedFiles.Count 'only the *Source.ps1 file is listed'
        Assert-Equal 'BrokenSource.ps1' ([System.IO.Path]::GetFileName($listedFiles[0])) 'listed file'
        $entries = @(Get-SourceRegistry -SourcesDir $tempDir)
        Assert-Equal 1 $entries.Count 'one entry'
        Assert-Equal 'Broken' $entries[0].name 'name'
        Assert-Equal 'BrokenSource.ps1' $entries[0].file 'file'
        Assert-False $entries[0].available 'a broken plugin is not available'
        Assert-True ($null -eq $entries[0].info) 'no info'
        Assert-Match $entries[0].reason '^plugin did not answer' 'reason'
    } finally {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Test-Case 'Get-SourceRegistry: an empty folder gives no entries' {
    $tempDir = Join-Path ([System.IO.Path]::GetTempPath()) ('hummer-registry-empty-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $tempDir)
    try {
        Assert-Equal 0 @(Get-SourceRegistry -SourcesDir $tempDir).Count
        Assert-Equal 0 @(Get-SourcePluginFiles -SourcesDir $tempDir).Count
    } finally {
        Remove-Item -LiteralPath $tempDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$suiteExitCode = 0
Complete-TestSuite -ExitCode ([ref]$suiteExitCode)
exit $suiteExitCode
