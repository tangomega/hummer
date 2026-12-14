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




## commit 12 - fraction clock v2, step 4 of 7: the ladder

**plan**
document NOAA solar, Meeus lunar/solstice, ISO week/calendar, ICS chronostratigraphy, CAI solar-system age, Planck 2018 universe age, and PDG Z-boson bounds in `research/ladder-rungs.md` and `shared/data/ladder-rungs.json`. build pure offline 25-rung calculations in `shared/Ladder.ps1`, extend `shared/TangoScreen.ps1` for `down`/`[` (shorter), `up`/`]` (longer), `a` (all of time), `b` back, and ~300 ms fall/rise transitions, and wire the interactive ladder views plus `-Plain`/`-Json` parity into `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/fraction-clock.ps1`. verify against the fixed `2026-12-11 14:40:07.5 Central` test values, run `run-tests.ps1` on both shells and one live `-Plain -Screen ladder` check via `tools/rec.ps1`, pass `reviewer`, and commit locally without pushing. see `buildlog/plans/11-commit12-ladder.md`.

**what happened**
documented primary NOAA Solar Calculations, Jean Meeus *Astronomical Algorithms* (2nd ed.) chapters 49 and 27, ISO 8601 week dates, Gregorian ordinal boundaries, ICS chronostratigraphic chart boundaries, CAI meteorite U-Pb solar-system age, Planck 2018 Lambda-CDM universe age, and PDG 2024 Z-boson lifetime in `research/ladder-rungs.md` and saved the `S`-provenance reference file in `shared/data/ladder-rungs.json`. built pure offline 25-rung calculations in `shared/Ladder.ps1` (8 sub-second unit counts derived dynamically from live `+/-`, the second, 9 wall-clock calendar rungs from local midnight including NOAA Kansas City `39.0997 N 94.5786 W` stand-in sunrise/sunset `+/- 2 min`, Meeus lunar age + next new moon, Meeus next solstice, ISO week, `2020s` + `2021-2030` decade, century, millennium, 7 rock/cosmos rungs, handover tracking, and the `1 ys .. universe` log ruler, degrading cleanly to `--` and whole digits offline). extended `shared/TangoScreen.ps1` with `down`/`[` (shorter), `up`/`]` (longer), `a` (all of time), `subViews`, `onTransition` callback, `allowFix`, and silent no-op handling for disabled keys, plus verbose-coding headers and descriptive variable names across all 13 functions. built the interactive ladder views in `01-fraction-clock/FractionClockScreens.ps1` (home showing only the second; exclusive shorter/longer views never shown together; ~300 ms stepped fall/rise animation skipped in `-Plain`/`-NoAnim`/redirected; `a` log ruler with `--` left of Z boson and `--` older than universe; view-specific footers and `what you are looking at` lines; `-Plain` labelled shorter/longer/all lists; `-Json` `ladder` + `THE LADDER` section) and wired `-Screen ladder` and background SNTP updates into `01-fraction-clock/fraction-clock.ps1`. added `shared/tests/Ladder.Tests.ps1` (`4/4`) and expanded `shared/tests/TangoScreen.Tests.ps1` (`5/5`) and `01-fraction-clock/tests/FractionClockV2.Tests.ps1` (`13/13`); verified all fixed-instant `2026-12-11 14:40:07.5 Central` values (`minute 12.50 %`, `hour 66.875 %`, `day 61.12 %`, `2026-W50-5` `65.87 %`, `month 2.83 d (9.5 %) +/- 2 min` online vs `3 d (9 %)` offline whole-percent degradation, `day 345/365` `94.41 %`, `2020s 69.44 %` / `2021-2030 59.44 %`, `century 25.94 %`, `millennium 2.594 %`, `5th Ga 56.73 %`, `Holocene 11 727 yr`). live `01-fraction-clock/fraction-clock.ps1 -Plain -Screen ladder` via `tools/rec.ps1` (outside sandbox for UDP/123) rendered all 25 rungs and `ALL OF TIME` cleanly within 100 columns (`+/- 0.04 s` propagated to `4.4 x 10^22 ys .. 44 ms`, `sunrise 07:27  sunset 16:56`, `month 3.09 d (10.4 %) +/- 2 min`, `next new moon 2027-01-07 14:24`, `next December solstice 2026-12-21 14:50`). `run-tests.ps1` passed via `tools/rec.ps1`: `22 runs across 2 engine(s), 0 failed, 0 warned` (`winps-5.1` + `pwsh-7`, plus `repo source lint ..... [ OK ]`). `reviewer` returned `PASS` after verbose-coding, doc-comment, and Moon 1-decimal precision updates.

## commit 13 - fraction clock v2, step 5 of 7: deep pages

**plan**
note: check out the 26 rung JSON files and `FORMAT.md` from `origin/claude/project-thread-y5niyc` into `01-fraction-clock/data/rungs/` (fixing `BCE` to `BC`), document Dionysius Exiguus and the `AD 1` / `AD 30 or 33` primary sources in `research/anno-domini.md`, and build the offline deep-page renderer in `01-fraction-clock/DeepPages.ps1` wired into `shared/Ladder.ps1`, `shared/TangoScreen.ps1`, `01-fraction-clock/FractionClockScreens.ps1`, and `01-fraction-clock/fraction-clock.ps1`. recompute all live `now` values from the clock (`now, written out` to 24 decimal places on `second` with `ms..ys` units and `AD (anno Domini)`, `start . --` + `universe-zoom.json` on `universe`, plus the `year`/`century`/`millennium` anno Domini lines), verify via `run-tests.ps1` on both shells and `reviewer`, and commit locally without pushing. see `buildlog/plans/12-commit13-deep-pages.md`.

