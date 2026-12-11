# Commit 7 Plan: `01-when/SntpClient.ps1`, Loopback `FakeSntpServer.ps1`, and Offline Tests (Approved)

> **Status:** Approved with revisions (a)-(c).  
> **Scope:** Strictly read-only (never calls `w32tm /resync` or changes OS settings; works in Windows PowerShell 5.1 and `pwsh` 7 on Linux via `.NET` UDP).

---

## 1. Research Update (`research/ntp-sntp.md`)

- Document RFC 4330 section 10 client rate-limiting / minimum poll spacing and KoD (`RATE`/`DENY`/`RSTR`) backoff best practices.
- Document the two reported uncertainty bounds per RFC 5905 sections 8 and 10 (`± to server` = `delay/2`, `± to UTC` = `delay/2 + rootDelay/2 + rootDispersion`) and 16.16 NTP short quantization (`1/65536 s`, about `0.015 ms`).

---

## 2. `01-when/SntpClient.ps1` — RFC 4330 SNTP Probe & Chain Climb

- **Pure codec & math (decoupled from sockets):**
  - 64-bit NTP timestamps (`1900-01-01T00:00:00Z` epoch), 16.16 signed/unsigned NTP short values (`root delay`, `root dispersion`), 48-byte request (`LI=0, VN=4, Mode=3` -> `0x23`), strict response validation (`>= 48` bytes, `Mode == 4`, `VN in 3..4`, origin echo match, non-zero `T2`/`T3`, KoD `Stratum == 0`, unsynchronized `LI == 3` / `Stratum >= 16`).
  - `Test-SntpPublicIpv4` classifies RFC 1918, loopback, CGNAT, link-local, unspecified, multicast, documentation, and reserved IPv4 ranges as non-public so private/hidden upstreams are never probed.
- **Readings (`Build-SntpProbeReadings`, revision a):**
  - `offset` (`M`, `ms`, uncertainty = `± to UTC`, digits printed only to `±`).
  - `± to server` (`C`, inputs `round_trip_delay`, `delay/2` in `ms`, rounded to its own `±`).
  - `± to UTC` (`C`, inputs `round_trip_delay, root_delay, root_dispersion`, `delay/2 + rootDelay/2 + rootDispersion` in `ms`, rounded to its own `±`).
  - `round-trip delay` (`M`, `ms`, uncertainty = `Stopwatch` tick + server `2^precision` tick).
  - `stratum` (`S`), `refid` (`S`), `root delay` (`S`, `ms`), `root dispersion` (`S`, `ms`), `leap indicator` (`S`).
  - Clean `--` degradation with explicit reason on KoD (`RATE`), `LI == 3`, timeout, invalid packet, or budget skip.
- **Defaults, budget & etiquette:**
  - Default servers: `time.windows.com`, `pool.ntp.org`, `time.nist.gov`.
  - At most 1 query per server/endpoint per run, 4-second minimum interval per endpoint (tracked via monotonic clock / injectable test clock), and hard cap of 6 queries total per run (usage exit 2 if `-MaxQueries > 6`).
  - `T4` derived from `T1 + Stopwatch.Elapsed` so local clock steps cannot distort RTT.
- **Chain climb (`Invoke-SntpChainClimb`):**
  - Follows public IPv4 `refid` upward on UDP/123 within remaining budget; stops with `--` and explicit reason at stratum 1 (`GPS`/`PPS` etc.), private/non-routable `refid`, timeout/no-answer, KoD/`LI == 3`, loop, or 6-query ceiling.

---

## 3. Loopback Fake Server & Offline Tests (`01-when/tests/`)

- **`01-when/tests/FakeSntpServer.ps1`**: background `.NET` `UdpClient` on `127.0.0.1:0` supporting `Normal`, `KodRate`, `Timeout`, and `Leap3` modes with atomic `RequestCount` and clean shutdown in both PS 5.1 and `pwsh` 7.
- **`01-when/tests/SntpClient.Tests.ps1`**: offline tests covering packet codec, public/private IPv4 checks, all 4 fake server modes, 3-hop chain climb, private `refid` stop, timeout/KoD stop, 1-query-per-server / 4-second minimum / 6-query cap invariants, width `48`/`80` `Test-TangoOutputLint`, and sanitized live fixture checks.

---

## 4. Live Run, Sanitized Fixture, Review, and Commit (Revisions b & c)

- Run `run-tests.ps1` offline across both `winps-5.1` and `pwsh-7` through `tools/rec.ps1`.
- Perform **one** live run through `tools/rec.ps1` (`time.windows.com`, `pool.ntp.org`, `time.nist.gov` + chain climb, max 6 queries), capture and sanitize the output to `01-when/tests/fixtures/sntp-live-capture.json` labeled `"captured from host"` with capture timestamp, and display the width-48 readout.
- Fix two rendering bugs surfaced in `shared/TangoShell.ps1` at width 48 (`@(...)` around `Split-TangoWrapLines` so single-chunk wraps do not unroll to scalar strings, and `@(('...' + ...), ...)` in `Format-TangoReadingText` so null readings keep the `·` separator before provenance), with regression tests in `shared/tests/TangoShell.Tests.ps1`.
- Record what the live run shows about this laptop's clock in `buildlog/steps.md`, pass `reviewer` sign-off, commit locally via `tools/rec.ps1`, and stop before `git push` for approval.
