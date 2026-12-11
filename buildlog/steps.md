# buildlog steps

note: entries in this file are plain prose notes written by hand before and after each step. they are notes, not instrument readings.

## commit 1 (backfilled) — `e5d762b`

**plan (backfilled)**
initialize `c:\hummer` as a git repository on `main`, replace the empty `01 - honest clock` folder with `01-when/`, and copy `AGENTS.md` and the `tangoshell` skill from `Downloads` without modifying the originals. add `.gitignore` and folder placeholders so the repo layout is visible from commit 1.

**what happened (backfilled)**
removed the empty `01 - honest clock` folder, ran `git init -b main`, copied `AGENTS.md` and `.agents/skills/tangoshell/SKILL.md` (verified byte-identical via SHA-256 against `Downloads`), added `.gitignore` (73 bytes, pure ASCII) and `.gitkeep` placeholders in `shared/`, `01-when/`, and `research/`. committed as `e5d762b3ffbc1ea099a0f41c984c87f731c1e223` with a clean working tree.

## commit 2 — build recorder, post-commit hook, backfill, and origin

**plan**
add `tools/rec.ps1` to pass any command's stdout, stderr, and exit code through unchanged while logging every line to `buildlog/<yyyy-mm-dd>.jsonl`, plus `tools/post-commit.ps1` and `tools/install-hooks.ps1` to log commits automatically. backfill `buildlog/plans/01-scaffold.md`, `steps.md`, and `e5d762b` in the jsonl, add the build-log rule to `AGENTS.md`, test `rec.ps1` offline, and add `https://github.com/tangomega/hummer.git` as `origin` without pushing.

**what happened**
created `tools/rec.ps1`, `tools/post-commit.ps1`, `tools/install-hooks.ps1`, and `tools/tests/Rec.Tests.ps1` (all 7-bit ASCII). copied `implementation_plan.md` to `buildlog/plans/01-scaffold.md`, backfilled `e5d762b` in `buildlog/2026-12-11.jsonl` with `"backfilled": true`, and updated `AGENTS.md`. ran `Rec.Tests.ps1` (5 passed, 0 failed), installed `.git/hooks/post-commit`, and added `origin` (`https://github.com/tangomega/hummer.git`) through `tools/rec.ps1` without pushing.

## commit 3 — sourced research notes

**plan**
write three short, sourced notes in `research/` (`windows-time.md`, `ntp-sntp.md`, and `the-chain.md`) so every external claim used by `01-when` has a named source before any instrument code is written. remove `research/.gitkeep` once the real notes are in place.

**what happened**
wrote `research/windows-time.md` (`5162` chars), `research/ntp-sntp.md` (`4696` chars), and `research/the-chain.md` (`4145` chars) with verified Microsoft Learn, IETF RFC (4120, 4330, 5905), NIST, PTB, and BIPM SI Brochure sources. removed `research/.gitkeep`. ran voice/source checks on all three notes and `tools/tests/Rec.Tests.ps1` (`5 passed, 0 failed`) through `tools/rec.ps1`.

## commit 4 — shared tangoSHELL core (`shared/TangoShell.ps1`)

**plan**
write `shared/TangoShell.ps1` with only what `01-when/when.ps1` needs today: reading model (`M`/`C`/`S`, `±`, age/heat), width-aware dot-leader renderer, 24-bit ANSI / `-Plain` / `NO_COLOR` projection from JSON, and `Invoke-TangoMain` exit wrapper (`0/1/2/3/4`, documenting the exit-4 crash line as the one stated bend). leave out dither meters and corner frames, and remove `shared/.gitkeep`.

**what happened**
pushed commit 3 (`d6a16bb`) to `origin/main` through `tools/rec.ps1`. wrote `shared/TangoShell.ps1` (`28769` bytes, strictly 7-bit ASCII, PowerShell 5.1) with the reading/heat/precision model, JSON-first width-bounded projection renderer, and `Invoke-TangoMain` exit wrapper (including the documented exit-4 crash bend). removed `shared/.gitkeep`. verified ASCII, syntax parse, heat/precision/width `48`/`80` rendering, JSON output, exits `0`/`1`/`2`/`3`/`4`, and `Rec.Tests.ps1` (`5 passed, 0 failed`) through `tools/rec.ps1`.

