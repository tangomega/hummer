<#
Script: shared/Ledger.ps1
What it does:
  An append-only ledger of readings: one JSON object per line, one file per UTC day, kept in a
  folder per kind ('live', 'fixture') so rows of different kinds never mix. Lines are only ever
  appended, never rewritten, so the ledger is a record of what was known when.
Inputs:
  A ledger root folder, readings as ordered hashtables (chapter 2's New-HouseReading shape, or
  any hashtable with 'kind' and 'observed_utc'), and UTC instants for queries.
Outputs:
  Files under <root>/<kind>/<yyyy-MM-dd>.jsonl, and readings read back as ordered hashtables.
Units:
  Times are ISO-8601 UTC text ending in 'Z'. The day of a file is the UTC day of observed_utc.
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
  JSON is written by ConvertTo-Json -Compress -Depth 8, which both engines support.
#>

# Ledger lines are UTF-8 without a byte-order mark, so any reader (jq, Python, a browser) reads them.
$Script:LedgerUtf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-LedgerFilePath {
    <#
    What it does:
      Returns the file a reading belongs in: <root>/<kind>/<UTC day>.jsonl.
    Inputs:
      Root [string] - ledger root folder. Kind [string] - 'live' or 'fixture'.
      ObservedUtc [string or DateTime] - the reading's UTC instant.
    Outputs:
      [string] full path (the folder is not created here).
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)]$ObservedUtc
    )
    $instantUtc = ConvertTo-LedgerUtc -Value $ObservedUtc
    $dayText = $instantUtc.ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
    return (Join-Path (Join-Path $Root $Kind) ($dayText + '.jsonl'))
}

function ConvertTo-LedgerUtc {
    <#
    What it does:
      Parses a UTC instant given as DateTime or ISO-8601 text into a UTC DateTime.
    Inputs:
      Value [DateTime or string].
    Outputs:
      [DateTime] with Kind Utc.
    #>
    param([Parameter(Mandatory = $true)]$Value)
    if ($Value -is [DateTime]) { return ([DateTime]$Value).ToUniversalTime() }
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    return [DateTime]::Parse([string]$Value, [System.Globalization.CultureInfo]::InvariantCulture, $styles)
}

function Add-LedgerReadings {
    <#
    What it does:
      Appends readings to their day files. Replay rows are refused: the replay recording is its own
      ledger and must never be copied in as if it were measured here.
    Inputs:
      Root [string] - ledger root. Readings [array] - hashtables with kind and observed_utc.
    Outputs:
      [int] number of lines appended.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][AllowEmptyCollection()][object[]]$Readings
    )
    $appendedCount = 0
    foreach ($reading in $Readings) {
        if ($null -eq $reading) { continue }
        if ([string]$reading.kind -eq 'replay') {
            throw 'replay readings are not written to the ledger; the recording is its own ledger'
        }
        if ([string]::IsNullOrWhiteSpace([string]$reading.observed_utc)) {
            throw 'a ledger reading needs observed_utc'
        }
        $filePath = Get-LedgerFilePath -Root $Root -Kind ([string]$reading.kind) -ObservedUtc ([string]$reading.observed_utc)
        $folderPath = Split-Path -Parent $filePath
        if (-not (Test-Path -LiteralPath $folderPath)) {
            New-Item -ItemType Directory -Force -Path $folderPath | Out-Null
        }
        $lineText = ($reading | ConvertTo-Json -Compress -Depth 8) + "`n"
        [System.IO.File]::AppendAllText($filePath, $lineText, $Script:LedgerUtf8NoBom)
        $appendedCount++
    }
    return $appendedCount
}

function ConvertFrom-LedgerLine {
    <#
    What it does:
      Parses one ledger line into an ordered hashtable with the same keys, in the same order.
      Windows PowerShell 5.1 has no -AsHashtable, so the PSCustomObject is copied key by key.
    Inputs:
      LineText [string].
    Outputs:
      Ordered hashtable, or $null for a blank line.
    #>
    param([string]$LineText)
    if ([string]::IsNullOrWhiteSpace($LineText)) { return $null }
    $parsedObject = $LineText | ConvertFrom-Json
    $readingTable = [ordered]@{}
    foreach ($property in $parsedObject.PSObject.Properties) {
        $propertyValue = $property.Value
        if ($propertyValue -is [DateTime]) {
            # PowerShell 7 turns ISO-8601 text into DateTime while parsing; put it back to the
            # exact UTC text the ledger stored, so both engines return the same string.
            $propertyValue = ([DateTime]$propertyValue).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        }
        $readingTable[$property.Name] = $propertyValue
    }
    return $readingTable
}

function Get-LedgerReadings {
    <#
    What it does:
      Reads back every reading of one kind observed between two UTC instants (inclusive), in file
      order (which is append order). Lines that do not parse are skipped and counted, never guessed.
    Inputs:
      Root [string], Kind [string], FromUtc [DateTime], ToUtc [DateTime].
    Outputs:
      Ordered hashtable {readings = [array]; skipped_lines = [int]; files = [string[]]}.
    #>
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][DateTime]$FromUtc,
        [Parameter(Mandatory = $true)][DateTime]$ToUtc
    )
    $fromInstant = $FromUtc.ToUniversalTime()
    $toInstant = $ToUtc.ToUniversalTime()
    $readingList = New-Object System.Collections.Generic.List[object]
    $fileList = New-Object System.Collections.Generic.List[string]
    $skippedCount = 0
    $dayCursor = $fromInstant.Date
    while ($dayCursor -le $toInstant.Date) {
        $filePath = Get-LedgerFilePath -Root $Root -Kind $Kind -ObservedUtc $dayCursor
        if (Test-Path -LiteralPath $filePath) {
            $fileList.Add($filePath)
            foreach ($lineText in [System.IO.File]::ReadAllLines($filePath, $Script:LedgerUtf8NoBom)) {
                if ([string]::IsNullOrWhiteSpace($lineText)) { continue }
                try {
                    $reading = ConvertFrom-LedgerLine -LineText $lineText
                    # A line that parses but has no usable observed_utc is skipped and counted too.
                    $instantUtc = ConvertTo-LedgerUtc -Value ([string]$reading.observed_utc)
                } catch {
                    $skippedCount++
                    continue
                }
                if ($instantUtc -ge $fromInstant -and $instantUtc -le $toInstant) {
                    $readingList.Add($reading)
                }
            }
        }
        $dayCursor = $dayCursor.AddDays(1)
    }
    return [ordered]@{
        readings      = $readingList.ToArray()
        skipped_lines = $skippedCount
        files         = $fileList.ToArray()
    }
}
