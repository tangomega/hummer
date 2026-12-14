# source plugins

each file `sources/<Name>Source.ps1` is one source. the registry (`SourceRegistry.ps1`) loads every
`*Source.ps1` in this folder, so adding a sensor means adding one file and its tests.

every source file defines exactly these functions, where `<Name>` is the file's name without
`Source.ps1` (for example `WindowsThermalZone`):

1. `Get-<Name>SourceInfo`: no parameters. returns an ordered hashtable:
   - `name`: short lowercase display name (`windows thermal zones`)
   - `kind`: `live`, `replay` or `fixture`
   - `label`: `M`, `C` or `S`
   - `quantity`: what it measures, from the closed list in `HouseReading.ps1`
     (`air`, `outside air`, `chip`, `battery`, `board`)
   - `bound`: the absolute bound in C as a number, or `$null`
   - `bound_source`: where the bound comes from (`Sensirion SHT4x datasheet`, `not stated by source`)
   - `platforms`: `@('windows')`, `@('linux')` or `@('windows','linux')`
   - `needs`: what it needs to run live (`nothing`, `a location`, `the optional kit`)
2. `Test-<Name>SourceAvailable`: no parameters. returns `[ordered]@{ available = $bool; reason = '...' }`
   without throwing. it may look at the machine (files, counters) but must be quick and read-only.
3. `Build-<Name>Readings`: pure. takes the raw input the source reads (counter samples, file
   text, bytes, JSON text) plus `-ObservedUtc`, and returns an array of `New-HouseReading`
   hashtables. tests call only this function.
4. `Read-<Name>Source`: live. gathers the raw input, calls `Build-<Name>Readings`, and returns its
   readings. on any failure it returns one reading with `celsius = $null` and the reason; it never
   throws and never returns a stale value as current.

rules: 7-bit ASCII, verbose comments (what, inputs, outputs, units, why each constant, with its
source), works on Windows PowerShell 5.1 and PowerShell 7 on Linux, nested `Join-Path`, no
assignment to `$IsWindows`/`$IsLinux`, network calls send a generic client name and no personal data.