## commit 4b (fix) — research citations, leap-second update, and event ID provenance

**plan**
update `research/the-chain.md` to record the October 2026 28th CGPM Resolution 5 leap-second vote (effective 20 May 2027) while keeping the `0.9 s` rule as history, replace the `IEEE Std 1139` watch-crystal citation with Texas Instruments `SLAA322` and `SWRA495`, and state that `±20 ppm` is near `25 C` and grows with temperature. update `research/windows-time.md` to mark the four event IDs observed on this host (`35`, `37`, `134`, `158`), record `34`/`50`/`142` from the local `Microsoft-Windows-Time-Service` manifest, and link checkable Microsoft Learn documentation.

**what happened**
pushed commit 4 (`225b935`) to `origin/main` and queried the local `Microsoft-Windows-Time-Service` provider manifest through `tools/rec.ps1`. updated `research/the-chain.md` (`5237` chars) with the 15 October 2026 CGPM Resolution 5 vote (`bipm.org/en/cgpm-2026/resolution-5`) and TI `SLAA322`/`SWRA495` crystal sources (`25 C` parabolic curve), and updated `research/windows-time.md` (`6302` chars) separating directly observed event IDs (`35`, `37`, `134`, `158`) from manifest-verified IDs (`34`, `50`, `142`) with checkable Microsoft Learn URLs. verified both notes and `Rec.Tests.ps1` (`5 passed, 0 failed`) through `tools/rec.ps1`.

## commit 4c — cross-platform rule (`AGENTS.md`) and PS7/Linux readiness (`tools/`, `shared/`)

**plan**
add the cross-platform rule to `AGENTS.md` (Windows PowerShell 5.1 plus PowerShell 7 on Linux/Raspberry Pi 5, with Windows-only parts printing `--` and a reason on other systems). fix hardcoded `powershell.exe`, `-ExecutionPolicy`, and backslash paths in `tools/rec.ps1`, `tools/install-hooks.ps1`, and `tools/tests/Rec.Tests.ps1`, and add `Test-TangoIsWindows` to `shared/TangoShell.ps1`.

**what happened**
added the Raspberry Pi 5 (Linux) / PowerShell 7 rule to `AGENTS.md`. updated `tools/rec.ps1`, `tools/install-hooks.ps1`, `tools/post-commit.ps1`, and `tools/tests/Rec.Tests.ps1` to auto-select `pwsh` vs `powershell.exe`, use `ArgumentList` on .NET Core, remove backslash `Join-Path` literals, and `chmod +x` the hook on Unix. added `Test-TangoIsWindows` to `shared/TangoShell.ps1`. reinstalled `.git/hooks/post-commit`, passed `Rec.Tests.ps1` (`5 passed, 0 failed`), and verified 5 `.ps1` files for ASCII, syntax, `Join-Path` portability, and `Test-TangoIsWindows` through `tools/rec.ps1`.

## commit 5 — shared linter, test harness, unit tests, and `run-tests.ps1`

**plan**
add `shared/TestHarness.ps1` (zero-dependency PS 5.1 / PS 7 assertion runner), `shared/TangoLint.ps1` (automated checks for ASCII source, overflow, plain/NO_COLOR ANSI leaks, full-box, voice marks, and JSON reading provenance/age/reason), `shared/tests/TangoShell.Tests.ps1`, and top-level `run-tests.ps1`. run all tests offline through `tools/rec.ps1`.

**what happened**
pushed `main` (`225b935..63ce83e`) to `origin`. wrote `shared/TestHarness.ps1`, `shared/TangoLint.ps1`, `shared/tests/TangoShell.Tests.ps1`, and `run-tests.ps1` (all 7-bit ASCII, PS 5.1 + PS 7 Linux compatible, nested `Join-Path` only). fixed `Complete-TestSuite` to return exit code via `[ref]$ExitCode` so its `summary .....` line is never swallowed into the caller variable. ran `run-tests.ps1` through `tools/rec.ps1`: `TangoShell.Tests.ps1` (`11 passed, 0 failed`), `Rec.Tests.ps1` (`5 passed, 0 failed`), `repo source lint ..... [ OK ]`, `all suites ..... 2 run, 0 failed`.

## commit 5b (fix) — enforce L2 precision for non-integer readings

