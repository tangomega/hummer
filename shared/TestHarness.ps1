# shared/TestHarness.ps1
# Minimal zero-dependency test runner for Windows PowerShell 5.1 and PowerShell 7 (Windows/Linux).
# Strictly 7-bit ASCII.

$Script:TestPassed = 0
$Script:TestFailed = 0

function Reset-TestSuite {
    <# Resets pass/fail counters at the start of a test file. #>
    $Script:TestPassed = 0
    $Script:TestFailed = 0
}

function Test-Case {
    <# Executes one test case and prints a tangoSHELL [ OK ] or [FAIL] line. #>
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$Body
    )
    try {
        & $Body
        $Script:TestPassed++
        Write-Output "$Name ..... [ OK ]"
    } catch {
        $Script:TestFailed++
        Write-Output "$Name ..... [FAIL]"
        Write-Output "  why ..... $($_.Exception.Message)"
    }
}

function Assert-Equal {
    <# Fails unless Expected equals Actual. #>
    param($Expected, $Actual, [string]$Message = '')
    if ($Expected -ne $Actual) {
        $prefix = if ($Message) { "$Message : " } else { '' }
        throw "${prefix}expected '$Expected', got '$Actual'"
    }
}

function Assert-NotEqual {
    <# Fails if NotExpected equals Actual. #>
    param($NotExpected, $Actual, [string]$Message = '')
    if ($NotExpected -eq $Actual) {
        $prefix = if ($Message) { "$Message : " } else { '' }
        throw "${prefix}did not expect '$Actual'"
    }
}

function Assert-True {
    <# Fails unless Condition evaluates to $true. #>
    param($Condition, [string]$Message = 'expected condition to be true')
    if (-not [bool]$Condition) {
        throw $Message
    }
}

function Assert-False {
    <# Fails unless Condition evaluates to $false. #>
    param($Condition, [string]$Message = 'expected condition to be false')
    if ([bool]$Condition) {
        throw $Message
    }
}

function Assert-Match {
    <# Fails unless Text matches Pattern. #>
    param([string]$Text, [string]$Pattern, [string]$Message = '')
    if ($Text -notmatch $Pattern) {
        $prefix = if ($Message) { "$Message : " } else { '' }
        throw "${prefix}text '$Text' did not match '$Pattern'"
    }
}

function Assert-NotMatch {
    <# Fails if Text matches Pattern. #>
    param([string]$Text, [string]$Pattern, [string]$Message = '')
    if ($Text -match $Pattern) {
        $prefix = if ($Message) { "$Message : " } else { '' }
        throw "${prefix}text '$Text' unexpectedly matched '$Pattern'"
    }
}

function Assert-Throws {
    <# Fails unless Body throws an exception (optionally matching Pattern). #>
    param(
        [Parameter(Mandatory = $true)][scriptblock]$Body,
        [string]$Pattern = ''
    )
    $threw = $false
    $msg = ''
    try {
        & $Body
    } catch {
        $threw = $true
        $msg = $_.Exception.Message
    }
    if (-not $threw) {
        throw 'expected block to throw, but it succeeded'
    }
    if ($Pattern -and ($msg -notmatch $Pattern)) {
        throw "thrown message '$msg' did not match '$Pattern'"
    }
}

function Complete-TestSuite {
    <# Prints summary line and sets ExitCode (0 when all tests passed, 3 on any failure). #>
    param([ref]$ExitCode = $null)
    Write-Output "summary ..... $($Script:TestPassed) passed, $($Script:TestFailed) failed"
    $code = if ($Script:TestFailed -gt 0) { 3 } else { 0 }
    if ($null -ne $ExitCode) {
        $ExitCode.Value = $code
    }
}
