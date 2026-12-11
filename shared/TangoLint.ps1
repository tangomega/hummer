# shared/TangoLint.ps1
# Automated tangoSHELL source and output linter for Windows PowerShell 5.1 and PowerShell 7.
# Strictly 7-bit ASCII.

if (-not (Get-Command Remove-TangoAnsi -ErrorAction SilentlyContinue)) {
    . (Join-Path $PSScriptRoot 'TangoShell.ps1')
}

function Test-TangoSourceAscii {
    <# Audits .ps1 files for non-ASCII bytes, parse errors, and non-portable Join-Path backslashes. #>
    param(
        [Parameter(Mandatory = $true)][string[]]$Path
    )
    $violations = New-Object System.Collections.Generic.List[string]
    $files = New-Object System.Collections.Generic.List[string]

    foreach ($p in $Path) {
        if (-not (Test-Path -LiteralPath $p)) {
            $violations.Add("missing: path not found ($p)")
            continue
        }
        $item = Get-Item -LiteralPath $p
        if ($item.PSIsContainer) {
            foreach ($f in (Get-ChildItem -LiteralPath $item.FullName -Recurse -Filter '*.ps1' | Sort-Object FullName)) {
                $files.Add($f.FullName)
            }
        } else {
            $files.Add($item.FullName)
        }
    }

    foreach ($file in $files) {
        $bytes = [System.IO.File]::ReadAllBytes($file)
        $badCount = 0
        foreach ($b in $bytes) {
            if ($b -gt 127) { $badCount++ }
        }
        if ($badCount -gt 0) {
            $violations.Add("non-ascii: $file ($badCount bytes > 127)")
        }

        $tokens = $null
        $parseErrs = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($file, [ref]$tokens, [ref]$parseErrs)
        if ($null -ne $parseErrs -and $parseErrs.Count -gt 0) {
            $violations.Add("syntax: $file ($($parseErrs[0].Message))")
        }

        if ($null -ne $ast) {
            $cmds = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -eq 'Join-Path'
            }, $true)
            foreach ($cmd in $cmds) {
                foreach ($el in $cmd.CommandElements) {
                    if ($el -is [System.Management.Automation.Language.StringConstantExpressionAst]) {
                        if ($el.Value.IndexOf([char]92) -ge 0) {
                            $violations.Add("portability: $file line $($el.Extent.StartLineNumber) Join-Path contains backslash")
                        }
                    }
                }
            }

            $reservedNames = @('IsWindows', 'IsLinux', 'IsMacOS', 'IsCoreCLR')
            $paramAsts = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.ParameterAst]
            }, $true)
            foreach ($pNode in $paramAsts) {
                $vName = [string]$pNode.Name.VariablePath.UserPath
                if ($reservedNames -contains $vName) {
                    $violations.Add("reserved-name: $file line $($pNode.Extent.StartLineNumber) parameter `$$vName overwrites PowerShell 7 read-only automatic variable")
                }
            }

            $assignAsts = $ast.FindAll({
                param($node)
                $node -is [System.Management.Automation.Language.AssignmentStatementAst]
            }, $true)
            foreach ($aNode in $assignAsts) {
                $lhs = $aNode.Left
                while ($lhs -is [System.Management.Automation.Language.ConvertExpressionAst]) {
                    $lhs = $lhs.Child
                }
                if ($lhs -is [System.Management.Automation.Language.VariableExpressionAst]) {
                    $vName = [string]$lhs.VariablePath.UserPath
                    if ($reservedNames -contains $vName) {
                        $violations.Add("reserved-name: $file line $($aNode.Extent.StartLineNumber) assignment to `$$vName overwrites PowerShell 7 read-only automatic variable")
                    }
                }
            }
        }
    }

    return $violations.ToArray()
}

