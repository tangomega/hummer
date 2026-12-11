# Commit 6 Plan: `01-when/` Read-Only Collectors & Offline Fixture Tests (Approved)

> **Status:** Approved with revisions (a)-(f).  
> **Scope:** Strictly read-only (nothing on the laptop changes; no clock edits, no `w32tm /resync`, no registry writes, no elevation required).

---

## 1. Precision Degradation Adjustment in `shared/` (Revision #6)

- **`shared/TangoShell.ps1`**:
  - `Format-TangoPrecisionValue`: if a non-integer numeric value (`single`, `double`, `decimal`) has no valid positive numeric `-Uncertainty`, return `'--'` (never invent `'0.###'`, never throw).
  - `New-TangoReading`: if a non-integer numeric `$Value` is passed with no valid positive numeric `-Uncertainty`, degrade cleanly to `value = $null`, `uncertainty = $null`, `reason = 'no uncertainty'` (instead of throwing), so real OS values without stated uncertainty print `-- (no uncertainty)` instead of crashing.
  - `Format-TangoReadingText`: supports `uncertainty = '--'` so readings like `utc now` render `2026-12-11T18:30:00Z ± -- · M · ... · no recent sync`.
- **`shared/TangoLint.ps1`**:
  - Keep the `"precision"` rule active so raw/hand-built JSON reports with a decimal value and `$null` uncertainty are still flagged.
- **`shared/tests/TangoShell.Tests.ps1`**:
  - Verify `Format-TangoPrecisionValue -Value 12.34` returns `'--'`, `New-TangoReading` with `12.34` and no `-Uncertainty` degrades to `value = $null` / `reason = 'no uncertainty'`, `± --` renders cleanly, and `Test-TangoOutputLint` still catches raw decimal JSON readings without `±`.

---

## 2. `01-when/HostClock.ps1` — Local Clock Readings (`M`/`C`/`S`)

Pure builder `Build-HostClockReadings` decoupled from live OS calls `Get-HostClockReadings`:

- **`utc now`** (`M`, `dotnet:DateTime.UtcNow`, `v = 1 s`): shown to **whole seconds** (`yyyy-MM-ddTHH:mm:ssZ`, never milliseconds), with `± --` and reason/note `'no recent sync'` when `w32time` has no recent sync (revision b).
- **`local time`** (`C`, inputs `utc_now`, `timezone`, `dotnet:TimeZoneInfo.ConvertTimeFromUtc`, `v = 1 s`): whole seconds (`yyyy-MM-ddTHH:mm:sszzz`, revision c).
- **`timezone`** (`S`, `dotnet:TimeZoneInfo.Local`, session): ID, base/current offset, DST status.
- **`clock tick`** (`S`, `kernel32:GetSystemTimeAdjustment`, exact whole number of `100 ns` units, no invented `± 0.0001 ms`, revision a). On Linux (`-not (Test-TangoIsWindows)`): `--` with reason `'windows only'`.
- **`monotonic counter`** (`M`, `dotnet:Stopwatch`): exact integer `Frequency` (Hz) + high-res status.
- **`last boot`** & **`uptime`**:
  - On Windows: `last boot` (`S`, `cim:Win32_OperatingSystem.LastBootUpTime`, whole-second UTC) and `uptime` (`C`, inputs `utc_now`, `last_boot_utc`, exact integer seconds).
  - On Linux (`/proc/uptime`, revision e): `uptime` (`M`, `linux:/proc/uptime`, floored exact integer seconds) and `last boot` (`C`, inputs `utc_now`, `uptime`, whole-second UTC); `--` if `/proc/uptime` is unavailable.

---

## 3. `01-when/W32Time.ps1` — `w32tm /query /status` & `/source` Readings

Pure parsers decoupled from live commands/registry (`Parse-NtpServerSpec`, `Parse-W32TmStatus`, `Parse-W32TmSource`, `Parse-W32TmPeers`) + `Build-W32TimeReadings` + `Get-W32TimeReadings`:

- Reports `w32time service` (`M`), `configured peer` (`S`), `w32tm source` (`S`, `/query /source` -> `-- (access denied without elevation)` when unprivileged), `active source` (`S`, `/query /status`), `stratum` (`S`), `leap indicator` (`S`), `last sync` (`S`), `last sync error` (`S`), and `peer state` (`S`). Missing/unspecified fields print `--` with a reason, never `0` or a guess.
- On non-Windows (`-not (Test-TangoIsWindows)`): prints `--` with reason `'windows only'` and exits cleanly without touching `w32tm`, `Get-Service`, or `HKLM:\`.

---

## 4. `01-when/SyncDiary.ps1` — 90-Day `Microsoft-Windows-Time-Service` Diary

Reads the last 90 days of `Microsoft-Windows-Time-Service` events from `System` unprivileged (or returns `--` with reason `'windows only'` on Linux):

- Pure builder `Build-SyncDiaryReadings` reports:
  - `sync events (90d)` (`C`, inputs `event_log_90d`): exact counts for IDs `35`, `37`, `134`, `158` (plus `34`/`50`/`142` if present).
  - `last sync event` (`S`, `eventlog:Microsoft-Windows-Time-Service`): latest `35`/`37` timestamp (whole seconds) + age, or `-- (no sync event in last 90 days)`.
  - `last correction` (`S`, `eventlog:Microsoft-Windows-Time-Service`): parsed from Event `34`/`50` when present, or `-- (no correction magnitude logged in last 90 days)`.
  - `longest sync gap` (`C`, inputs `sync_event_timestamps, window_start, now_utc`): exact integer minutes across intervals + tail to `now_utc` (hours/days summary in `note`), or `-- (no sync event in last 90 days)`.

---

## 5. Captured Sanitized Fixtures & Offline Tests (`01-when/tests/`)

- **Captured real outputs from this laptop once via `tools/rec.ps1`** (revisions d & f), sanitized to replace computer name (`HOST`), user name (`USER`), domain (`DOMAIN`), and any RFC 1918 private IPs (`192.0.2.1`):
  - `01-when/tests/fixtures/w32tm-status-cmos.txt`
  - `01-when/tests/fixtures/w32tm-source-denied.txt`
  - `01-when/tests/fixtures/w32tm-peers-pending.txt`
  - `01-when/tests/fixtures/sync-diary-90d.json`
- **Hand-written fixtures** labeled `"hand-written"` on line 1 (revision d):
  - `01-when/tests/fixtures/w32tm-status-synced.txt`
  - `01-when/tests/fixtures/w32tm-source-ok.txt`
  - `01-when/tests/fixtures/sync-diary-step34.json`
- **`01-when/tests/Collectors.Tests.ps1`** tests all collectors purely offline against injected timestamps and fixtures (never querying the live clock or live OS), including privacy checks on every fixture.
