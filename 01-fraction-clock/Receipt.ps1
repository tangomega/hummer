<#
Script: 01-fraction-clock/Receipt.ps1
What it does:
  Builds and saves a strictly 7-bit ASCII plain-text receipt of one fraction clock
  instant: header with version and UTC instant, the home answer, the source chain,
  the 7 descent stair values, and all 25 ladder positions. Scrubs local user names,
  computer names, user profile paths, and email addresses so receipts are safe to share.
Inputs:
  Canonical v2 report hashtable from Build-FractionClockV2Data, optional output directory
  override, and optional host/user name overrides for offline tests.
Outputs:
  Plain-text ASCII lines (Build-FractionClockReceiptLines) and a saved receipt file
  under Documents/fraction-clock/receipt-<utc>.txt on Windows or ~/fraction-clock/ on Linux.
Units:
  Timestamps in ISO-8601; offsets and uncertainties in seconds (s) or milliseconds (ms);
  ages in seconds (s); ladder fractions in percent (%) or geologic/cosmic years (yr, Ma, Ga).
Compatibility:
  Strictly 7-bit ASCII; Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
#>

if (-not (Get-Command Test-TangoIsWindows -ErrorAction SilentlyContinue)) {
    $receiptRepoRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
    . (Join-Path (Join-Path $receiptRepoRoot 'shared') 'TangoShell.ps1')
}

function ConvertTo-ReceiptAscii {
    <#
    What it does:
      Translates tangoSHELL display glyphs into plain 7-bit ASCII equivalents and replaces
      any remaining non-ASCII character with '?' so saved receipts contain bytes <= 127 only.
    Inputs:
      Text [string] - input line that may contain Unicode glyphs (plus-minus, middot, arrow, etc.).
    Outputs:
      [string] guaranteed strictly 7-bit ASCII text.
    Units:
      None (character encoding).
    #>
    param([AllowEmptyString()][string]$Text = '')

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }

    $converted = $Text
    # Map known tangoSHELL Unicode glyphs built from code points in TangoShell/TangoScreen.
    $converted = $converted.Replace([string][char]0x00B1, '+/-')
    $converted = $converted.Replace([string][char]0x00B7, '.')
    $converted = $converted.Replace([string][char]0x2192, '->')
    $converted = $converted.Replace([string][char]0x25B8, '>')
    $converted = $converted.Replace([string][char]0x2500, '-')
    $converted = $converted.Replace([string][char]0x2501, '-')
    $converted = $converted.Replace([string][char]0x2502, '|')
    $converted = $converted.Replace([string][char]0x25CF, '*')
    $converted = $converted.Replace([string][char]0x2715, 'x')

    $builder = New-Object System.Text.StringBuilder($converted.Length)
    for ($charIndex = 0; $charIndex -lt $converted.Length; $charIndex++) {
        $charCode = [int][char]$converted[$charIndex]
        if ($charCode -ge 32 -and $charCode -le 126) {
            [void]$builder.Append($converted[$charIndex])
        } elseif ($charCode -eq 9) {
            [void]$builder.Append(' ')
        } else {
            # Drop or replace any stray control or non-ASCII code point so bytes never exceed 127.
            [void]$builder.Append('?')
        }
    }
    return $builder.ToString()
}

