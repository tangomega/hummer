# windows time (`w32time`, kernel clock, event log, kerberos)

short reference for the Windows-side claims used by `01-fraction-clock/`.

## windows time service (`w32time`) and registry flags

- the Windows Time service (`w32time`) stores its manual NTP peer list and sync type under `HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters` (`Type`, `NtpServer`).
- each entry in `NtpServer` may carry a hexadecimal bitmask flag after a comma (for example `time.windows.com,0x9`):
  - `0x1` (`SpecialInterval`): poll on `SpecialPollInterval` rather than the dynamic `MinPollInterval`/`MaxPollInterval` schedule.
  - `0x2` (`UseAsFallbackOnly`): use only when all other sources fail.
  - `0x4` (`SymmetricActive`): send NTP symmetric active mode packets.
  - `0x8` (`Client`): send NTP client mode (mode 3) packets.
  - `0x9` (`0x8 | 0x1`): standard client mode on the special poll interval.
- **sources:** Microsoft Learn, *Windows Time service tools and settings* (`w32tm` and registry parameters), https://learn.microsoft.com/en-us/windows-server/networking/windows-time-service/windows-time-service-tools-and-settings ; Microsoft Learn, *How the Windows Time service works*, https://learn.microsoft.com/en-us/windows-server/networking/windows-time-service/how-the-windows-time-service-works

## unprivileged `w32tm` behavior on this host

- observed locally on Windows 11 (`PowerShell 5.1.26100.10248`, `2026-12-11`, standard non-elevated shell):
  - `Get-Service w32time`, `HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters`, `w32tm /query /status /verbose`, and `w32tm /query /peers` succeed without administrator elevation.
  - `w32tm /query /source` fails unprivileged with `Access is denied. (0x80070005)`. `01-fraction-clock/` therefore reads `Source:` from `w32tm /query /status /verbose`.
- when `w32time` has not completed a sync, `w32tm /query /status /verbose` reports `Leap Indicator: 3(not synchronized)`, `Stratum: 0 (unspecified)`, `Last Successful Sync Time: unspecified`, and `Source: Local CMOS Clock`.

## kernel clock tick adjustment and monotonic counter

- `kernel32.dll` `GetSystemTimeAdjustment` returns three values: `lpTimeAdjustment` (100-ns units added at each clock interrupt when adjustment is active), `lpTimeIncrement` (100-ns units between periodic clock interrupts, commonly `156250` = `15.625 ms`), and `lpTimeAdjustmentDisabled` (`true` when periodic slewing is disabled).
- `System.Diagnostics.Stopwatch` exposes the Windows high-resolution performance counter (`QueryPerformanceCounter` / `QueryPerformanceFrequency`; observed locally as `IsHighResolution = True`, `Frequency = 10000000` Hz = `100 ns` per tick).
- **sources:** Microsoft Learn, *GetSystemTimeAdjustment function (`sysinfoapi.h`)*, https://learn.microsoft.com/en-us/windows/win32/api/sysinfoapi/nf-sysinfoapi-getsystemtimeadjustment ; Microsoft Learn, *Acquiring high-resolution time stamps*, https://learn.microsoft.com/en-us/windows/win32/sysinfo/acquiring-high-resolution-time-stamps

## `Microsoft-Windows-Time-Service` system event log

- `w32time` writes operational events to the `System` log under provider `Microsoft-Windows-Time-Service`.
- readable unprivileged via `Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Time-Service'; StartTime = ... }` (verified on this host for a 90-day window on `2026-12-11`).
- key event IDs relevant to a sync diary:
  - **directly observed on this host** in the 90-day `System` log (`2026-12-11`):
    - `35` (57 events observed): *"The time service is now synchronizing the system time with the time source %1 with reference id %2. Current local stratum number is %3."*
    - `37` (110 events observed): *"The time provider NtpClient is currently receiving valid time data from %1."*
    - `134` (23 events observed): *"NtpClient was unable to set a manual peer to use as a time source because of DNS resolution error on '%3'... The error was: %1"*
    - `158` (482 events observed): *"The time provider 'VMICTimeProvider' has indicated that the current hardware and operating environment is not supported and has stopped."* (expected on non-Hyper-V hosts).
  - **from the local Windows `Microsoft-Windows-Time-Service` provider manifest** (`Get-WinEvent -ListProvider 'Microsoft-Windows-Time-Service'` on this host):
    - `34`: *"The time service has detected that the system time needs to be changed by %1 seconds. The time service will not change the system time by more than %2 seconds..."*
    - `50`: *"The time service detected a time difference of greater than %1 milliseconds for %2 seconds... The time service is no longer synchronized..."*
    - `142`: *"The time service has stopped advertising as a time source because the local clock is not synchronized."*
- what counts as a sync in `01-fraction-clock/`: only `35` ("now synchronizing the system time with the time source") is the service actually synchronizing the clock. `37` only says the NtpClient provider is receiving valid time data from a peer; it does not say the clock was set or that `w32time` is synchronized (observed on this host: `37` at `2026-12-11T15:46:14Z` while `w32tm /query /status` showed `Leap Indicator: 3(not synchronized)`, `Last Successful Sync Time: unspecified`). `01-fraction-clock/` therefore reports `37` separately as `last time-data event`, never as a sync.
- if no event in the window records a numeric step magnitude, the instrument reports `--` with the reason rather than inventing a delta.
- **sources:** direct `System` event log and `Get-WinEvent -ListProvider 'Microsoft-Windows-Time-Service'` inspection on this host (`2026-12-11`); Microsoft Learn, *Troubleshoot Windows Time service*, https://learn.microsoft.com/en-us/troubleshoot/windows-server/active-directory/troubleshoot-windows-time-service ; Microsoft Learn, *Windows Time service tools and settings*, https://learn.microsoft.com/en-us/windows-server/networking/windows-time-service/windows-time-service-tools-and-settings

## kerberos default clock skew tolerance (work-login check)

- Kerberos V5 timestamps authentication tickets to prevent replay attacks. RFC 4120 recommends a default maximum clock skew of `5 minutes` (`300 s`).
- Windows Active Directory applies the same `5 minutes` (`300 s`) default (commonly referred to as Kerberos `MaxClockSkew`) via Group Policy `Computer Configuration\Windows Settings\Security Settings\Account Policies\Kerberos Policy` — *Maximum tolerance for computer clock synchronization*. if client-to-KDC clock offset reaches or exceeds `300 s`, Kerberos authentication fails (`KRB_AP_ERR_SKEW`, error `0x25`).
- `01-fraction-clock/fraction-clock.ps1` checks the worst-case UTC bound (`|offset| + ± to UTC`) against `300 s` (`FAIL` at or above `300 s`, `OK` below `300 s`), adding an instrument early-warning margin (`WARN` above `60 s`, 20% of the `300 s` limit).
- **sources:** IETF RFC 4120 (*The Kerberos Network Authentication Service (V5)*, section 10 / default `clockskew` 5 minutes), https://www.rfc-editor.org/rfc/rfc4120 ; Microsoft Learn, *Maximum tolerance for computer clock synchronization*, https://learn.microsoft.com/en-us/previous-versions/windows/it-pro/windows-10/security/threat-protection/security-policy-settings/maximum-tolerance-for-computer-clock-synchronization