function Test-TangoOutputLint {
    <# Audits rendered screen lines and/or report JSON against tangoSHELL lint marks. #>
    param(
        [string[]]$Lines = @(),
        [int]$Width = 0,
        [switch]$Plain,
        $Report = $null
    )
    $w = if ($Width -gt 0) { $Width } else { Get-TangoWidth }
    $violations = New-Object System.Collections.Generic.List[string]
    $escPattern = [regex]::Escape([string][char]27)

    $boxChars = @(
        ([string][char]0x250C + [char]0x2500 + '.*' + [char]0x2510),
        ([string][char]0x2554 + [char]0x2550 + '.*' + [char]0x2557),
        ([string][char]0x2514 + [char]0x2500 + '.*' + [char]0x2518),
        ([string][char]0x255A + [char]0x2550 + '.*' + [char]0x255D)
    )

    for ($i = 0; $i -lt $Lines.Count; $i++) {
        $ln = $Lines[$i]
        $vis = Remove-TangoAnsi $ln
        if ($vis.Length -gt $w) {
            $violations.Add("overflow: line $($i + 1) length $($vis.Length) > $w")
        }
        if (($Plain -or -not [string]::IsNullOrEmpty($env:NO_COLOR)) -and ($ln -match $escPattern)) {
            $violations.Add("hue: line $($i + 1) contains ANSI escape under Plain/NO_COLOR")
        }
        foreach ($bp in $boxChars) {
            if ($vis -match $bp) {
                $violations.Add("full-box: line $($i + 1) draws closed box border")
            }
        }
        if ($vis -match '!') {
            $violations.Add("hype: line $($i + 1) contains exclamation mark")
        }
        if ($vis -match '(?i)\b(sorry|oops|apologize|apologies)\b') {
            $violations.Add("apology: line $($i + 1) contains apology prose")
        }
        $hasEmoji = $false
        for ($c = 0; $c -lt $vis.Length; $c++) {
            $code = [int][char]$vis[$c]
            if ($code -ge 0xD800 -and $code -le 0xDBFF) {
                $hasEmoji = $true
                break
            }
            if ($code -ge 0x2600 -and $code -le 0x26FF) {
                $hasEmoji = $true
                break
            }
        }
        if ($hasEmoji) {
            $violations.Add("emoji: line $($i + 1) contains emoji or symbol block glyph")
        }
    }

    if ($null -ne $Report) {
        if ($null -ne $Report.sections) {
            foreach ($sec in $Report.sections) {
                if ($null -eq $sec.readings) { continue }
                foreach ($r in $sec.readings) {
                    $k = [string]$r.key
                    $prov = [string]$r.provenance
                    if (@('M', 'C', 'S') -notcontains $prov) {
                        $violations.Add("fake: reading '$k' has invalid provenance '$prov'")
                    }
                    if ([string]::IsNullOrWhiteSpace([string]$r.source)) {
                        $violations.Add("fake: reading '$k' missing source")
                    }
                    if ($prov -eq 'C' -and ($null -eq $r.inputs -or @($r.inputs).Count -eq 0)) {
                        $violations.Add("fake: computed reading '$k' missing inputs")
                    }
                    if ($null -eq $r.value) {
                        if ([string]::IsNullOrWhiteSpace([string]$r.reason)) {
                            $violations.Add("fake: null reading '$k' missing reason")
                        }
                    } else {
                        if ([string]::IsNullOrWhiteSpace([string]$r.observedAtUtc)) {
                            $violations.Add("stale: reading '$k' missing observedAtUtc")
                        }
                        if ((Test-TangoIsNonIntegerNumeric $r.value) -and ($null -eq (Get-TangoDecimalPlaces -Uncertainty $r.uncertainty))) {
                            $violations.Add("precision: reading '$k' has decimal value without numeric uncertainty")
                        }
                    }
                }
            }
        }
        if ($null -ne $Report.errors) {
            foreach ($e in $Report.errors) {
                if ($Script:TangoErrorWords -notcontains [string]$e.word) {
                    $violations.Add("usage: error word '$($e.word)' outside closed list")
                }
                if ([string]::IsNullOrWhiteSpace([string]$e.why) -or [string]::IsNullOrWhiteSpace([string]$e.try)) {
                    $violations.Add("usage: error '$($e.word)' missing why or try")
                }
            }
        }
    }

    return $violations.ToArray()
}