**plan**
remove the `'0.###'` fallback in `Format-TangoPrecisionValue` so non-integer values without a positive numeric `±` uncertainty can never invent decimals. require `-Uncertainty` for non-integer readings in `New-TangoReading` and `Format-TangoPrecisionValue`, add a `"precision"` rule to `shared/TangoLint.ps1`, and add tests in `shared/tests/TangoShell.Tests.ps1` catching a decimal reading with no `±`.

**what happened**
pushed `main` (`63ce83e..014f701`) to `origin`. added `Test-TangoIsNonIntegerNumeric` to `shared/TangoShell.ps1`, enforced positive numeric `-Uncertainty` for non-integer readings in `New-TangoReading` and `Format-TangoPrecisionValue` (removing the `'0.###'` fallback), added the `"precision"` check to `shared/TangoLint.ps1`, and added tests in `shared/tests/TangoShell.Tests.ps1`. ran `run-tests.ps1` through `tools/rec.ps1`: `TangoShell.Tests.ps1` (`12 passed, 0 failed`), `Rec.Tests.ps1` (`5 passed, 0 failed`), `repo source lint ..... [ OK ]`, `all suites ..... 2 run, 0 failed`.

## commit 6 — `01-when` read-only collectors and sanitized offline fixtures

**plan**
adjust `shared/TangoShell.ps1` so real decimals without `±` degrade to `-- (no uncertainty)` instead of throwing and support `± --`. capture and sanitize real `w32tm` and 90-day `Microsoft-Windows-Time-Service` fixtures from this laptop via `tools/rec.ps1` (plus labeled hand-written synced/step34 fixtures). build `01-when/HostClock.ps1` (`utc now` whole seconds `± --`, `local time` as `C`, `clock tick` as `S`, Linux `/proc/uptime`), `01-when/W32Time.ps1`, `01-when/SyncDiary.ps1`, and offline `01-when/tests/Collectors.Tests.ps1`, run `run-tests.ps1`, commit, and push.

**what happened**
updated `shared/TangoShell.ps1` and `shared/tests/TangoShell.Tests.ps1` so non-integer values without uncertainty degrade to `-- (no uncertainty)` and `± --` renders cleanly. captured and sanitized 4 real fixtures from this host (`w32tm-status-cmos.txt`, `w32tm-source-denied.txt`, `w32tm-peers-pending.txt`, `sync-diary-90d.json` with 675 events) plus 3 labeled hand-written fixtures (`w32tm-status-synced.txt`, `w32tm-source-ok.txt`, `sync-diary-step34.json`). built `01-when/HostClock.ps1`, `01-when/W32Time.ps1`, `01-when/SyncDiary.ps1`, and offline `01-when/tests/Collectors.Tests.ps1`, removed `01-when/.gitkeep`, and saved `buildlog/plans/02-commit6-collectors.md`. ran `run-tests.ps1` through `tools/rec.ps1`: `Collectors.Tests.ps1` (`11 passed, 0 failed`), `TangoShell.Tests.ps1` (`12 passed, 0 failed`), `Rec.Tests.ps1` (`5 passed, 0 failed`), `repo source lint ..... [ OK ]`, `all suites ..... 3 run, 0 failed`.

## commit 6a (fix) — rename `$IsWindows` parameter to `$OnWindows` and add `reserved-name` lint

**plan**
rename parameter `$IsWindows` to `$OnWindows` in `01-when/HostClock.ps1`, `01-when/W32Time.ps1`, `01-when/SyncDiary.ps1`, and `01-when/tests/Collectors.Tests.ps1` so binding never fails on PowerShell 7 (where `$IsWindows` is a read-only automatic variable). add an AST-based `"reserved-name"` check to `shared/TangoLint.ps1` failing on parameters or assignments named `IsWindows`, `IsLinux`, `IsMacOS`, or `IsCoreCLR`, add unit tests in `shared/tests/TangoShell.Tests.ps1`, run `run-tests.ps1` (and under `pwsh` if installed), commit, and push.

