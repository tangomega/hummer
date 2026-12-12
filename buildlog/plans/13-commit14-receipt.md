# commit 14 plan: fraction clock v2, step 6 of 7 (receipt and shared stamp)

full v2 plan: `01-fraction-clock/PLAN-v2.md`. built in the separate worktree `.worktrees/c14` on branch `c14-receipt` (from `origin/main` at `bdb1b24`) while commit 13 (deep pages) is built in the main working tree. rebase onto `origin/main` after commit 13 lands, then re-test and re-review before pushing.

approval: the step was specified in full by the user in the request (files, behaviour, tests, worktree, no push), which is taken as the approval for this plan.

## changes

1. `shared/HonestNow.ps1`: `Build-HonestNow` (pure) and `Get-HonestNow` (live wrapper). returns one object `{utc, uncertainty_s, uncertainty_reason, source, stratum, age_s, label, scales:{tai, tt, tcb, jd, j2000_day, era_turns}, readings}` for one instant. with an answering SNTP probe: `utc` = laptop clock + measured offset, `uncertainty_s` = probe bound to UTC (never finer than one NTP short tick), `label` `M`. offline or no answer: `utc` from the local clock, `uncertainty_s` `--` with the reason, scales degraded to whole units the way `Build-TimeScaleDescent` already does. scales come from `shared/TimeScales.ps1`. the SNTP client still lives in `01-fraction-clock/SntpClient.ps1`; `Get-HonestNow` loads it from there only when a live query is needed (stated coupling; moving it to `shared/` is left for chapter 2).
2. `01-fraction-clock/Receipt.ps1` (new file, so `FractionClockScreens.ps1` stays untouched): builds a 7-bit ASCII plain-text receipt from one v2 report (one instant): header with version and the instant, the home answer, the source chain, the 7 descent stair values, and all ladder positions. glyphs are spelled out (`+/-`, `.`, `->`). the laptop's own time-source detail is not written (it can name a local machine), and the computer name and user name are scrubbed from every line as a guard. saved as `Documents/fraction-clock/receipt-<yyyyMMddTHHmmssZ>.txt` on Windows and `~/fraction-clock/` on Linux.
3. `shared/TangoScreen.ps1`: key `s` maps to a new `save` action. `Invoke-TangoScreenSession` takes an optional `-OnSave` scriptblock; when set, every footer gains `s save receipt` and pressing `s` shows `receipt saved: <path>` (or `receipt not saved -- (<reason>)`) under the footer. small, additive diff because commit 13 also edits this file.
4. `01-fraction-clock/fraction-clock.ps1`: dot-source `Receipt.ps1` and pass `-OnSave` to both interactive sessions (the live one resolves the SNTP report first, so the receipt never holds placeholder values).
5. tests: `shared/tests/HonestNow.Tests.ps1` (online and offline builder, injected SNTP result, injected clock, TangoLint on readings, no network) and `01-fraction-clock/tests/Receipt.Tests.ps1` (ASCII only, one instant, version, answer, chain, 7 stair rows, 25 ladder rows, name scrubbing, directory per OS, file write to a temporary folder under the test directory, `s` key in a scripted session). no edits to `shared/tests/TangoScreen.Tests.ps1` or `FractionClockV2.Tests.ps1` (both touched by commit 13).

## verification

run `run-tests.ps1` through the worktree's `tools/rec.ps1` on `winps-5.1` and `pwsh-7`, invoke `reviewer`, commit locally on `c14-receipt`, and do not push until commit 13 has landed and this branch is rebased, re-tested and re-reviewed.