**what happened**
note: checked out the updated 26 rung JSON files, `FORMAT.md`, and `FACTPASS.md` from `origin/claude/project-thread-y5niyc` (`6e94d2f`, including `1b8eea5`: `BCE` -> `BC`, `2251 BC`/`9701 BC`, `microsecond` headline fix, `eon`/`zeptosecond`/`nanosecond`/`geologic-age` fact updates, Phanerozoic `+/- 0.2 Ma`) into `01-fraction-clock/data/rungs/` without merging the branch. documented primary sources for Dionysius Exiguus (`AD 525`), the `AD 1` Nativity anchor (`C`, `+/-` ~`6-4 BC`), and the `AD 30 or 33` Crucifixion/Resurrection dating under Pontius Pilate (`S`) in `research/anno-domini.md`. extended `shared/Ladder.ps1` with live timestamp fields and the `AD <year>` keeper note on `year`, and extended `shared/TangoScreen.ps1` with `SelectableRungIds`, `DeepPages`, `RungId`, `up`/`down` selection inside shorter/longer views, `enter` to open deep pages, `left`/`right` stepping in ladder order (`yocto..universe`), and `b` back to the ladder. built `01-fraction-clock/DeepPages.ps1` (strictly 7-bit ASCII, verbose-coding compliant, reading UTF-8 JSONs explicitly) and wired deep pages, `year` keeper lines, `-Screen deep`, and `-Rung` into `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/fraction-clock.ps1`. every computed `now` value, `off_line`, sub-second `you_here` label/value, `microsecond`/`milli`/`femto`/`pico`/`nano` ruler marker, and `FACTPASS.md` section 2 live item (including `second` live caesium waves in `subline`, `eon` `0.2 Myr` `off_line`, `nanosecond` national clocks `off_line`, `hour` Moon average rate) recomputes live from `Ladder.ps1` / `V2Data` (or degrades to `--` offline), leaving `FACTPASS.md` section 4 Commit-12 items for Commit 15; `second` renders `now, written out` to 24 decimal places masked with `--` past live `+/-` with aligned `ms  us  ns  ps  fs  as  zs  ys` units and `yyyy-MM-dd AD (anno Domini)`; `universe` sets `start . --` on its left edge and attaches `universe-zoom.json`; `year`, `century`, and `millennium` include Frank's anno Domini lines with zero `BCE`, `CE`, `unsure`, or `???` anywhere. added `01-fraction-clock/tests/DeepPages.Tests.ps1` (`7/7`) and expanded `shared/tests/TangoScreen.Tests.ps1` (`6/6`). `run-tests.ps1` passed via `tools/rec.ps1`: `24 runs across 2 engine(s), 0 failed, 0 warned` (`winps-5.1` + `pwsh-7`, plus `repo source lint ..... [ OK ]`). `reviewer` returned `PASS`, and Commit 13 was updated locally without pushing.

## commit 14 - fraction clock v2, step 6 of 7: receipt and shared stamp

**plan**
note: built in the worktree `.worktrees/c14` on branch `c14-receipt` while commit 13 is built in the main tree. add `shared/HonestNow.ps1` (one honest "now" object with `±`, source, stratum, age, M/C/S label and the TAI/TT/TCB/JD/J2000/ERA scales, reusable by chapter 2) and key `s` on every fraction clock screen saving a 7-bit ASCII receipt of one instant to `Documents/fraction-clock/` (Linux `~/fraction-clock/`), with offline tests. see `buildlog/plans/13-commit14-receipt.md`.

**what happened**
built `shared/HonestNow.ps1` (`Build-HonestNow`, `Get-HonestNow`, `Select-HonestNowPrimaryProbe`, `Get-HonestNowProbeUncertaintySec`, `New-HonestNowScale`) returning one honest stamp `{utc, uncertainty_s, uncertainty_reason, source, stratum, stratum_reason, age_s, label, chain, scales:{tai, tt, tcb, jd, j2000_day, era_turns}, readings}` backed by `shared/TimeScales.ps1` and the SNTP chain, degrading cleanly offline to local whole-second UTC with `uncertainty_s = '--'` and reason `'offline'` (and whole-unit scales). built `01-fraction-clock/Receipt.ps1` (`Build-FractionClockReceiptLines`, `Save-FractionClockReceipt`, `Get-FractionClockReceiptDirectory`, `ConvertTo-ReceiptAscii`, `Protect-ReceiptText`) emitting strictly 7-bit ASCII single-instant receipts (header with version and instant, optional deep-page context when saved from a deep page, home answer, source chain, 7 descent stair rows, and all 25 ladder positions) with computer name, user name, user profile paths, email addresses, and raw laptop active-source detail scrubbed, saved to `Documents/fraction-clock/receipt-<utc>.txt` on Windows (`~/fraction-clock/` on Linux) without overwriting same-second receipts. added minimal additive `s` (`save`) + `-OnSave` support to `shared/TangoScreen.ps1` (dynamically showing `s receipt` and `receipt saved: <path>` in the footer on every screen including deep pages) and wired `-OnSave` into `01-fraction-clock/fraction-clock.ps1`. added offline tests in `shared/tests/HonestNow.Tests.ps1` (`6/6`) and `01-fraction-clock/tests/Receipt.Tests.ps1` (`6/6`). rebased onto `origin/main` (`3faf60f`, Commit 13), re-ran `run-tests.ps1` via `tools/rec.ps1` (`28 runs across 2 engine(s), 0 failed, 0 warned` on `winps-5.1` + `pwsh-7`, plus `repo source lint ..... [ OK ]`), and received a fresh `reviewer` `PASS`.

## commit 15 - fraction clock v2, step 7 of 7: fact pass

**plan**
note: squash-merge the fact pass from `origin/claude/project-thread-y5niyc` (`ec3e77c`, 13 files) onto `main` (`217fc11`), fixing the leap-second count (`27` since 1972), Cenozoic (`66.052 +/- 0.043 Ma`, Sprain et al. 2019) and Phanerozoic (`+/- 0.2 Ma`, ICS) boundaries, century `T` lookup, caesium TAI wording, offline how-we-know `UTC(k)` label, Z boson lifetime `+/-`, dated sky facts, and `Path.Combine` in receipt directory resolution. verify verbose-coding and ASCII-only rules, run `run-tests.ps1` in both `winps-5.1` and `pwsh-7`, pass `reviewer`, commit as `Commit 15: fraction clock v2 step 7 - fact pass`, and push `origin main`. see `buildlog/plans/14-commit15-fact-pass.md`.

