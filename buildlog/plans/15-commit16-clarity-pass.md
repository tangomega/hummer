# commit 16 plan: fraction clock v2, step 8 (clarity pass)

full v2 plan: `01-fraction-clock/PLAN-v2.md`. squash-merge the already-written clarity pass from `origin/claude/project-thread-y5niyc` (`fb83540`, tested on Linux `pwsh 7`, 14 runs, 0 failed) onto `main` (`fff2dd6`, commit 15), verify all 9 touched files, check verbose-coding and ASCII-only rules, run `run-tests.ps1` in both `winps-5.1` and `pwsh-7`, inspect the ladder and a deep page in a real 100-column window, get `reviewer` PASS, commit, and push `origin main`.

approval: the step was specified in full by the user in the request (squash merge, 9 exact files, verification, 100-column visual check, commit message, push), which is taken as the approval for this plan.

## changes (9 files)

1. `shared/Ladder.ps1`, `shared/data/ladder-rungs.json`, and `shared/tests/Ladder.Tests.ps1`: ladder uses full unit names (`yoctosecond` .. `millisecond`, rung column 12 wide), finer-than-your-+/- units show a dotted track and the count only in the `+/-` column, offline second is placed like the minute, rock rows drop `(--)`, handover is stated in words, sunrise/new moon/solstice name their UTC offset, Gregorian keepers are named, and all-of-time edge labels are in words.
2. `shared/TimeScales.ps1`: descent lines say `spin taken as UTC`, `IERS table N d old`, and `+24 s ahead of TT`.
3. `shared/TangoShell.ps1`: `Split-TangoWrapLines` gives wrapped continuation lines a hanging indent.
4. `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/tests/FractionClockV2.Tests.ps1`: banners say `SHORTER THAN A SECOND` and `LONGER THAN A SECOND`, home offline says `nothing to plot (<reason>)`, how-we-know shows `time source` and omits age on a value never read, and ladder layout matches the 12-wide rung column and dotted finer-than-+/- track.
5. `01-fraction-clock/Receipt.ps1` and `01-fraction-clock/tests/Receipt.Tests.ps1`: receipt wording updated to match the clarity pass.

## verification

check verbose-coding and 7-bit ASCII rules on all touched `.ps1` files, run `run-tests.ps1` through `tools/rec.ps1` on both `winps-5.1` and `pwsh-7`, inspect the ladder and a deep page in a real 100-column window, obtain `reviewer` PASS, commit on `main` as `Commit 16: fraction clock v2 step 8 - clarity pass`, and push `origin main`.