function Protect-ReceiptText {
    <#
    What it does:
      Scrubs local computer names, user names, user profile paths, and email addresses
      from a receipt line so saved receipts never leak identifying local host details.
    Inputs:
      Text [string] - ASCII receipt line to sanitize.
      ComputerName [string] - optional machine name to redact (defaults to Environment.MachineName).
      UserName [string] - optional user name to redact (defaults to Environment.UserName).
    Outputs:
      [string] sanitized 7-bit ASCII line.
    Units:
      None.
    #>
    param(
        [AllowEmptyString()][string]$Text = '',
        [string]$ComputerName = '',
        [string]$UserName = ''
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return ''
    }

    $sanitized = $Text

    # Scrub email addresses and user home directories before token redaction.
    $sanitized = [regex]::Replace($sanitized, '[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}', '<email>')
    $sanitized = [regex]::Replace($sanitized, '(?i)([A-Za-z]:\\+Users\\+)[^\\/\s"''>]+', '${1}<user>')
    $sanitized = [regex]::Replace($sanitized, '(?i)(/home/)[^\\/\s"''>]+', '${1}<user>')
    $sanitized = [regex]::Replace($sanitized, '(?i)(/Users/)[^\\/\s"''>]+', '${1}<user>')

    if ([string]::IsNullOrWhiteSpace($ComputerName)) {
        $effectiveHost = [System.Environment]::MachineName
    } else {
        $effectiveHost = $ComputerName
    }
    if ([string]::IsNullOrWhiteSpace($UserName)) {
        $effectiveUser = [System.Environment]::UserName
    } else {
        $effectiveUser = $UserName
    }

    # Redact host and user tokens with word boundaries (length >= 2 avoids clobbering single letters).
    if (-not [string]::IsNullOrWhiteSpace($effectiveHost) -and $effectiveHost.Trim().Length -ge 2) {
        $escapedHost = [regex]::Escape($effectiveHost.Trim())
        $sanitized = [regex]::Replace($sanitized, "(?i)(?<![A-Za-z0-9_-])$escapedHost(?![A-Za-z0-9_-])", '<host>')
    }
    if (-not [string]::IsNullOrWhiteSpace($effectiveUser) -and $effectiveUser.Trim().Length -ge 2) {
        $escapedUser = [regex]::Escape($effectiveUser.Trim())
        $sanitized = [regex]::Replace($sanitized, "(?i)(?<![A-Za-z0-9_-])$escapedUser(?![A-Za-z0-9_-])", '<user>')
    }

    return $sanitized
}

function Get-FractionClockReceiptDirectory {
    <#
    What it does:
      Resolves the default receipt directory: Documents/fraction-clock on Windows,
      or ~/fraction-clock on Linux and other non-Windows systems.
    Inputs:
      OnWindows [Nullable[bool]] - optional OS override for offline testing (defaults to Test-TangoIsWindows).
      DocumentsPath [string] - optional Windows Documents path override for offline testing.
      HomePath [string] - optional home directory override for offline testing.
    Outputs:
      [string] full directory path for saved receipts.
    Units:
      None (filesystem path).
    #>
    param(
        [Nullable[bool]]$OnWindows = $null,
        [string]$DocumentsPath = '',
        [string]$HomePath = ''
    )

    if ($null -ne $OnWindows) {
        $useWindowsLayout = [bool]$OnWindows
    } else {
        $useWindowsLayout = Test-TangoIsWindows
    }

    if ($useWindowsLayout) {
        if (-not [string]::IsNullOrWhiteSpace($DocumentsPath)) {
            $documentsRoot = $DocumentsPath
        } else {
            $documentsRoot = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::MyDocuments)
        }
        if ([string]::IsNullOrWhiteSpace($documentsRoot)) {
            $fallbackHome = if (-not [string]::IsNullOrWhiteSpace($HomePath)) { $HomePath } else { $HOME }
            $documentsRoot = Join-Path $fallbackHome 'Documents'
        }
        # [System.IO.Path]::Combine, not Join-Path: Join-Path on pwsh for Linux checks that a
        # drive such as C: exists, so a Windows path given as a test override would throw there.
        return [System.IO.Path]::Combine($documentsRoot, 'fraction-clock')
    }

    if (-not [string]::IsNullOrWhiteSpace($HomePath)) {
        $unixHomeRoot = $HomePath
    } elseif (-not [string]::IsNullOrWhiteSpace($env:HOME)) {
        $unixHomeRoot = $env:HOME
    } else {
        $unixHomeRoot = [System.Environment]::GetFolderPath([System.Environment+SpecialFolder]::UserProfile)
    }
    return Join-Path $unixHomeRoot 'fraction-clock'
}