**what happened**
note: fetched `origin`, verified `main` matched `origin/main` (`217fc11`), and squash-merged `origin/claude/project-thread-y5niyc` (`ec3e77c`), touching the exact 13 files (`01-fraction-clock/DeepPages.ps1`, `01-fraction-clock/FractionClockScreens.ps1`, `01-fraction-clock/Receipt.ps1`, `01-fraction-clock/data/rungs/eon.json`, `01-fraction-clock/data/rungs/era.json`, `01-fraction-clock/tests/DeepPages.Tests.ps1`, `01-fraction-clock/tests/FractionClockV2.Tests.ps1`, `01-fraction-clock/tests/Receipt.Tests.ps1`, `shared/Ladder.ps1`, `shared/TimeScales.ps1`, `shared/data/ladder-rungs.json`, `shared/tests/Ladder.Tests.ps1`, `shared/tests/TimeScales.Tests.ps1`). verified verbose-coding comments, descriptive variable names, and strictly 7-bit ASCII across all touched `.ps1` files. ran `run-tests.ps1` through `tools/rec.ps1` with zero code changes needed for Windows PowerShell 5.1: `28 runs across 2 engine(s), 0 failed, 0 warned` (`winps-5.1` + `pwsh-7`, including `DeepPages` 8/8, `FractionClockV2` 14/14, `Receipt` 6/6, `Ladder` 4/4, `TimeScales` 6/6, plus `repo source lint ..... [ OK ]`). `reviewer` returned `PASS`. committed on `main` as `Commit 15: fraction clock v2 step 7 - fact pass` and pushed to `origin main`.

## commit 16 - fraction clock v2, step 8: clarity pass

**plan**
note: squash-merge the clarity pass from `origin/claude/project-thread-y5niyc` (`fb83540`, 9 files) onto `main` (`fff2dd6`), updating ladder wording and layout (full unit names `yoctosecond`..`millisecond`, 12-wide rung column, dotted track for finer-than-+/- units with count only in `+/-`, offline second placed like minute, rock rows without `(--)`, `SHORTER`/`LONGER THAN A SECOND` banners, handover in words, UTC offset on sunrise/new moon/solstice, Gregorian keepers, all-of-time edge labels in words), descent lines (`spin taken as UTC`, `IERS table N d old`, `+24 s ahead of TT`), home offline (`nothing to plot (<reason>)`), how-we-know (`time source`, no age on unread values), and hanging indent in `Split-TangoWrapLines`. verify verbose-coding and ASCII-only rules, run `run-tests.ps1` in both `winps-5.1` and `pwsh-7`, inspect the ladder and a deep page in a real 100-column window, pass `reviewer`, commit as `Commit 16: fraction clock v2 step 8 - clarity pass`, and push `origin main`. see `buildlog/plans/15-commit16-clarity-pass.md`.

**what happened**
note: fetched `origin`, verified `main` matched `origin/main` (`fff2dd6`), and squash-merged `origin/claude/project-thread-y5niyc` (`fb83540`), touching the exact 9 files (`01-fraction-clock/FractionClockScreens.ps1`, `01-fraction-clock/Receipt.ps1`, `01-fraction-clock/tests/FractionClockV2.Tests.ps1`, `01-fraction-clock/tests/Receipt.Tests.ps1`, `shared/Ladder.ps1`, `shared/TangoShell.ps1`, `shared/TimeScales.ps1`, `shared/data/ladder-rungs.json`, `shared/tests/Ladder.Tests.ps1`). verified verbose-coding comments, descriptive variable names, and strictly 7-bit ASCII (`0` non-ASCII bytes) across all 8 `.ps1` files. initial `run-tests.ps1` passed on both `winps-5.1` and `pwsh-7` (`28 runs across 2 engine(s), 0 failed, 0 warned`) with zero Windows PowerShell 5.1 fixes needed. visual 100-column inspection of the ladder and deep pages (`second`, `year`) plus `reviewer` caught two 100-column wrap bugs: (1) `Format-FractionClockLadderRowLines` counted the fixed prefix as `71` instead of `72` columns (omitting the 1-char provenance column), causing `gigayear` (`oldest meteorite grains (U-Pb)`, 30 chars) to truncate and wrap a lone `b` onto the next line — fixed by tightening `valueColWidth` to `23` and using 1 space around provenance (`70`-column prefix, `30` columns for keeper); (2) `Build-FractionClockLadderLongerBodyLines` forced `Math.Max(2, Width - Length)` on the online handover divider (99 chars at `± 0.02 s`), overflowing to 101 columns and wrapping an orphan `─` — fixed by setting `$tailLength = $Width - $handoverLabel.Length` and tightening the online handover phrase in `shared/Ladder.ps1` to `± 30 yr+`. added regression assertions for both in `01-fraction-clock/tests/FractionClockV2.Tests.ps1`, re-ran `run-tests.ps1` through `tools/rec.ps1` (`28 runs across 2 engine(s), 0 failed, 0 warned` on `winps-5.1` + `pwsh-7`, plus `repo source lint ..... [ OK ]`), and received `reviewer` `PASS`. committed on `main` as `Commit 16: fraction clock v2 step 8 - clarity pass` and pushed to `origin main`.


## commit 17 - fraction clock v2, step 9: phone page

**plan**
note: squash-merge the phone page (`fraction-clock -Serve`) from `origin/claude/project-thread-y5niyc` (`db56ea6`, 5 files) onto `main` (`ab15462`), adding `01-fraction-clock/PhonePage.ps1`, `01-fraction-clock/fraction-clock-phone.cmd`, `-Serve`/`-Port` wiring in `01-fraction-clock/fraction-clock.ps1`, `01-fraction-clock/tests/PhonePage.Tests.ps1`, and `research/phone-page.md`. verify verbose-coding, CRLF on the `.cmd` launcher, and 7-bit ASCII source, run `run-tests.ps1` in both `winps-5.1` and `pwsh-7` without binding `0.0.0.0`, get `reviewer` PASS, commit as `Commit 17: fraction clock v2 step 9 - phone page`, and push `origin main`. see `buildlog/plans/16-commit17-phone-page.md`.

