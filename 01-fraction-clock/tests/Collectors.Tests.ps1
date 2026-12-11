# 01-fraction-clock/tests/Collectors.Tests.ps1
# Offline fixture tests for HostClock.ps1, W32Time.ps1, and SyncDiary.ps1.
# Never reads live system clock or live Windows state. Strictly 7-bit ASCII.

$ErrorActionPreference = 'Stop'

$appDir = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$repoRoot = (Resolve-Path -LiteralPath (Join-Path $appDir '..')).Path
$sharedDir = Join-Path $repoRoot 'shared'
$fixDir = Join-Path $PSScriptRoot 'fixtures'

. (Join-Path $sharedDir 'TangoShell.ps1')
. (Join-Path $sharedDir 'TangoLint.ps1')
. (Join-Path $sharedDir 'TestHarness.ps1')
. (Join-Path $appDir 'HostClock.ps1')
. (Join-Path $appDir 'W32Time.ps1')
. (Join-Path $appDir 'SyncDiary.ps1')

Reset-TestSuite

function Get-ReadingByKey {
    param($Readings, [string]$Key)
    return ($Readings | Where-Object { $_.key -eq $Key } | Select-Object -First 1)
}

Test-Case 'HostClock Windows snapshot: whole-second utc now with +- --, local time C, clock tick S' {
    $now = Parse-DiaryUtcTime '2026-12-11T18:30:45.789Z'
    $boot = Parse-DiaryUtcTime '2026-12-11T15:30:45Z'
    $tz = [TimeZoneInfo]::CreateCustomTimeZone('TestCST', [TimeSpan]::FromHours(-6), 'TestCST', 'TestCST')

    $res = Build-HostClockReadings `
        -NowUtc $now `
        -TimeZone $tz `
        -OnWindows $true `
        -TickIncrement100Ns 156250 `
        -TickAdjustment100Ns 156250 `
        -TickAdjustmentDisabled $true `
        -StopwatchFrequencyHz 10000000 `
        -StopwatchIsHighResolution $true `
        -LastBootUtc $boot

    $utcR = Get-ReadingByKey $res.readings 'utc now'
    Assert-Equal '2026-12-11T18:30:45Z' $utcR.value
    Assert-Equal '--' $utcR.uncertainty
    Assert-Equal 'M' $utcR.provenance
    Assert-Equal 'no recent sync' $utcR.note
    Assert-NotMatch $utcR.value '\.\d+' 'utc now must not show milliseconds'

    $locR = Get-ReadingByKey $res.readings 'local time'
    Assert-Equal '2026-12-11T12:30:45-06:00' $locR.value
    Assert-Equal 'C' $locR.provenance

    $tickR = Get-ReadingByKey $res.readings 'clock tick'
    Assert-Equal 156250 $tickR.value
    Assert-Equal 'S' $tickR.provenance
    Assert-Equal $null $tickR.uncertainty

    $upR = Get-ReadingByKey $res.readings 'uptime'
    Assert-Equal 10800 $upR.value
    Assert-Equal 'C' $upR.provenance

    $monoR = Get-ReadingByKey $res.readings 'monotonic counter'
    Assert-Equal 10000000 $monoR.value
    Assert-Equal 'S' $monoR.provenance
}

Test-Case 'HostClock Linux snapshot with /proc/uptime: uptime M, last boot C, clock tick windows only' {
    $now = Parse-DiaryUtcTime '2026-12-11T18:30:45Z'
    $tz = [TimeZoneInfo]::Utc
    $res = Build-HostClockReadings `
        -NowUtc $now `
        -TimeZone $tz `
        -OnWindows $false `
        -StopwatchFrequencyHz 1000000000 `
        -StopwatchIsHighResolution $true `
        -ProcUptimeText '3665.91 14000.12'

    $tickR = Get-ReadingByKey $res.readings 'clock tick'
    Assert-Equal $null $tickR.value
    Assert-Equal 'windows only' $tickR.reason

    $upR = Get-ReadingByKey $res.readings 'uptime'
    Assert-Equal 3665 $upR.value
    Assert-Equal 'M' $upR.provenance
    Assert-Equal 'linux:/proc/uptime' $upR.source

    $bootR = Get-ReadingByKey $res.readings 'last boot'
    Assert-Equal '2026-12-11T17:29:40Z' $bootR.value
    Assert-Equal 'C' $bootR.provenance
}

Test-Case 'HostClock Linux snapshot without /proc/uptime degrades cleanly to --' {
    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:30:45Z', [DateTimeKind]::Utc)
    $res = Build-HostClockReadings -NowUtc $now -TimeZone ([TimeZoneInfo]::Utc) -OnWindows $false -ProcUptimeText ''
    Assert-Equal $null (Get-ReadingByKey $res.readings 'uptime').value
    Assert-Equal '/proc/uptime unavailable' (Get-ReadingByKey $res.readings 'uptime').reason
}

Test-Case 'W32Time captured CMOS + denied /source + pending peers fixtures' {
    $obs = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:32:00Z', [DateTimeKind]::Utc)
    $statusLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-status-cmos.txt')
    $sourceLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-source-denied.txt')
    $peersLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-peers-pending.txt')

    $res = Build-W32TimeReadings `
        -OnWindows $true `
        -ServiceStatus 'Running' `
        -ServiceStartType 'Automatic' `
        -RegistryType 'NTP' `
        -RegistryNtpServer 'time.windows.com,0x9' `
        -StatusLines $statusLines `
        -SourceLines $sourceLines `
        -PeersLines $peersLines `
        -ObservedAtUtc $obs

    Assert-False $res.isSynced
    Assert-Equal 'time.windows.com' $res.configuredHost
    Assert-Equal 'Local CMOS Clock' (Get-ReadingByKey $res.readings 'active source').value
    Assert-Equal $null (Get-ReadingByKey $res.readings 'w32tm source').value
    Assert-Match (Get-ReadingByKey $res.readings 'w32tm source').reason 'access denied'
    Assert-Equal $null (Get-ReadingByKey $res.readings 'stratum').value
    Assert-Equal $null (Get-ReadingByKey $res.readings 'last sync').value
    Assert-Equal 'unspecified' (Get-ReadingByKey $res.readings 'last sync').reason
    Assert-Equal 'time.windows.com,0x9 (Pending)' (Get-ReadingByKey $res.readings 'peer state').value
}