function Get-FractionClockReceiptInstantUtc {
    <#
    What it does:
      Extracts the single canonical UTC instant from a v2 report (preferring descent.utcIso
      so the receipt header, descent stair, and ladder all share one instant).
    Inputs:
      V2Data [hashtable] - canonical v2 report from Build-FractionClockV2Data.
    Outputs:
      [DateTime] normalized UTC instant.
    Units:
      UTC timestamp.
    #>
    param([Parameter(Mandatory = $true)]$V2Data)

    $rawInstant = $null
    if ($null -ne $V2Data.descent -and -not [string]::IsNullOrWhiteSpace([string]$V2Data.descent.utcIso)) {
        $rawInstant = [string]$V2Data.descent.utcIso
    } elseif (-not [string]::IsNullOrWhiteSpace([string]$V2Data.generatedAtUtc)) {
        $rawInstant = [string]$V2Data.generatedAtUtc
    }

    if ([string]::IsNullOrWhiteSpace($rawInstant)) {
        return [DateTime]::UtcNow
    }

    $parseStyles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    return [DateTime]::Parse($rawInstant, [System.Globalization.CultureInfo]::InvariantCulture, $parseStyles)
}

function Get-FractionClockReceiptFileName {
    <#
    What it does:
      Builds the filename 'receipt-<yyyyMMddTHHmmssZ>.txt' from one UTC instant using
      Windows-safe and Linux-safe 7-bit ASCII characters (no colons).
    Inputs:
      InstantUtc [DateTime] - UTC instant of the receipt.
    Outputs:
      [string] filename such as 'receipt-20261211T204007Z.txt'.
    Units:
      UTC whole seconds.
    #>
    param([Parameter(Mandatory = $true)][DateTime]$InstantUtc)

    $utcStamp = $InstantUtc.ToUniversalTime().ToString('yyyyMMddTHHmmssZ', [System.Globalization.CultureInfo]::InvariantCulture)
    return "receipt-$utcStamp.txt"
}