**what happened**
renamed `$IsWindows` to `$OnWindows` across `01-when/HostClock.ps1`, `01-when/W32Time.ps1`, `01-when/SyncDiary.ps1`, and `01-when/tests/Collectors.Tests.ps1`. added the AST `"reserved-name"` rule to `shared/TangoLint.ps1` (checking `ParameterAst` and `AssignmentStatementAst` for `IsWindows`, `IsLinux`, `IsMacOS`, `IsCoreCLR`) and added unit tests in `shared/tests/TangoShell.Tests.ps1`. ran `run-tests.ps1` under Windows PowerShell 5.1 through `tools/rec.ps1`: `Collectors.Tests.ps1` (`11 passed, 0 failed`), `TangoShell.Tests.ps1` (`13 passed, 0 failed`), `Rec.Tests.ps1` (`5 passed, 0 failed`), `repo source lint ..... [ OK ]`, `all suites ..... 3 run, 0 failed`. checked for `pwsh` 7 (`pwsh 7 not installed on this host`).

## commit 6b — Antigravity hooks, commit-step skill, reviewer, scoped rules, and dual-shell tests

**plan**
install PowerShell 7 via `winget` through `tools/rec.ps1` and update `run-tests.ps1` to run every suite under both Windows PowerShell 5.1 and `pwsh 7`. fix `Rec.Tests.ps1` raw JSONL timestamp matching and `HostClock.ps1` `monotonic counter` provenance (`S`), scrub emails to `<email>` in `tools/rec.ps1` JSONL logs, and add `.agents/hooks.json` (`tools/hooks/*.ps1` + `Hooks.Tests.ps1`), `.agents/skills/commit-step/SKILL.md`, `.agents/agents/reviewer.md`, and glob-scoped `.agents/rules/*.md` with a shorter `AGENTS.md`. run all tests on both shells, commit, and push.

**what happened**
installed PowerShell `7.7.1` via `winget` through `tools/rec.ps1`. updated `tools/rec.ps1` to scrub email addresses and local user home paths in JSONL logs without changing stdout/stderr, fixed `tools/tests/Rec.Tests.ps1` raw JSONL timestamp checks + added email/path-scrub tests, marked `monotonic counter` in `01-when/HostClock.ps1` as `S`, and updated `run-tests.ps1` to run every suite on both `winps-5.1` and `pwsh-7`. added `.agents/hooks.json`, `tools/hooks/{post-edit-lint,stop-tests,guard-git-push}.ps1`, `tools/tests/Hooks.Tests.ps1`, `.agents/skills/commit-step/SKILL.md`, `.agents/agents/reviewer.md`, `.agents/rules/{shared,tools,01-when}.md`, and trimmed `AGENTS.md`. ran `run-tests.ps1` through `tools/rec.ps1`: `8 runs across 2 engine(s), 0 failed` (`Collectors` 11/11, `TangoShell` 13/13, `Hooks` 4/4, `Rec` 6/6 on both `winps-5.1` and `pwsh-7`, plus `repo source lint ..... [ OK ]`). `reviewer` returned `PASS` after JSONL line scrubbing and `ConvertFrom-Json` validation across all `1083` lines.

## commit 7 — sntp probe, chain climb, and offline loopback server

**plan**
write `01-when/SntpClient.ps1` (RFC 4330 UDP probe and chain climb, reporting `offset` as `M`, `± to server` and `± to UTC` as `C`, and `stratum`, `refid`, `root delay`, `root dispersion`, `leap indicator` as `S`, enforcing 1 query per server per run, 4-second minimum spacing, and a 6-query total cap) plus `01-when/tests/FakeSntpServer.ps1` and `01-when/tests/SntpClient.Tests.ps1`. after offline tests pass in both `winps-5.1` and `pwsh-7`, perform one live run through `tools/rec.ps1`, save a sanitized `"captured from host"` fixture, review with `reviewer`, and commit locally before pushing.