Test-Case 'W32Time hand-written synced + ok /source fixtures' {
    $obs = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:32:00Z', [DateTimeKind]::Utc)
    $statusLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-status-synced.txt')
    $sourceLines = Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-source-ok.txt')

    $res = Build-W32TimeReadings `
        -OnWindows $true `
        -ServiceStatus 'Running' `
        -ServiceStartType 'Automatic' `
        -RegistryType 'NTP' `
        -RegistryNtpServer 'time.windows.com,0x9' `
        -StatusLines $statusLines `
        -SourceLines $sourceLines `
        -ObservedAtUtc $obs

    Assert-True $res.isSynced
    Assert-Equal 3 (Get-ReadingByKey $res.readings 'stratum').value
    Assert-Equal 'time.windows.com,0x9' (Get-ReadingByKey $res.readings 'w32tm source').value
    Assert-Equal 'time.windows.com,0x9' (Get-ReadingByKey $res.readings 'active source').value
}

Test-Case 'W32Time Linux mode prints -- with windows only' {
    $obs = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:32:00Z', [DateTimeKind]::Utc)
    $res = Get-W32TimeReadings -IsWindowsOverride $false
    Assert-False $res.isWindows
    foreach ($r in $res.readings) {
        Assert-Equal $null $r.value
        Assert-Equal 'windows only' $r.reason
    }
}

Test-Case 'SyncDiary captured 90-day fixture computes counts, last sync, gap, and -- correction' {
    $raw = Get-Content -LiteralPath (Join-Path $fixDir 'sync-diary-90d.json') -Raw | ConvertFrom-Json
    $capUtc = Parse-DiaryUtcTime $raw.capturedAtUtc
    $res = Build-SyncDiaryReadings -Events $raw.events -NowUtc $capUtc -WindowDays 90 -OnWindows $true

    $evR = Get-ReadingByKey $res.readings 'sync events (90d)'
    Assert-Match $evR.value 'id35=\d+ id37=\d+ id134=\d+ id158=\d+'
    Assert-True ($res.counts[35] -gt 0) 'expected event 35 count > 0'
    Assert-True ($res.counts[37] -gt 0) 'expected event 37 count > 0'

    $lastR = Get-ReadingByKey $res.readings 'last sync event'
    Assert-Match $lastR.value '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$'

    $corrR = Get-ReadingByKey $res.readings 'last correction'
    Assert-Equal $null $corrR.value
    Assert-Equal 'no correction magnitude logged in last 90 days' $corrR.reason

    $gapR = Get-ReadingByKey $res.readings 'longest sync gap'
    Assert-True ($gapR.value -ge 0) 'expected integer gap >= 0'
    Assert-Equal 'min' $gapR.unit
}

Test-Case 'SyncDiary hand-written Event 34 fixture extracts correction magnitude and gap' {
    $raw = Get-Content -LiteralPath (Join-Path $fixDir 'sync-diary-step34.json') -Raw | ConvertFrom-Json
    $capUtc = Parse-DiaryUtcTime $raw.capturedAtUtc
    $res = Build-SyncDiaryReadings -Events $raw.events -NowUtc $capUtc -WindowDays 90 -OnWindows $true

    $corrR = Get-ReadingByKey $res.readings 'last correction'
    Assert-Equal 14 $corrR.value
    Assert-Equal 's' $corrR.unit

    # Only id 35 counts as a sync: single sync Nov 1 12:00:00Z -> Dec 11 18:00:00Z (40d 6h, 57960 min)
    $gapR = Get-ReadingByKey $res.readings 'longest sync gap'
    Assert-Equal 57960 $gapR.value
}