function Build-FractionClockReceiptLines {
    <#
    What it does:
      Formats one complete plain-text 7-bit ASCII receipt from a single v2 report instant:
      header with version and instant, home answer, source chain, 7 descent stair rows,
      and all 25 ladder positions. Never includes local user or host names.
    Inputs:
      V2Data [hashtable] - canonical v2 report from Build-FractionClockV2Data.
      ActiveScreen [hashtable or null] - optional active screen object (records deep-page rung when set).
      ComputerName [string] - optional machine name override for privacy redaction tests.
      UserName [string] - optional user name override for privacy redaction tests.
    Outputs:
      [string[]] array of strictly 7-bit ASCII receipt lines.
    Units:
      Offsets/uncertainties in s or ms; ladder positions in %, yr, Ma, or Ga.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        $ActiveScreen = $null,
        [string]$ComputerName = '',
        [string]$UserName = ''
    )

    $instantUtc = Get-FractionClockReceiptInstantUtc -V2Data $V2Data
    if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.version)) {
        $versionText = [string]$V2Data.version
    } else {
        $versionText = '--'
    }

    # Pick the world-UTC line from the descent stair so header instant matches displayed precision.
    $instantDisplayText = $instantUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
    if ($null -ne $V2Data.descent -and $null -ne $V2Data.descent.stair) {
        foreach ($stairEntry in @($V2Data.descent.stair)) {
            if ($stairEntry.id -eq 'world' -and -not [string]::IsNullOrWhiteSpace([string]$stairEntry.text)) {
                $instantDisplayText = [string]$stairEntry.text
                break
            }
        }
    }

    $rawLines = New-Object System.Collections.Generic.List[string]

    # 1. Header
    $rawLines.Add("t> FRACTION CLOCK RECEIPT ($versionText)")
    $rawLines.Add("version ..... $versionText")
    $rawLines.Add("instant ..... $instantDisplayText")
    if ($null -ne $V2Data.home -and -not [string]::IsNullOrWhiteSpace([string]$V2Data.home.localTime)) {
        $rawLines.Add("local time .. $([string]$V2Data.home.localTime)")
    }
    if ($null -ne $ActiveScreen -and -not [string]::IsNullOrWhiteSpace([string]$ActiveScreen.rungId)) {
        $rawLines.Add("deep page ... $([string]$ActiveScreen.rungId)")
    }

    # 2. Home answer
    $rawLines.Add('')
    $rawLines.Add('-- HOME ANSWER --')
    if ($null -ne $V2Data.home) {
        $rawLines.Add([string]$V2Data.home.answerText)
        if (-not [string]::IsNullOrWhiteSpace([string]$V2Data.home.syncLine)) {
            $rawLines.Add("$([string]$V2Data.home.syncLine) . S")
        }
    } else {
        $rawLines.Add('-- (home data unavailable)')
    }

    # 3. Source chain (hop 0 intentionally omits raw w32time active source detail to avoid leaking local hosts)
    $rawLines.Add('')
    $rawLines.Add('-- SOURCE CHAIN --')
    if ($null -ne $V2Data.howWeKnow -and $null -ne $V2Data.howWeKnow.hops) {
        $hopsArray = @($V2Data.howWeKnow.hops)
        for ($hopIndex = 0; $hopIndex -lt $hopsArray.Count; $hopIndex++) {
            $hopItem = $hopsArray[$hopIndex]
            if ($hopIndex -eq 0) {
                $rawLines.Add("this laptop . local clock . $($hopItem.provenance) . $($hopItem.ageSeconds) s ago")
            } elseif ($null -ne $hopItem.rttStr) {
                $rawLines.Add("-> $($hopItem.name) (stratum $($hopItem.stratum), rtt $($hopItem.rttStr) ms, +/- $($hopItem.uncMsStr) ms) . $($hopItem.provenance) . $($hopItem.ageSeconds) s ago")
            } else {
                $rawLines.Add("-> $($hopItem.name) . $($hopItem.detail) . $($hopItem.provenance)")
            }
        }
    } else {
        $rawLines.Add('-- (source chain unavailable)')
    }

    if ($null -ne $V2Data.howWeKnow -and $null -ne $V2Data.howWeKnow.checks) {
        foreach ($checkItem in @($V2Data.howWeKnow.checks)) {
            $statusTag = switch ([string]$checkItem.status) {
                'OK'    { '[ OK ]' }
                'WARN'  { '[WARN]' }
                default { '[FAIL]' }
            }
            $rawLines.Add("check $($checkItem.key) ..... $($checkItem.detail) $statusTag")
        }
    }

    # 4. Descent stair (all 7 steps from wall clock down to caesium count)
    $rawLines.Add('')
    $rawLines.Add('-- OPINIONS TAKEN OFF --')
    if ($null -ne $V2Data.descent -and $null -ne $V2Data.descent.stair) {
        $labelWidth = 13
        foreach ($stairRow in @($V2Data.descent.stair)) {
            $paddedLabel = ([string]$stairRow.label).PadRight($labelWidth)
            $rawLines.Add("$paddedLabel$([string]$stairRow.text)  [$([string]$stairRow.provenance)]")
            if (-not [string]::IsNullOrWhiteSpace([string]$stairRow.opinionAfter)) {
                $rawLines.Add((' ' * $labelWidth) + [string]$stairRow.opinionAfter)
            }
        }
    } else {
        $rawLines.Add('-- (descent unavailable)')
    }

    # 5. Ladder positions (all 25 rungs at the same instant)
    $rawLines.Add('')
    $rawLines.Add('-- THE LADDER --')
    if ($null -ne $V2Data.ladder) {
        # 12 columns so 'millisecond' keeps a space after it (matches the ladder screen).
        $rungNameWidth = 12
        $formatRungLine = {
            param($RungItem)
            $paddedName = ([string]$RungItem.name).PadRight($rungNameWidth)
            # No '(--)' on rock rows: the line above them says there is no end and so no %.
            $valueDisplay = [string]$RungItem.valueText
            $paddedVal = $valueDisplay.PadRight(24)
            $paddedUnc = ([string]$RungItem.uncertaintyText).PadRight(17)
            return "$paddedName$paddedVal $($RungItem.provenance)  $paddedUnc $($RungItem.keeper)"
        }

        $rawLines.Add('shorter than a second:')
        foreach ($shorterRung in @($V2Data.ladder.shorterRungs)) {
            $rawLines.Add((& $formatRungLine $shorterRung))
        }

        $rawLines.Add('anchor:')
        if ($null -ne $V2Data.ladder.secondRung) {
            $rawLines.Add((& $formatRungLine $V2Data.ladder.secondRung))
        }

        $rawLines.Add('longer than a second:')
        foreach ($longerRung in @($V2Data.ladder.longerRungs)) {
            if ($null -ne $V2Data.ladder.handover -and $longerRung.id -eq $V2Data.ladder.handover.beforeRungId) {
                $rawLines.Add("-- $($V2Data.ladder.handover.description) --")
            }
            $rawLines.Add((& $formatRungLine $longerRung))
            if (-not [string]::IsNullOrWhiteSpace([string]$longerRung.detailNote)) {
                if ($longerRung.id -in @('day', 'month', 'year', 'decade', 'universe') -or
                    ($longerRung.id -eq 'period' -and -not [string]::IsNullOrWhiteSpace([string]$longerRung.uncertaintyReason))) {
                    $rawLines.Add((' ' * $rungNameWidth) + [string]$longerRung.detailNote)
                }
            }
        }
    } else {
        $rawLines.Add('-- (ladder unavailable)')
    }

    # Normalize every line to strict 7-bit ASCII and scrub host/user identifiers.
    $cleanLines = New-Object System.Collections.Generic.List[string]
    foreach ($rawLine in $rawLines) {
        $asciiLine = ConvertTo-ReceiptAscii -Text $rawLine
        $safeLine = Protect-ReceiptText -Text $asciiLine -ComputerName $ComputerName -UserName $UserName
        $cleanLines.Add($safeLine)
    }

    return $cleanLines.ToArray()
}