**what happened**
updated `research/ntp-sntp.md` with RFC 4330 section 10 rate-limiting/KoD backoff notes and the two RFC 5905 uncertainty bounds (`± to server` = `delay/2`, `± to UTC` = `delay/2 + rootDelay/2 + rootDispersion`). built `01-when/SntpClient.ps1`, `01-when/tests/FakeSntpServer.ps1` (`Normal`, `KodRate`, `Timeout`, `Leap3` loopback responder), and offline `01-when/tests/SntpClient.Tests.ps1`, and saved `buildlog/plans/04-commit7-sntp.md`. during the single live run at width 48 (`5 of 6` queries used, `3 of 3` default servers answered), discovered and fixed two rendering bugs in `shared/TangoShell.ps1` (single-chunk wrap scalar unrolling truncating `round-trip delay`, and missing `·` separator before provenance on null readings) with regression tests in `shared/tests/TangoShell.Tests.ps1`. saved the sanitized width-48 readout and report to `01-when/tests/fixtures/sntp-live-capture.json` (`captured from host (sanitized)`, `2026-12-11T19:19:19Z`). live clock finding on this laptop (running on `Local CMOS Clock`): the host clock is about `0.35 s` behind UTC — `time.nist.gov` (stratum `1`, `NIST`) measured offset `+351 ±20 ms` (`± to server` `19 ms`, `± to UTC` `20 ms`), `pool.ntp.org` (stratum `2`) measured `+346 ±54 ms` (`± to server` `17 ms`, `± to UTC` `54 ms`), and `time.windows.com` (stratum `4`) measured `+394 ±29 ms` (`± to server` `19 ms`, `± to UTC` `29 ms`); `time.nist.gov` reached stratum `1` (`NIST`) while the upstream refids of `time.windows.com` (`86.77.84.80`) and `pool.ntp.org` (`35.73.197.144`) did not answer UDP/123. `run-tests.ps1` passed through `tools/rec.ps1` (`10 runs across 2 engine(s), 0 failed`: `Collectors` 11/11, `SntpClient` 11/11, `TangoShell` 15/15, `Hooks` 4/4, `Rec` 6/6 on both `winps-5.1` and `pwsh-7`, plus `repo source lint ..... [ OK ]`), and `reviewer` returned `PASS`.

## commit 8 — unified `01-when/when.ps1`, kerberos check, and deterministic sntp tests

**plan**
make `SntpClient.Tests.ps1` and `FakeSntpServer.ps1` deterministic with injected UTC clocks and per-server ready synchronization, update `research/windows-time.md` with the Kerberos `MaxClockSkew` default (`300 s`), and build `01-when/when.ps1` combining `HostClock`, `W32Time`, `SyncDiary`, and `SntpClient` into one report (`ANSWER`, evidence sections, `CHECKS`). add offline `01-when/tests/When.Tests.ps1`, run dual-shell tests through `tools/rec.ps1`, capture one live run at width 48 and 80 saving `buildlog/snapshots/when-48.txt`, pass `reviewer`, and commit locally.

**what happened**
made `01-when/SntpClient.ps1`, `01-when/tests/FakeSntpServer.ps1`, and `01-when/tests/SntpClient.Tests.ps1` deterministic using injected UTC clocks (`-ElapsedMsOverride`, `-BaseUtc`, `-OneWayDelayMs`, `-ServerProcMs`, and per-server `ManualResetEventSlim` ready signaling), and verified 3 consecutive runs in both `winps-5.1` (`11/11` x 3) and `pwsh-7` (`11/11` x 3) through `tools/rec.ps1`. updated `research/windows-time.md` with Microsoft's Kerberos `MaxClockSkew` (`300 s`) Group Policy citation and the `60 s` WARN margin, fixed single-element array unrolling in `01-when/W32Time.ps1` `peer state` (with a regression assertion in `01-when/tests/Collectors.Tests.ps1`), and updated `run-tests.ps1` to prefer the MSI `pwsh.exe` path at `C:\Program Files\PowerShell\7\pwsh.exe` and report launch failures honestly as `-- (pwsh 7 could not start: <reason>) [WARN]` (exit `1`) rather than passing or silently skipping. built `01-when/when.ps1` (flags `-Plain`, `-Json`, `-Width`, `-Offline`, `-Strict`, `ANSWER` first, evidence sections, `CHECKS` with `work login (Kerberos)`), `01-when/tests/When.Tests.ps1` (`8/8`), and `buildlog/plans/05-commit8-when.md`. ran `tools/rec.ps1 run-tests.ps1` inside the sandbox: all 6 `winps-5.1` suites passed (`Collectors` 11/11, `SntpClient` 11/11, `When` 8/8, `TangoShell` 15/15, `Hooks` 4/4, `Rec` 6/6) and `repo source lint ..... [ OK ]`, while `pwsh-7` (Store alias, since the MSI path is not installed) exited `1` (`[WARN]`). performed one live run through `tools/rec.ps1 01-when/when.ps1 -Json` (`exit 1 warn`, `5 of 6` queries used, `3 of 3` SNTP servers answered, `work login (Kerberos) 0.38 s < 300 s (MaxClockSkew) [ OK ]`, `w32time sync not synced (Local CMOS Clock) [WARN]`, headline `this laptop is 0.36 s slow ± 0.02 s, last synced 2026-12-11T15:46:14Z (4 h ago, diary), source Local CMOS Clock · C · 0 s ago · via time.nist.gov`), projected both width `48` and width `80` (`LINT48=0`, `LINT80=0`), and saved the 48-wide plain UTF-8 output to `buildlog/snapshots/when-48.txt`. `reviewer` returned `PASS`.

