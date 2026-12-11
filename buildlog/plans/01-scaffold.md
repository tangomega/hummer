# Implementation Plan: `hummer` Scaffold, `shared/` Toolkit, and `01-when` Instrument (Approved)

## Goal Description

Set up `c:\hummer` as a git-tracked workspace of small, honest PowerShell 5.1 instruments governed by [AGENTS.md](file:///c:/Users/Owner/Downloads/AGENTS.md) and the `tangoshell` design system in [SKILL.md](file:///c:/Users/Owner/Downloads/SKILL.md).

This plan incorporates all six approved revisions and executes in small, single-purpose commits, starting with **Commit 1 only** (stopping for review immediately after Commit 1 and its checks).

### Host Findings (Observed on This Machine)

- **Environment**: Windows 11, Windows PowerShell `5.1.26100.10248`, `git 2.55.0`.
- **Unprivileged access works** for `Get-Service w32time`, `HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters`, `w32tm /query /status /verbose`, `w32tm /query /peers`, `Get-CimInstance Win32_OperatingSystem`, `kernel32!GetSystemTimeAdjustment`, and `Get-WinEvent` on `System` / `Microsoft-Windows-Time-Service` (last 90 days returned Event IDs `35`, `37`, `134`, `158` unprivileged).
- **`w32tm /query /source` fails with `Access is denied (0x80070005)`** unprivileged; `01-when/` reads `Source:` from `w32tm /query /status /verbose`.

### Settled Decisions

- **Exit codes**: `0 ok`, `1 warn`, `2 usage`, `3 failed`, `4 crashed` (matching `AGENTS.md`, declared as `exitRule: "hummer-warn-1"` in JSON). `-Strict` promotes `[WARN]` from exit `1` to exit `3`.
- **Crash handling (the one stated bend in `shared/TangoShell.ps1`)**: exit `4`, no new error word outside the closed list — print `exit 4 · crashed` and the exception message on a `why .....` line.
- **Downloads files**: copied into `c:\hummer`, leaving originals in `Downloads` untouched.
- **Test harness**: minimal zero-dependency PowerShell 5.1 harness (`shared/TestHarness.ps1` + `run-tests.ps1`), 100% offline.
- **Minimal `shared/`**: include only what `01-when/when.ps1` actually uses today (no dither meter and no corner frames until an instrument needs them).

```mermaid
flowchart TD
    A["01-when/when.ps1"] --> B["Host Clock Collector"]
    A --> C["w32time Collector"]
    A --> D["Sync Diary (90-day Event Log)"]
    A --> E["SNTPv4 Client + Chain Climb"]
    B --> F["Structured Report Object (JSON Truth)"]
    C --> F
    D --> F
    E --> F
    F --> G["-Json Projection"]
    F --> H["Screen / -Plain Projection (shared/TangoShell.ps1)"]
    F --> I["Checks (w32time, sntp, work-login 5m) -> Exit 0/1/2/3/4"]
    E -. "Offline Tests" .-> J["Loopback Fake SNTP Chain (127.0.0.1)"]
```

---

## Proposed Changes

### Phase 1: Repository Scaffold & Research Notes

#### Commit 1 — `init: scaffold hummer repo with AGENTS.md and tangoshell skill` *(Execute now, then stop for review)*
- Initialize git repository in `c:\hummer` (`git init -b main`).
- Remove empty `c:\hummer\01 - honest clock\`.
- Create directory layout: `.agents/skills/tangoshell/`, `shared/`, `01-when/`, `research/`.
- Copy [AGENTS.md](file:///c:/Users/Owner/Downloads/AGENTS.md) -> `c:\hummer\AGENTS.md` (byte-identical).
- Copy [SKILL.md](file:///c:/Users/Owner/Downloads/SKILL.md) -> `c:\hummer\.agents\skills\tangoshell\SKILL.md` (byte-identical).
- Create `.gitignore` ignoring transient editor/OS/scratch artifacts.
- Create `.gitkeep` placeholders in `shared/`, `01-when/`, and `research/` so the initial scaffold commit records the layout.
- Stage and commit with message `init: scaffold hummer repo with AGENTS.md and tangoshell skill`.

#### Commit 2 — `docs: add sourced research notes on windows time, sntp, and the chain`
- #### [NEW] `research/windows-time.md`
  `w32time` architecture, `NtpServer` flags (`0x1`/`0x2`/`0x4`/`0x8`/`0x9`), `w32tm` unprivileged behavior, `GetSystemTimeAdjustment`, `Microsoft-Windows-Time-Service` Event IDs (`35`, `37`, `34`, `50`, `134`, `142`, `158`), and default Kerberos 5-minute (`300 s`) clock-skew tolerance (RFC 4120 / Windows Active Directory default policy) with sources.
- #### [NEW] `research/ntp-sntp.md`
  RFC 4330 / RFC 5905 48-byte packet layout, 1900-to-1970 epoch (`2208988800` s), 32.32 fixed-point timestamps, delay $\delta$, offset $\theta$, half-RTT uncertainty $\pm \delta/2$, synchronization distance $\lambda$, Stratum 1 ASCII Reference IDs (`GPS`, `PPS`, `ATOM`, etc.), Stratum $\ge 2$ IPv4 Reference IDs, and Kiss-o'-Death (`Stratum == 0`).
- #### [NEW] `research/the-chain.md`
  Short, sourced note covering the 32 768 Hz quartz crystal (`2^15` Hz binary division to 1 Hz), what Stratum 1 locks to (GPS, radio time signals, atomic clocks), and the SI second defined by caesium-133 (`9 192 631 770` periods of radiation).

---

### Phase 2: Lean `shared/` tangoSHELL Toolkit & Linter

All `.ps1` files strictly 7-bit ASCII; glyphs built from `[char]0x....`. Only features used by `01-when/when.ps1` (no dither meter, no corner frames).

#### Commit 3 — `shared: add minimal tangoSHELL reading model, renderer, and exit wrapper`
- #### [NEW] `shared/TangoShell.ps1`
  - Glyph table (`t▸`, `─`, `·`, `±`, `✕`) from code points.
  - 24-bit ANSI palette honouring `-Plain` and `$env:NO_COLOR`.
  - Terminal width detection (`$Host.UI.RawUI.WindowSize.Width` -> `[Console]::WindowWidth` -> `80`, plus `-Width` override).
  - `New-TangoReading` (`M`/`C`/`S` provenance, `inputs`, `source`, `observedAtUtc`, `validitySeconds`, `uncertainty`, `reason` when `$null`), `Get-TangoHeat` (`hot`/`warm`/`held`/`expired`), `Format-TangoPrecisionValue`, `Format-TangoAge`.
  - `New-TangoCheck`, `New-TangoError` (closed word list), `New-TangoReport`, `Render-TangoReport`, `Write-TangoOutput`.
  - `Invoke-TangoMain`: exit codes `0 ok`, `1 warn` (`3` under `-Strict`), `2 usage`, `3 failed`, `4 crashed`. Documents the one stated bend in `TangoShell.ps1`: on crash, emit `exit 4 · crashed` and `why ..... <exception message>` with no new error word.

#### Commit 4 — `shared: add tangoSHELL linter, test harness, and unit tests`
- #### [NEW] `shared/TangoLint.ps1` (ASCII source check, overflow, hype/apology/emoji/shout, NO_COLOR/Plain ANSI check, JSON reading provenance/source/reason check).
- #### [NEW] `shared/TestHarness.ps1` (zero-dependency PS 5.1 assertion runner).
- #### [NEW] `shared/tests/TangoShell.Tests.ps1` + root `run-tests.ps1`.

---

### Phase 3: `01-when/` Instrument

#### Commit 5 — `01-when: add host clock, w32time, and 90-day sync diary collectors with fixture tests`
- #### [NEW] `01-when/HostClock.ps1` (UTC/local wall time, TZ/DST, `kernel32!GetSystemTimeAdjustment`, `Stopwatch`, boot/uptime).
- #### [NEW] `01-when/W32Time.ps1` (service, registry `NtpServer` parser, pure `w32tm /query /status /verbose` & `/peers` parsers).
- #### [NEW] `01-when/SyncDiary.ps1` (reads last 90 days of `Microsoft-Windows-Time-Service` from System log unprivileged, or returns `--` with reason if inaccessible; pure parser extracting corrections/sync timestamps, correction magnitude when logged or `--` with reason, and longest gap without a sync; tested with captured fixture).

#### Commit 6 — `01-when: add sntp v4 client, chain climb, and loopback fake-server chain`
- #### [NEW] `01-when/SntpClient.ps1`:
  - 48-byte RFC 4330/5905 UDP probe (`T1`..`T4`, $\delta$, $\theta$, $\pm \delta/2$, $\lambda$, KoD, LI=3, originate verification).
  - `Invoke-SntpChainClimb`: starts at target server; if Stratum $\ge 2$ and RefID is an IPv4 address (with loop detection + max hop guard), probes the upstream RefID server and repeats until Stratum 1 or failure/refusal. At Stratum 1, decodes ASCII RefID (`GPS`, `PPS`, `ATOM`, etc.) and marks it `S`. On refusal/timeout, keeps links already measured and records `-- chain stops here` with the reason. Supports an optional endpoint resolver map so loopback tests can chain across local fake servers without internet.
- #### [NEW] `01-when/tests/FakeSntpServer.ps1`: supports both single fake servers and multi-hop loopback chains (e.g. Stratum 3 -> Stratum 2 -> Stratum 1 `GPS`, and a broken chain where hop 2 refuses/times out).

#### Commit 7 — `01-when: add when.ps1 cli, work-login check, and offline integration tests`
- #### [NEW] `01-when/when.ps1`:
  - Sections: `TX HOST CLOCK`, `TX W32TIME`, `TX SYNC DIARY`, `TX SNTP CHAIN` (one row per link: host, stratum, round trip, offset ± half round trip; Stratum 1 source marked `S`; or `-- chain stops here` + reason), `TX CHECKS`.
  - Checks:
    - `w32time service` (`[ OK ]`/`[FAIL]`)
    - `w32time sync` (`[ OK ]`/`[WARN]`/`[FAIL]`)
    - `sntp probe` (`[ OK ]`/`[WARN]`/`[FAIL]`)
    - `work login` (`[ OK ]` when measured offset is well inside the 5-minute / `300 s` default Kerberos tolerance, showing the real remaining margin; `[WARN]` when approaching threshold; `[FAIL]` when $\ge 300\text{ s}$; or `--` / `[WARN]` when offset is unknown).
- #### [NEW] `01-when/tests/When.Tests.ps1`: full offline suite covering W32Time fixtures, 90-day SyncDiary fixture, single SNTP scenarios, multi-hop and broken fake-server chains, work-login Kerberos margin checks, `-Json`/`-Plain`/`NO_COLOR`/`-Width`/`-Strict`, and `TangoLint`.

---

## Verification Plan for Commit 1

1. Verify `git -C c:\hummer status` is clean (`nothing to commit, working tree clean`) and `git -C c:\hummer log --stat -n 1` shows the single commit with exact expected files.
2. Verify `AGENTS.md` and `.agents/skills/tangoshell/SKILL.md` are byte-identical (SHA-256 hash match) to the source files in `c:\Users\Owner\Downloads\` and that the originals in `Downloads` remain untouched.
3. Verify `c:\hummer\01 - honest clock` no longer exists and `shared/`, `01-when/`, `research/`, and `.agents/skills/tangoshell/` exist.