function Save-FractionClockReceipt {
    <#
    What it does:
      Writes a 7-bit ASCII receipt for one v2 report instant to disk and returns the saved
      path and footer notice message ('receipt saved: <path>'). Avoids overwriting an
      existing receipt taken in the same UTC second by appending a numeric suffix (-2, -3...).
    Inputs:
      V2Data [hashtable] - canonical v2 report from Build-FractionClockV2Data.
      Directory [string] - optional target directory override (defaults to OS receipt directory).
      ActiveScreen [hashtable or null] - optional active screen object (records deep-page rung when set).
      ComputerName [string] - optional machine name override for privacy redaction tests.
      UserName [string] - optional user name override for privacy redaction tests.
    Outputs:
      Ordered hashtable {path, fileName, instantUtc, lines, message}.
    Units:
      UTC instant in ISO-8601; file written as strict 7-bit ASCII with LF line endings.
    #>
    param(
        [Parameter(Mandatory = $true)]$V2Data,
        [string]$Directory = '',
        $ActiveScreen = $null,
        [string]$ComputerName = '',
        [string]$UserName = ''
    )

    if (-not [string]::IsNullOrWhiteSpace($Directory)) {
        $targetDirectory = $Directory
    } else {
        $targetDirectory = Get-FractionClockReceiptDirectory
    }

    if (-not (Test-Path -LiteralPath $targetDirectory)) {
        $null = New-Item -ItemType Directory -Force -Path $targetDirectory
    }

    $instantUtc = Get-FractionClockReceiptInstantUtc -V2Data $V2Data
    $baseFileName = Get-FractionClockReceiptFileName -InstantUtc $instantUtc
    $candidatePath = Join-Path $targetDirectory $baseFileName

    # If pressed twice in the same UTC second, keep both receipts instead of overwriting.
    if (Test-Path -LiteralPath $candidatePath) {
        $stemName = [System.IO.Path]::GetFileNameWithoutExtension($baseFileName)
        $suffixNumber = 2
        while (Test-Path -LiteralPath $candidatePath) {
            $baseFileName = "$stemName-$suffixNumber.txt"
            $candidatePath = Join-Path $targetDirectory $baseFileName
            $suffixNumber++
        }
    }

    $receiptLines = Build-FractionClockReceiptLines -V2Data $V2Data -ActiveScreen $ActiveScreen -ComputerName $ComputerName -UserName $UserName
    $receiptBody = ($receiptLines -join "`n") + "`n"
    [System.IO.File]::WriteAllText($candidatePath, $receiptBody, [System.Text.Encoding]::ASCII)

    return [ordered]@{
        path       = $candidatePath
        fileName   = $baseFileName
        instantUtc = $instantUtc.ToString('yyyy-MM-ddTHH:mm:ss.fffZ', [System.Globalization.CultureInfo]::InvariantCulture)
        lines      = $receiptLines
        message    = "receipt saved: $candidatePath"
    }
}