**what happened**
note: fetched `origin`, verified `main` matched `origin/main` (`ab15462`), and squash-merged `origin/claude/project-thread-y5niyc` (`db56ea6`), touching the exact 5 files (`01-fraction-clock/PhonePage.ps1`, `01-fraction-clock/fraction-clock-phone.cmd`, `01-fraction-clock/fraction-clock.ps1`, `01-fraction-clock/tests/PhonePage.Tests.ps1`, `research/phone-page.md`). verified verbose-coding comments, descriptive variable names, CRLF line endings on `fraction-clock-phone.cmd`, and strictly 7-bit ASCII (`0` non-ASCII bytes) across all 5 files. initial `run-tests.ps1` passed on both `winps-5.1` and `pwsh-7` (`30 runs across 2 engine(s), 0 failed, 0 warned`, `repo source lint ..... [ OK ]`) with zero Windows PowerShell 5.1 fixes needed. `reviewer` flagged 6 tangoSHELL honesty/error-handling items: (1) `measure()` and `chain()` in `PhonePage.ps1` now guard `laptopUncMs === null || laptopUncMs <= 0` instead of inventing `± 0.000 s`; (2) `Format-PhonePageOffsetText` now degrades null or `<= 0` `$UncMs` to `-- (no uncertainty)` without inventing decimals; (3) removed CSS transitions on `#drop` and `#drop .tri`, switched `#drop .sub` from `--dim` to `--ash`, and honoured `prefers-reduced-motion: reduce`; (4) named `BIPM` on the `UTC` chain row; (5) added `try/catch` (and `res.ok` check) around `fetch("/now")` in `measure()` to report `✕ unreachable` with `why`/`try` and `--`; (6) wrapped `Start-PhonePageServer` in `fraction-clock.ps1` with `try/catch` for `SocketException` (`✕ unreachable`, exit `3`) and unexpected crash (`✕ crash`, exit `4`). updated assertions in `PhonePage.Tests.ps1`, re-ran `run-tests.ps1` through `tools/rec.ps1` (`30 runs across 2 engine(s), 0 failed, 0 warned`, `repo source lint ..... [ OK ]`), and received `reviewer` `PASS`. neither `01-fraction-clock/PLAN-v2.md` nor `.agents/rules/01-fraction-clock.md` had a CLI flags list, so neither was modified. committed on `main` as `Commit 17: fraction clock v2 step 9 - phone page` and pushed to `origin main`.


## commit 17a - fraction clock phone page: survive spare connections, router-facing address only

**plan**
note: fetch and squash-merge `origin/claude/project-thread-y5niyc` (`200493f` and `57b65bd`, touching `01-fraction-clock/PhonePage.ps1` and `01-fraction-clock/tests/PhonePage.Tests.ps1`) onto `main` (`817de10`). fixes spare idle browser connections stalling or stopping the server and restricts the displayed address list to interfaces with a default gateway. run `run-tests.ps1` in `winps-5.1` and `pwsh-7`, get `reviewer` PASS, commit as `Commit 17a: fraction clock phone page - survive spare connections, router-facing address only`, and push to `origin main`.

**what happened**
note: fetched `origin/claude/project-thread-y5niyc` (`200493f` and `57b65bd`) and squash-merged it onto `main` (`817de10`), updating `01-fraction-clock/PhonePage.ps1` and `01-fraction-clock/tests/PhonePage.Tests.ps1`. `Start-PhonePageServer` now accepts waiting connections without blocking, serves each only when bytes are available (`Invoke-PhonePageServeClient`), closes idle spare connections after 10 s, and logs dropped connections without stopping the server; `Get-PhonePageLanAddresses` now prefers interfaces with an IPv4 default gateway so virtual WSL/Hyper-V adapters (such as `172.29.0.1`) are omitted. `reviewer` flagged two test-hardening items and two minor guards: added optional `-ListenAddress` (bound to `127.0.0.1` in the test), `-MaxWaitSeconds`, and `-ReadySignal` (`ManualResetEventSlim`) to `Start-PhonePageServer`, guarded `$null -ne $gatewayInfo.Address` and mid-pass `-MaxRequests` cap, and updated the spare-connection test in `PhonePage.Tests.ps1` to use an explicit opened runspace, `$readySignal.Wait(5000)`, and IPv4 `TcpClient`s. re-ran `run-tests.ps1` through `tools/rec.ps1`: `30 runs across 2 engine(s), 0 failed, 0 warned` (`PhonePage.Tests.ps1` `8/8` on both `winps-5.1` and `pwsh-7`, plus `repo source lint ..... [ OK ]`), and `reviewer` returned `PASS`. committed as `Commit 17a: fraction clock phone page - survive spare connections, router-facing address only` and pushed to `origin main`.


## commit 17b - fraction clock launcher: double-click no longer closes at once

**plan**
note: Frank reported that double-clicking `fraction-clock.cmd` did nothing. reproduced it: Explorer starts `cmd.exe /c ""<path>" "`, and the quotes in `%cmdcmdline%` broke the `if "%_x%"=="%_cl%"` test with a syntax error ("was unexpected at this time"), so the window closed at once with exit `255`. fix: strip quotes from `%cmdcmdline%` before the test.

**what happened**
note: changed one line in `01-fraction-clock/fraction-clock.cmd` (`set "_cl=%cmdcmdline:"=%"`) with a comment. a double-click-style launch (`Start-Process`) now keeps the window open and starts `fraction-clock.ps1` under `pwsh`; `fraction-clock-phone.cmd` calls the same launcher, so it is fixed too. CRLF kept. ran `run-tests.ps1` through `tools/rec.ps1`: `30 runs across 2 engine(s), 0 failed, 0 warned`, `repo source lint ..... [ OK ]`.


## commit 17c - fraction clock: interactive screens no longer stay blank

**plan**
note: Frank reported the double-clicked clock window stayed blank. found that `Invoke-TangoScreenSession` wrote every screen line with `Write-Output`, and `fraction-clock.ps1` calls it as `$null = Invoke-TangoScreenSession ...`, so every line was swallowed while the session waited for a key. `-Plain` and the tests (which pass `-OutWriter`) never took that path. fix: the default line writer goes straight to `[Console]::Out`.

**what happened**
note: changed the default writer in `shared/TangoScreen.ps1` to `[Console]::Out.WriteLine($Text)` and added a regression test in `shared/tests/TangoScreen.Tests.ps1`. a double-click launch now paints the live home screen (`0.87 s fast +/- 0.03 s via time.nist.gov`). ran `run-tests.ps1` through `tools/rec.ps1`: `30 runs across 2 engine(s), 0 failed, 0 warned`, `repo source lint ..... [ OK ]`.


## commit 18 - since breakfast: folder, version, rules, breakfast time