## commit 8a - sync source disagreement fix

model note: this commit runs on Claude Sonnet 5.5 because Gemini's 5-hour quota is used up.

**plan**
the ANSWER line called an id 37 event (provider receiving valid time data) a sync and hid that w32tm says last sync is unspecified. only id 35 counts as a sync; id 37 gets its own reading. when w32tm and the diary disagree the ANSWER shows both. a test with the two disagreeing fixtures is added. see buildlog/plans/06-commit8a-sync-disagree.md.

**what happened**
research/windows-time.md now says only event id 35 is a sync; id 37 is valid time data received (seen at 2026-12-11T15:46:14Z while w32tm said leap indicator 3, last sync unspecified). 01-when/SyncDiary.ps1 uses id 35 only for last sync event and longest sync gap, and reports id 37 as a new reading last time-data event. 01-when/when.ps1 now prints last sync -- (w32tm: unspecified; diary: event 35 at <time>) when the two disagree. added the disagreement test to When.Tests.ps1 (w32tm-status-cmos + sync-diary-90d fixtures) and corrected the gap expectation in Collectors.Tests.ps1 (44999 to 57960 min, id 37 no longer counts). run-tests.ps1 through tools/rec.ps1: 12 runs across 2 engines (winps-5.1, pwsh-7), 0 failed, 0 warned, repo source lint OK. first run had one failing gap assertion, fixed. reviewer returned PASS; optional nit (diary age no longer shown) not taken, answer format kept as specified. regenerated buildlog/snapshots/when-48.txt from one live run (exit 1 warn, 5 of 6 queries). model note: Claude Sonnet 5.5, Gemini quota used up.

## commit 9 - when v2, step 1 of 7: double-click launcher

**plan**
save 01-when/PLAN-v2.md (7-step rebuild) and an app v2 section in .agents/rules/01-when.md. build only the launcher: 01-when/when.cmd, tools/install-shortcut.ps1, 01-when/when.sh, 01-when/when.desktop, plus tests. when.ps1 logic is not changed. see buildlog/plans/07-commit9-launcher.md. model note: Claude Sonnet 5.5.

**what happened**
saved 01-when/PLAN-v2.md and an app v2 section in .agents/rules/01-when.md. built 01-when/when.cmd (own window titled when, 100x34, pwsh 7 if present else Windows PowerShell 5.1, press any key, exit code passed through), tools/install-shortcut.ps1 (desktop shortcut on request, timedate.cpl icon, no binaries), 01-when/when.sh and when.desktop for the Pi, .gitattributes for line endings, and 01-when/tests/Launcher.Tests.ps1 (9 cases). when.ps1 unchanged. run-tests.ps1 through tools/rec.ps1: 14 runs across 2 engines, 0 failed, 0 warned, repo source lint OK. reviewer returned PASS. not tested by hand: the real double-click window, the Pi scripts (no Linux here). model note: Claude Sonnet 5.5.

## commit 10 - when v2, step 2 of 7: screen engine, home, and how we know

**plan**
build the 100-column paced screen engine (`shared/TangoScreen.ps1`), the v2 home, how-we-know, and read-only fix-it screens (`01-when/WhenScreens.ps1`), and wire them into `01-when/when.ps1` while keeping `-Detail` for the full v1 readout. also fix `tools/rec.ps1` to scrub JSON-escaped angle-bracket emails (`\u003c...\u003e`) and clean `buildlog/2026-12-11.jsonl`. see `buildlog/plans/08-commit10-screen-home.md`.