Test-Case 'SyncDiary Linux mode and access-error mode degrade cleanly' {
    $linuxRes = Get-SyncDiaryReadings -IsWindowsOverride $false
    Assert-False $linuxRes.isWindows
    foreach ($r in $linuxRes.readings) {
        Assert-Equal $null $r.value
        Assert-Equal 'windows only' $r.reason
    }

    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:00:00Z', [DateTimeKind]::Utc)
    $errRes = Build-SyncDiaryReadings -Events @() -NowUtc $now -WindowDays 90 -OnWindows $true -AccessError 'event log access denied'
    Assert-Equal 'event log access denied' (Get-ReadingByKey $errRes.readings 'last sync event').reason
}

Test-Case 'Rendered reports from all collectors pass TangoLint in Windows and Linux modes' {
    $now = [DateTime]::SpecifyKind([DateTime]'2026-12-11T18:32:17Z', [DateTimeKind]::Utc)
    $boot = $now.AddHours(-3)
    $hcWin = Build-HostClockReadings -NowUtc $now -TimeZone ([TimeZoneInfo]::Utc) -OnWindows $true -TickIncrement100Ns 156250 -StopwatchFrequencyHz 10000000 -StopwatchIsHighResolution $true -LastBootUtc $boot
    $w32Win = Build-W32TimeReadings -OnWindows $true -ServiceStatus 'Running' -ServiceStartType 'Automatic' -RegistryType 'NTP' -RegistryNtpServer 'time.windows.com,0x9' `
        -StatusLines (Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-status-cmos.txt')) `
        -SourceLines (Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-source-denied.txt')) `
        -PeersLines (Get-Content -LiteralPath (Join-Path $fixDir 'w32tm-peers-pending.txt')) `
        -ObservedAtUtc $now
    $rawDiary = Get-Content -LiteralPath (Join-Path $fixDir 'sync-diary-90d.json') -Raw | ConvertFrom-Json
    $sdWin = Build-SyncDiaryReadings -Events $rawDiary.events -NowUtc (Parse-DiaryUtcTime $rawDiary.capturedAtUtc) -WindowDays 90 -OnWindows $true

    $repWin = New-TangoReport -Instrument '01-fraction-clock' -GeneratedAtUtc $now -Sections @(
        (New-TangoSection -Id 'host' -Label 'HOST CLOCK' -Readings $hcWin.readings),
        (New-TangoSection -Id 'w32' -Label 'W32TIME' -Readings $w32Win.readings),
        (New-TangoSection -Id 'diary' -Label 'SYNC DIARY' -Readings $sdWin.readings)
    )

    foreach ($w in @(48, 80)) {
        $plain = Render-TangoReport -Report $repWin -Width $w -Plain -NowUtc $now
        $issues = Test-TangoOutputLint -Lines $plain -Width $w -Plain -Report $repWin
        Assert-Equal 0 $issues.Count ("win lint width $w : " + ($issues -join '; '))
    }

    $hcLin = Build-HostClockReadings -NowUtc $now -TimeZone ([TimeZoneInfo]::Utc) -OnWindows $false -StopwatchFrequencyHz 1000000000 -StopwatchIsHighResolution $true -ProcUptimeText '1200.5 2400.0'
    $w32Lin = Build-W32TimeReadings -OnWindows $false -ObservedAtUtc $now
    $sdLin = Build-SyncDiaryReadings -NowUtc $now -OnWindows $false
    $repLin = New-TangoReport -Instrument '01-fraction-clock' -GeneratedAtUtc $now -Sections @(
        (New-TangoSection -Id 'host' -Label 'HOST CLOCK' -Readings $hcLin.readings),
        (New-TangoSection -Id 'w32' -Label 'W32TIME' -Readings $w32Lin.readings),
        (New-TangoSection -Id 'diary' -Label 'SYNC DIARY' -Readings $sdLin.readings)
    )
    $plainLin = Render-TangoReport -Report $repLin -Width 60 -Plain -NowUtc $now
    Assert-Equal 0 (Test-TangoOutputLint -Lines $plainLin -Width 60 -Plain -Report $repLin).Count
}

Test-Case 'Fixtures are sanitized and hand-written fixtures are labeled on line 1' {
    foreach ($hw in @('w32tm-status-synced.txt', 'w32tm-source-ok.txt', 'sync-diary-step34.json')) {
        $firstLine = (Get-Content -LiteralPath (Join-Path $fixDir $hw) -TotalCount 1)
        Assert-Match $firstLine 'hand-written' "$hw missing hand-written label"
    }
    foreach ($f in (Get-ChildItem -LiteralPath $fixDir -File)) {
        $txt = Get-Content -LiteralPath $f.FullName -Raw
        Assert-NotMatch $txt '\b(?:10\.\d{1,3}\.\d{1,3}\.\d{1,3}|172\.(?:1[6-9]|2\d|3[01])\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3})\b' "private IP in $($f.Name)"
    }
}

$rc = 0
Complete-TestSuite -ExitCode ([ref]$rc)
exit $rc