**plan**
note: chapter 2 starts. Frank approved `buildlog/plans/17-chapter2-house.md` with one yes for every step (2026-12-14). this step adds `02-since-breakfast/` with `VERSION` (`0.1.0-dev`) and `config.json` (breakfast `08:15`, set by Frank), the glob rule `.agents/rules/02-since-breakfast.md` with chapter 2's invariants, an `AGENTS.md` line, the plan file, and `buildlog/handoff.md`. no code yet.

**what happened**
note: Claude in Chrome was not connected on this laptop, so the Antigravity chat could not be reached; the build runs in Claude Code on the laptop (Frank's stated fallback). files added as planned. no tests change in this step.

## commit 19 - since breakfast - reading shape and source plugin contract

**plan**
note: add the one reading shape every chapter 2 source returns (`02-since-breakfast/HouseReading.ps1`: room, sensor, quantity from a closed list so a laptop chip is never room air, celsius, bound or its reason, step, M/C/S label, kind live/replay/fixture) and the plugin contract `sources/FORMAT.md` (info, available, pure build, live read).

**what happened**
note: added `HouseReading.ps1` (New-HouseReading refuses misleading shapes; Format-HouseCelsiusText never prints a decimal without a bound, and shows whole-kelvin sources in whole units) and `sources/FORMAT.md`. `run-tests.ps1` passed on winps-5.1 and pwsh-7 (44 runs, 0 failed, repo source lint ok).


## commit 20 - since breakfast - this laptop and Linux machines as sensors

**plan**
note: two source plugins that read what a machine already measures, named for what it measures: Windows thermal zones (performance counter, no admin, whole kelvin) and Linux sysfs (thermal zones, hwmon, battery). quantity chip, board or battery, never air.

**what happened**
note: added `sources/WindowsThermalZoneSource.ps1` and `sources/LinuxSysfsSource.ps1` with hand-written fixtures, tests (10 and 12 cases, pass on winps-5.1 and pwsh-7) and `research/since-breakfast-device-sensors.md`. this laptop reports two zones (315 K and 314 K at the probe); they show as `42 C +- -- (accuracy not documented)`. caveats kept in the note: the Microsoft counter page could not be fetched, and the Linux millidegree units for thermal zones and hwmon are marked unverified. the live Linux path has not run on a Linux machine yet.


## commit 21 - since breakfast - live outside from the nearest weather station

**plan**
note: a source plugin for the US National Weather Service API (points, stations, latest observation), labelled S with the station named and its observation time as the age. no default location; a generic client name and nothing personal is sent.

**what happened**
note: added `sources/WeatherGovSource.ps1`, four hand-written fixtures, 14 tests including a loopback fake API on 127.0.0.1 (pass on winps-5.1 and pwsh-7), and `research/weather-gov.md`. the bound is +-1.0 C from the ASOS User's Guide (1998, table 1), stated for ASOS stations only; the note says the newer HMP155E probe's figure was not found. with no location set the reading is `-- (location not set)`.


## commit 22 - since breakfast - optional sensor kit parsers

**plan**
note: pure parsers for the optional kit, tested on hand-written bytes: the Sensirion SHT45 over I2C (CRC-8, datasheet conversion, bound read from the datasheet) and the pvvx bluetooth thermometer advertisement.

**what happened**
note: added `sources/Sht45Source.ps1` and `sources/PvvxBleSource.ps1`, six hand-written fixtures (made-up MACs), 17 and 12 tests (pass on winps-5.1 and pwsh-7), and `research/optional-sensor-kit.md`. SHT4x datasheet v7.3: typical 0.1 C, max read from figure 13 as 0.3 C from -40 to 80 C (a graph reading, said so); outside that range the bound is `--`. pvvx readings carry no bound until a side-by-side run measures them. no hardware is attached, so neither live path has run.


## commit 23 - since breakfast - the house as a heat machine (maths)

**plan**
note: fit each room's cooling time constant with Newton's law of cooling: find quiet cooling windows, fit ln(room - outside) against time by least squares, report tau with a 2-sigma bound from the fit, reject poor windows with reasons, rank rooms by tau. it never says why a room cooled.

**what happened**
note: added `HeatMachine.ps1`, 12 tests (exact exponential recovers tau to 1e-6; noisy series bound contains the true tau in at least 17 of 20 seeds; warming, gaps and short runs rejected with reasons; pass on winps-5.1 and pwsh-7) and `research/newton-cooling.md`. on the replay recording against its own outside sensor T6, all 8 rooms get a median tau (ironing room 7.7 h shortest, kitchen 37.6 h longest). the bound covers fit scatter only, and the note says the slope standard-error formula still needs a textbook check.


## commit 24 - since breakfast - ladder of warmth data

**plan**
note: the rungs for a ladder of warmth, like chapter 1's ladder of time: from absolute zero (exact by definition) to the Sun's core (modelled, said so), each with a primary source and its stated bound, and a live kitchen rung.

**what happened**
note: added `data/warmth-rungs.json` (14 rungs, 13 sourced and 1 live), `research/warmth-ladder.md` and 8 tests (ascending, sourced, modelled and exact rungs marked, ASCII; pass on winps-5.1 and pwsh-7). tungsten's melting point was dropped for lack of a primary source with a bound. weak spots are listed in the note (lab record has no stated bound; water boiling 0.001 K from NIST without a primary reference; Bahcall citation details from memory).


## commit 25 - since breakfast - append-only ledger

**plan**
note: an append-only ledger in `shared/` (chapter 3 may reuse it): one JSON line per reading, one file per UTC day, a folder per kind so live and fixture rows never mix; replay rows are refused because the recording is its own ledger. tests for the ledger and for the reading shape.

**what happened**
note: added `shared/Ledger.ps1`, `shared/tests/Ledger.Tests.ps1` (16) and `02-since-breakfast/tests/HouseReading.Tests.ps1` (22), passing on winps-5.1 and pwsh-7. the test writer found that a line of valid JSON with no `observed_utc` aborted a whole query; it is now skipped and counted like other bad lines, with a test. PowerShell 7 turns ISO text into DateTime while parsing JSON; the ledger puts it back to the exact stored text so both engines agree.


## commit 26 - since breakfast - the replay house

**plan**
note: add the recorded house that stands in until real sensors exist: the UCI appliances energy prediction dataset (CC BY 4.0), trimmed to its timestamp and temperature columns, and a replay source that reads it as house readings labelled S, kind replay, never this house, with the recording's own local times.

**what happened**
note: added `data/replay/uci-appliances-energy-2016.csv` (19,735 rows, 2016-01-11 17:00 to 2016-05-27 18:00; columns date, T1-T9, T_out; values rounded to 4 decimals, nothing else changed), `sources/ReplaySource.ps1` (columnar typed arrays: building one hashtable per cell took about 17 s on pwsh, typed arrays parse in about 2 s), two verbatim test slices with a README, 25 tests (pass on winps-5.1 and pwsh-7) and `research/since-breakfast-replay.md`. the source states no sensor accuracy, no time zone and no town, so absolute values print `-- (accuracy not stated by source)` and times are shown as recorded local time.


## commit 27 - since breakfast - the breakfast answer

**plan**
note: the answer itself: find the breakfast reading (last at or before breakfast, within 10 min; yesterday before breakfast), measure each sensor's repeatability from its quiet hours, and say colder or warmer only when the change is larger than that bound. also a registry that finds every source plugin and asks it whether it can run here.

**what happened**
note: added `Breakfast.ps1` (3 sd of successive differences 01:00-05:00, at most 15 min apart, at least 30, floored at the sensor step), `SourceRegistry.ps1` (an empty or broken plugin is listed with `plugin did not answer`, never hidden), 31 breakfast tests and 9 registry tests, passing on winps-5.1 and pwsh-7. on the replay at 2016-01-12 11:30 the kitchen reads `0.2 C warmer than at 08:10 +- 0.1 C`. PowerShell unrolls a one-item array on return; callers wrap results in `@()`.


## commit 28 - since breakfast - text rules and a local outbox

**plan**
note: four text rules (breakfast change beyond 1 C past its bound, fast change, silent sensor, outside below zero) written to a local outbox file only; nothing is ever sent.

**what happened**
note: added `TextRules.ps1` (pure rules with state so one event is one text, `Add-TextOutbox`, `Read-TextOutbox`, `Format-TextOutboxPlain`), 26 tests on winps-5.1 and pwsh-7 (edges, once-per-day state, replay prefix, no network calls, voice), and a sample outbox for the replay week 2016-01-12 to 18 at breakfast 08:15. with a 30-minute quiet period fast-change gave about 30 texts a day from ordinary heating swings, so a room now stays quiet for 2 hours after one: 130 texts in the week (36 breakfast-change, 94 fast-change). outside-below-zero cannot fire on the replay, which states no absolute bound; it is skipped with that reason.


## commit 29 - since breakfast - fridge chart and weekly almanac

**plan**
note: the printed views: a one-page daily fridge chart (one panel per sensor, breakfast line, the measured repeatability band, the answer under each) and a weekly almanac, both plain HTML that prints on A4.

**what happened**
note: added `Prints.ps1` (`Build-DailyFridgeChartHtml`, `Build-WeeklyAlmanacHtml`, `Save-PrintHtml`), 17 tests on winps-5.1 and pwsh-7 (REPLAY line first, lines break at gaps over 15 min, no NaN, no scripts or external requests, ASCII), and sample pages with PNGs for 2016-01-12 and its week in `buildlog/snapshots/`. the replay samples every 10 min, so breakfast at 08:15 reads the 08:10 value and the page says so. the chart prints absolute values to one decimal as recorded and states that the source gives no accuracy for them; only the changes carry a bound.


## commit 30 - since breakfast - the app and its phone page

**plan**
note: the double-click app: one calm answer on the home screen (the kitchen first, then every room, then what this machine measures now), with depth behind enter: rooms, the day so far, floor plan, how we know, heat machine, ladder of warmth, sensors. its own logo drop, -Plain, -Json (the model itself), launchers for Windows and Linux, and the same answer on a phone page.

**what happened**
note: added `since-breakfast.ps1`, `SinceBreakfastScreens.ps1` (8 screens), `HouseModel.ps1` (the one model every view draws from; derived replay results cached in `cache/`), `HousePhonePage.ps1` (`-Serve`, port 8643, reuses chapter 1's address finder), launchers `.cmd`/`.sh`/`.desktop`, 12 app tests and 4 phone tests on winps-5.1 and pwsh-7, and captures of every screen plus the phone page in `buildlog/snapshots/` (replay 2016-01-12 11:30). full suite: 62 runs across 2 engines, 0 failed. fixes on the way: a child run under the test runner read the t> glyph in the wrong code page, so the app now sets UTF-8 output; the laptop chip conversion now rounds to 2 decimals (whole kelvin minus 273.15 left float noise in the ledger); the day legend said darker = warmer where the fuller cell is warmer. a warm start takes about 8 s on pwsh 7 and 4 s on 5.1, so the logo shows while the model builds.


## commit 31 - since breakfast - the always-on house service

**plan**
note: the service that makes the house real once sensors exist: every 10 minutes stamp the moment with HonestNow, read each live source that can run here, append to the ledger, measure repeatability from the ledger's own quiet hours, run the text rules, write texts to a local file. nothing is sent.

**what happened**
note: added `HouseService.ps1` (one testable tick), `since-breakfast-service.ps1` (-Once, -Ticks, -IntervalSeconds at least 60, -Offline, -Json), a `.cmd` launcher and a systemd user unit for the Pi, and 6 tests on winps-5.1 and pwsh-7 (stamp on every row, unknown clock bound kept as null, no text without a measured bound, one breakfast text per day, nothing outside the service folder). the launcher script for Linux is now marked executable in git. on this laptop a tick appends the two thermal zones (whole kelvin, chip, not room air) stamped `+- 0.03 s (sntp:time.nist.gov)`; with -Offline the stamp says `+- -- (offline)`. no Windows scheduled task was registered: that would change system settings, so the service runs when started.


## commit 32 - since breakfast - side by side

**plan**
note: how a spare laptop or any cheap device becomes a room thermometer: run it next to a reference with a stated bound and measure its offset and worst error, instead of trusting it.

**what happened**
note: added `SideBySide.ps1`: pairs within 5 min, offset = median difference, bound = worst remaining difference + the reference's stated bound (no statistical assumption), only after 36 pairs over a span of at least 1 C; outside that span a compared reading keeps `--` for its bound. 4 tests on winps-5.1 and pwsh-7. a test helper first built its error pattern as `@(..., 0.5 * $x)`, which PowerShell reads as the whole array times $x; parentheses fixed it. nothing is compared yet: the only reference with a stated bound is the optional SHT45 kit.


## commit 33 - since breakfast - peer machines

**plan**
note: a spare laptop or the Pi running the app with -Serve becomes a source for this machine: its own live readings, fetched from its /model.json, labelled S with the peer named.

**what happened**
note: added `sources/PeerSource.ps1` (peers only from addresses typed into config.json, generic client name, 5 s timeout; readings keep the peer's bound, reason and observation time; replay rows and unknown quantities are never taken) and 4 tests on winps-5.1 and pwsh-7 with a loopback fake peer and a closed port. the app reads peers when config.json names any; the service picks the plugin up through the registry. no peer is set in the committed config, so it shows `-- (no peer set)` on the sensors screen.


## commit 34 - since breakfast - fact pass

**plan**
note: read every screen as a stranger would and fix anything that says more than was measured.

**what happened**
note: the ladder printed `273.15 K exact` beside `water freezing` and `5772 K exact` beside `the sun's visible surface`; both are defined values (the celsius zero, an IAU nominal value), not measurements of water or the Sun. renamed them `zero on the celsius scale` and `the sun's surface, IAU nominal`, and defined rungs now say `by definition`. range rungs show their range (`1 MK to 2 MK`, `308.88 K to 310.56 K`) instead of the midpoint used to order them. research note headings follow. captures regenerated; rung and app tests pass on winps-5.1 and pwsh-7. left as it is, and said here: the printed fridge chart shows absolute values to one decimal with the accuracy stated once in its header, not beside each number.


## commit 35 - since breakfast 0.1.0

**plan**
note: close the chapter's first version: version number, the plan's commit table as it was built, the handoff note for the next tool, fresh captures.

**what happened**
note: VERSION is 0.1.0. the plan now has an as-built table: 30 planned steps landed in 18 commits (18 to 35), all but the clarity pass as its own commit. the handoff says why the Antigravity chat was not used (it is a desktop IDE that computer control may only click, and it does not run in a Chrome tab) and what is still open (real sensors, a location for weather.gov, the real floor plan, a side-by-side reference). captures show 0.1.0. full suite: 68 runs across 2 engines, 0 failed, repo source lint ok.


## commit 36 - since breakfast - REPLAY on every screen

**plan**
note: every capture for the demo must show that the data is the replay house, so every screen carries the REPLAY line, not only the ones with room numbers; and a short done list beside the captures.

**what happened**
note: the how-we-know, ladder and sensors screens now open with the REPLAY line too, and the app tests require it on all 8 screens (pass on winps-5.1 and pwsh-7). captures regenerated; `buildlog/snapshots/since-breakfast-done.md` lists each capture, how to run the app, and what is not done and why.


## commit 37 - since breakfast - review fixes, service and sources

**plan**
note: an independent review of chapter 2 found 12 problems; fix the ones in the service, the model and the sources first (the heat machine and text rules follow in their own commits).

**what happened**
note: a source that fails with no observation time (weather.gov unreachable) no longer crashes the service: it is filed at the tick's clock time with its reason (new test). the service keeps a bound per sensor (`room|sensor`) as well as per room. a one-room source such as the SHT45 now gets its room from config.json `rooms`. -Offline also leaves out peer machines. the breakfast note reads `breakfast_set_by` from config instead of a name in code. a side-by-side reading not yet compared keeps its own quantity instead of becoming room air. weather values with qc flag X are not shown. tests for the service, side by side, weather and the app pass on winps-5.1 and pwsh-7. still open: the ASOS bound is applied to whichever station weather.gov lists first, and bounds are rounded to nearest, not up.


## commit 38 - since breakfast - heat machine claims only what cooled

**plan**
note: review findings 2 and 3: a cooling time was fitted for a room that never cooled, and rooms were ranked when their spreads overlapped.

**what happened**
note: a cooling window is now kept only when the room fell by more than its repeatability bound (`room fell 0.0 C, not more than its bound 0.1 C`). a stricter rule (outside must move less than the room falls) was tried and dropped: the fit already uses room minus outside, and it left 4 windows in the whole replay. a room is ranked only when its spread overlaps no other room's; on the replay every spread overlaps, so the heat screen shows `--` in place of every rank and says why. the median of several windows prints in whole hours. the derived cache format moved to 2 so old ranks are not reused. heat machine tests 18 on winps-5.1 and pwsh-7; full suite 68 runs, 0 failed. captures and the done list follow.


## commit 39 - since breakfast - texts that do not repeat

**plan**
note: review findings 4 to 6: the below-zero text repeated each tick, an hourly station looked silent every hour, and a room's bound was lent to every sensor in it.

**what happened**
note: text rules keep the newest reading they have processed per sensor, so a freezing spell texts once. silence is judged against each sensor's own interval (the larger of 16 minutes and twice its median interval), and `outside outside air` reads `outside air`. bounds and quiet periods are keyed by room and sensor; the service no longer writes a room-wide bound, so a sensor with too little history is skipped with its reason. text rules tests 34, service 7, on winps-5.1 and pwsh-7. the replay outbox sample is unchanged (130 texts). the chapter's lessons are written as proposed skill edits in `buildlog/plans/17-chapter2-lessons-proposed.md`; no skill file was edited.


## commit 40 - since breakfast - station network checked, bounds rounded up

**plan**
note: close the two issues the first review left open: the ASOS accuracy lent to any station, and bounds rounded to nearest.

**what happened**
note: weather.gov names a station's network only in its record's `provider` field (KBOS: `ASOS-HFM`; note in `research/weather-gov.md`). the ±1.0 °C bound is now used only when the provider starts with ASOS; any other provider, or none, gives `--` with the reason (new test, also covering qc flag X). `shared/` gains `Get-TangoBoundRoundedUp` and `Format-TangoBound`: a bound is rounded away from zero at its own decimals (0.1033 -> 0.2). the change bound is rounded up once where it is measured, so the verdict and every display use the same number; the fitted value stays as `bound_raw_c`. the replay headline is unchanged (`0.2 °C warmer than at 08:10 ± 0.1 °C`); a service test text moved from ± 0.03 to ± 0.04. breakfast, service, weather and shared tests pass on winps-5.1 and pwsh-7.


## commit 41 - since breakfast - this laptop as a LIVE test room

**plan**
note: make the app live on this laptop: its own sensors as a real test room beside the replay house, marked LIVE, under the same breakfast rules, with no location asked or guessed.

**what happened**
note: added `LiveRoom.ps1`: reads the last 3 days of the service's ledger, keeps only rows measured here (M), and asks each sensor the breakfast question with Breakfast.ps1's rules unchanged. the home screen's here block opens with `LIVE . this machine . measured here, today`, then the readings now, then each chip's answer and the ledger's span. today the answers are `-- (no reading at or before 08:15)`: the service started at 12:40, and the change bound needs a night of quiet hours. outside stays `-- (location not set)`; no location is read from the system. the live room always uses the real clock (-ReplayTime moves only the replay cursor). -Serve now reads every live plugin through the registry (room sensors too) but never peers, so a peer cannot get relayed readings back. a reading time more than a minute in the future shows `age -- (source clock ahead)` instead of a fresh age. 4 new tests; app and live room tests pass on winps-5.1 and pwsh-7.


## commit 42 - since breakfast - clarity pass, verdicts judged as shown

**plan**
note: read every screen as a stranger would (chapter one's clarity pass: opinions off, home, how we know, wrapping, no age on unread values) and fix what does not read true.

**what happened**
note: the floor plan showed the kitchen at ± 0.2 °C while home said ± 0.1 °C: the replay cache held the raw bound and the home text rounded it to nearest. the breakfast answer now rounds a passed-in bound up too (derived cache format 3), and a room is called colder or warmer only when its change, rounded as shown, is larger than the bound; a 0.23 change against ± 0.2 printed as `0.2 warmer ± 0.2` and no longer does. at replay 11:30 the kitchen now reads `no change larger than ± 0.2 °C since 08:10`; at 13:00 `0.4 °C warmer than at 08:10 ± 0.2 °C`, which the app test now checks with the LIVE line. the heat screen gives the reason in place of numbers for a room with no kept window (the kitchen, now that its bound is 0.2), and live sensors read `zone tzs0` instead of `\_tz.tzs0`. app, breakfast, service, text rules and live room tests pass on winps-5.1 and pwsh-7.


## commit 43 - since breakfast - second review fixes

**plan**
note: a second independent review covered the phone page, peers, the device sources and prints (11 findings); fix them.

**what happened**
note: phone page server: one 3 s deadline per request and an 8 KB cap on the request head (a client trickling a byte at a time held it 16 s before), and the model is rebuilt between requests every 300 s, never inside one. the page says `this machine`, gives breakfast `--` with its reason, and shows the offset note only with an answer. peers: only readings the peer measured itself (M) are taken, never S or relayed `peer` rows; one bad reading is rejected with its reason instead of dropping the peer; a reading time more than 60 s ahead gives no value, `peer clock ahead by N s`; no private address in comments. thermal zones outside 200 to 400 K print `-- (zone reported N K, not plausible)`. prints have no default breakfast time. a heat machine comment that described a removed check now matches the code. the home cursor line says `breakfast -- (not set)` instead of a bare `--`. tests: phone page 8, peers 8, thermal zones 11, prints 18, heat 18, app 12, each on winps-5.1 and pwsh-7.


## commit 44 - since breakfast - printed charts as honest as the screens, fresh captures

**plan**
note: the fridge chart and almanac printed absolute values with no bound and their own change bounds; make them match the app, then recapture everything for the demo.

**what happened**
note: each fridge panel now reads `S breakfast 08:10 19.8 C ± -- . last 23:50 19.5 C ± --` with `absolute ± -- (accuracy not stated by source)` once below; the almanac marks its rows `lowest S ±--` and `highest S ±--`. prints key repeatability by room and sensor and draw the band from the rounded-up bound, so every panel sentence equals the app's (kitchen `0.3 °C colder than at 08:10 ± 0.2 °C`). the footer reads VERSION (0.1.0). prints tests 24 on winps-5.1 and pwsh-7. captures are now at replay 13:00 (the 11:30 text capture is removed) and include the LIVE block from the service's ledger; the outbox sample has 106 texts with the rounded-up bounds; the done list is updated. full suite: 70 runs across 2 engines, 0 failed, repo source lint ok.


## commit 45 - since breakfast - LIVE block on the phone page

**plan**
note: the phone page should carry the same LIVE block as the home screen, and its capture should be taken at a real phone width.

**what happened**
note: the phone page's here block opens with the LIVE line and lists each live sensor's breakfast answer from the service's ledger. the old phone capture was taken in a desktop Chromium whose window cannot be narrower than about 500 px, so text ran off the right edge; it is now taken with the headless shell at 390 px (iPhone width), where everything wraps. phone page tests 8 on winps-5.1 and pwsh-7 (the LIVE block itself has no test yet).


## commit 46 - since breakfast - tests for round two, written in Antigravity

**plan**
note: Claude in Chrome reached the Antigravity web remote again, so the remaining polish goes there first: one prompt to Gemini (Gemini 4 Neon Medium, settings untouched) to add tests for fixes that had none, with no commits on its side.

**what happened**
note: Gemini added 6 tests in 4 files and ran them on both engines: the phone page's LIVE block with and without a live room; the service passing a room from config.json to a one-room plugin; -Offline leaving out weather.gov and peers; a side-by-side reading with no comparison keeping its own quantity; the breakfast note read from `breakfast_set_by` or `set in config.json`. Claude Code reviewed the diff (tests only, no production code) and reran the suites: phone page 9, service 9, side by side 5, app 13, on winps-5.1 and pwsh-7.


## commit 47 - since breakfast - LIVE block fixes from a Gemini review

**plan**
note: Gemini in Antigravity reviewed the LIVE test room read-only and found 8 issues; 7 checked out in the code. Gemini fixed those 7 with tests, no commits on its side; Claude Code reviews, runs the suite and commits. The eighth (the CLI and -Serve reading live sources by different paths) is left for later.

**what happened**
note: live ledger line keeps the end date when the span crosses midnight and shows -- instead of throwing when a time is missing; -- (no live source read) is printed once, under the LIVE line; the -Offline weather.gov row no longer shows an invented age; live room rows end in the C mark and cannot repeat the room word; the home screen says this machine; the breakfast reading must be on the breakfast day, and a missing one from yesterday says yesterday; the exit code checks the verdict -- that the answer really uses. full suite 70 runs across winps-5.1 and pwsh-7, 0 failed, repo lint OK.