**what happened**
fixed `tools/rec.ps1` (`Protect-RecText`) to scrub JSON-escaped `\u003c...\u003e` emails before bare addresses, added the escaped-email test to `tools/tests/Rec.Tests.ps1` (6/6), and cleaned `16` leaked lines in `buildlog/2026-12-11.jsonl` (`0` emails remaining, valid JSONL). built `shared/TangoScreen.ps1` (100-column fixed width, 120 ms paced reveal, key skip, `enter`/`b`/`q`/`?`/`f`/arrows, pending-to-resolved network lines, `-Plain`, `-NoAnim`, scripted key sessions, ASCII-only `[char]` glyphs) and `shared/tests/TangoScreen.Tests.ps1` (4/4). built `01-when/WhenScreens.ps1` (`1-2-5` offset ruler, Home, How We Know, read-only Fix-it explaining `w32tm /resync` needs admin, v2 JSON schema, and `Show-WhenLogoDrop` ~1 s skippable `t▸s` opening drop) and `01-when/tests/WhenV2.Tests.ps1` (9/9), updated `01-when/when.ps1` overlapping background SNTP start with the logo drop while keeping `-Detail` for v1, and documented BIPM `Circular T` (~450 clocks, ~80 labs, Sèvres near Paris) in `research/the-chain.md`. added single-source `01-when/VERSION` (`2.0.0-dev`), wired it into screen headers (`t▸ when 2.0.0-dev`), `-Plain`, `-Json`, `-Detail`, `-Version` switch (exit 0), `when.cmd`/`when.sh` window titles, and `.agents/rules/01-when.md` (including the logo drop rule). `run-tests.ps1` passed through `tools/rec.ps1`: `18 runs across 2 engine(s), 0 failed, 0 warned` (`winps-5.1` + `pwsh-7`) and `repo source lint ..... [ OK ]`. live `01-when/when.ps1 -Plain` run via `tools/rec.ps1` (outside sandbox for UDP/123) returned `exit 0` (`your laptop is 0.12 s slow ± 0.02 s  M · 4 s ago · via time.nist.gov`, `rtt 38.4110 ms`, `w32time sync synced`). `reviewer` returned `PASS`.

## commit 10a - rename chapter 1 from when to fraction clock

**plan**
mechanical rename of chapter 1 from `01-when` / `when` to `01-fraction-clock` / `fraction clock` using `git mv` to preserve history, add the all-chapters naming rule to `AGENTS.md` and `.agents/rules/01-fraction-clock.md`, and round rtt on the how-we-know screen to whole ms. see `buildlog/plans/09-commit10a-rename-fraction-clock.md`.

**what happened**
moved `01-when/` to `01-fraction-clock/` with `git mv` and renamed `when.ps1`, `when.cmd`, `when.sh`, `when.desktop`, `WhenScreens.ps1`, `tests/When*.Tests.ps1`, and `.agents/rules/01-when.md` to `fraction-clock.*`, `FractionClockScreens.ps1`, `FractionClock*.Tests.ps1`, and `01-fraction-clock.md`. renamed `When` functions/variables to `FractionClock`, updated window titles (`fraction clock`), headers (`t▸ fraction clock 2.0.0-dev`), logo-drop caption (`tangoSHELL · fraction clock 2.0.0-dev`), `-Json` `app` (`"fraction clock"`) and `instrument` (`"01-fraction-clock"`), `tools/install-shortcut.ps1` (`fraction clock.lnk`), `PLAN-v2.md`, `run-tests.ps1`, `shared/`, `research/`, and tests. added the all-chapters naming rule to `AGENTS.md` and `.agents/rules/01-fraction-clock.md`, left `buildlog/` history and historical `sntp-live-capture.json` intact, and rounded `rtt` on the how-we-know screen to whole ms. `run-tests.ps1` passed via `tools/rec.ps1` (`18 runs across 2 engine(s), 0 failed, 0 warned` on `winps-5.1` + `pwsh-7`, plus `repo source lint ..... [ OK ]`). live `01-fraction-clock/fraction-clock.ps1 -Plain` via `tools/rec.ps1` (outside sandbox for UDP/123) returned `exit 0` (`t▸ fraction clock 2.0.0-dev`, `your laptop is 0.11 s slow ± 0.02 s  M · 2 s ago · via time.nist.gov`, `rtt 37 ms, ± 19 ms`). grep outside `buildlog` found `0` stale `when` references in code, launchers, rules, tests, or docs (only the 2 historical commit-7 capture lines in `sntp-live-capture.json`). `reviewer` returned `PASS`.

