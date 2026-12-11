# Commit 8 Plan: `01-when/when.ps1`, Deterministic `SntpClient` Tests, and Live Snapshots (Approved)

> **Status:** Approved.  
> **Scope:** Strictly read-only chapter 1 command combining `HostClock.ps1`, `W32Time.ps1`, `SyncDiary.ps1`, and `SntpClient.ps1`, plus deterministic `SntpClient` clock/readiness fixes. Compatible with Windows PowerShell 5.1 and `pwsh` 7 (Windows/Linux).

---

## 1. Deterministic `SntpClient` Test Fix

- Add `-ElapsedMsOverride` to `New-SntpQueryBudget` / `Invoke-SntpProbe` in `01-when/SntpClient.ps1` so tests can inject deterministic `T1` and `T4` without changing live `Stopwatch` behavior.
- Add `-BaseUtc`, `-OneWayDelayMs`, `-ServerProcMs`, and a per-server `ManualResetEventSlim` ready signal to `01-when/tests/FakeSntpServer.ps1` (each server on its own ephemeral `127.0.0.1` port and isolated runspace).
- Update `01-when/tests/SntpClient.Tests.ps1` to inject deterministic clocks/bounds and prove stability across 3 consecutive runs in both `winps-5.1` and `pwsh-7`.

---

## 2. Research Update (`research/windows-time.md`)

- Cite Microsoft's Kerberos `MaxClockSkew` default (`5 minutes` / `300 s`, Group Policy `Computer Configuration\Windows Settings\Security Settings\Account Policies\Kerberos Policy` — *Maximum tolerance for computer clock synchronization*) alongside IETF RFC 4120 section 10.
- Declare the `60 s` WARN threshold as an instrument early-warning margin (20% of the `300 s` hard limit).

---

## 3. `01-when/when.ps1`

- Flags: `-Plain` (honours `NO_COLOR`), `-Json`, `-Width <int>`, `-Offline` (zero DNS/UDP network calls; SNTP and chain sections show `-- (offline)`), `-Strict`.
- Report order via `Invoke-TangoMain`:
  1. `ANSWER` — single computed (`C`) reading: offset in seconds at `±` precision (e.g. `0.35 s slow ± 0.02 s`), `last synced` (w32tm `last sync`, then 90-day diary fallback with age, or `-- (never in 90 days)` / `-- (windows only)`), and `source`.
  2. `HOST CLOCK`, `W32TIME`, `SYNC DIARY (90D)`, `SNTP <SERVER>` (or offline), `CHAIN <HOST>` (or offline).
  3. `CHECKS`: `work login (Kerberos)` (`OK` if `|offset| + ± to UTC <= 60 s`, `WARN` above `60 s` and `< 300 s` or `--` when no server answered, `FAIL` at or above `300 s`), `w32time sync`, `sntp reachability`, `query budget`.
- Exit codes from `Invoke-TangoMain`: `0` ok, `1` warn (`3` with `-Strict`), `2` usage, `3` failed, `4` crashed.

---

## 4. Runner, Collector Fix, Offline Tests, Live Run (48 & 80), Review, and Commit

- Update `run-tests.ps1` to prefer the MSI `pwsh` install at `C:\Program Files\PowerShell\7\pwsh.exe` on Windows and report `-- (pwsh 7 could not start: <reason>) [WARN]` with exit `1` if an engine cannot start (never passing or silently skipping).
- Fix single-element array unrolling in `01-when/W32Time.ps1` for `peer state` (plus regression assertion in `01-when/tests/Collectors.Tests.ps1`).
- Add `01-when/tests/When.Tests.ps1` tested offline from sanitized fixtures and loopback `FakeSntpServer.ps1` across both `winps-5.1` and `pwsh-7`.
- Perform one live run through `tools/rec.ps1`, render at width 48 and width 80 (`-Plain`), save the 48-wide plain UTF-8 output to `buildlog/snapshots/when-48.txt`, pass `reviewer` sign-off, and commit locally (stop before push).