## commit 11 - fraction clock v2, step 3 of 7: descent maths and opinions taken off

**plan**
add pure, offline time-scale conversion functions in `shared/TimeScales.ps1` backed by `shared/data/leap-seconds.json` and `research/time-scales.md` (`UTC -> TAI -> TT -> TCB`, `JD`, `J2000 day`, IAU 2000 `ERA` turns with `UT1 = UTC` `|DUT1| < 0.9 s` uncertainty, and SI caesium count since J2000). wire the `opinions taken off` stair screen (plus a stub `the ladder` target) into `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/fraction-clock.ps1` with `-Plain` and `-Json` parity, add offline tests, verify live `-Plain` across all three screens, pass `reviewer`, and commit locally without pushing. see `buildlog/plans/10-commit11-descent.md`.

**what happened**
documented primary IERS Bulletin C 72, IAU 2000/2006, IAU SOFA, and BIPM SI sources in `research/time-scales.md` and saved the 28-entry `1972..2017` leap-second table (`validUntilUtc` `2027-06-28`) in `shared/data/leap-seconds.json`. built pure offline time-scale conversions in `shared/TimeScales.ps1` (`Get-TimeScaleLeapTable`, `ConvertFrom-UtcToTai`, `ConvertFrom-TaiToTt`, `ConvertTo-JulianDate`, `ConvertTo-J2000Day`, `ConvertTo-EraTurns`, `ConvertFrom-TtToTcb`, `ConvertTo-CaesiumCount`, `Build-TimeScaleDescent`) using exact `int64` tick arithmetic (avoiding `.AddSeconds` double truncation in .NET Core and `DateTime.Ticks` float precision loss) and carrying uncertainty bounds through every step (`|DUT1| < 0.9 s` added to ERA `±`; expired table degrades cleanly to `--` with reason). added `opinions taken off` (7-row stair `wall` / `world` / `day count` / `atoms` / `astronomers` / `sun-free` / `caesium`, 6 purple `plum-text` `- opinion` lines, right-aligned `M`/`C`/`S`, footer `enter the ladder   b back   ? why   q done`), updated `how we know` footer (`enter opinions taken off`), and added stub `the ladder` screen in `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/fraction-clock.ps1` (`-Screen descent`, 3-screen default `-Plain`, `descent` in `-Json`). note on the fixed instant `2026-12-11T20:40:07.5Z`: `JD` equals `2461386.3611979` to 7 decimals and caesium count at `± 0.02 s` formats as `7 816 436 666.1 x 10^9 ± 0.2 x 10^9`, while the exact IAU 2000 ERA rate (`1.00273781191135448` turns/`UT1` day * `9841.361197916667` days) yields `9868.3049938` turns rather than `9868.3049927` (`1.1e-6` difference). `run-tests.ps1` passed via `tools/rec.ps1` (`20 runs across 2 engine(s), 0 failed, 0 warned` on `winps-5.1` + `pwsh-7`, including `TimeScales.Tests.ps1` `6/6` and `FractionClockV2.Tests.ps1` `12/12`, plus `repo source lint ..... [ OK ]`). live `01-fraction-clock/fraction-clock.ps1 -Plain` via `tools/rec.ps1` (outside sandbox for UDP/123) returned `exit 0` and rendered all three screens (`0.12 s slow ± 0.02 s`, `TAI-UTC = 37 s, 158 d ago`, `TCB +24.44 s vs TT`, `caesium 7 816 510 041.6 x 10^9 ± 0.2 x 10^9`). added Frank's standing verbose-coding rule to `.agents/rules/shared.md` and applied it across all Commit 11 `.ps1` files (`shared/TimeScales.ps1`, `shared/tests/TimeScales.Tests.ps1`, `01-fraction-clock/FractionClockScreens.ps1`, `01-fraction-clock/fraction-clock.ps1`, `01-fraction-clock/tests/FractionClockV2.Tests.ps1`) with zero behavioural changes; AST audit confirmed `LINT=0`, `0` short variables outside loop counters, and all `46` functions documented, and `run-tests.ps1` passed again (`20 runs across 2 engine(s), 0 failed, 0 warned`). `reviewer` returned `PASS`.




