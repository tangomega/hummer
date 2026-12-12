# commit 15 plan: fraction clock v2, step 7 of 7 (fact pass)

full v2 plan: `01-fraction-clock/PLAN-v2.md`. squash-merge the already-written fact pass from `origin/claude/project-thread-y5niyc` (`ec3e77c`, tested on Linux `pwsh 7`, 14 runs, 0 failed) onto `main` (`217fc11`, commit 14), verify all 13 touched files, check verbose-coding and ASCII-only rules, run `run-tests.ps1` in both `winps-5.1` and `pwsh-7`, get `reviewer` PASS, commit, and push `origin main`.

approval: the step was specified in full by the user in the request (squash merge, 13 exact files, verification, commit message, push), which is taken as the approval for this plan.

## changes (13 files)

1. `shared/TimeScales.ps1` and `shared/tests/TimeScales.Tests.ps1`: leap seconds count is `27` (`TAI-UTC` `37 s` minus the `10 s` offset UTC started with on `1972-01-01`); caesium line states `(TAI s since J2000 x 9 192 631 770)` and opinion line clarifies returning to TAI.
2. `shared/data/ladder-rungs.json`, `01-fraction-clock/data/rungs/era.json`, `01-fraction-clock/data/rungs/eon.json`, and `shared/tests/Ladder.Tests.ps1`: Cenozoic boundary updated to `66.052 +/- 0.043 Ma` credited to Sprain et al. 2019 (`Science 363:866-870`) with `eon.json` label `66.05+/-0.04`; Phanerozoic Cambrian base uncertainty updated to `+/- 0.2 Ma` (ICS chart v2024/12).
3. `shared/Ladder.ps1`: Z boson left-bound reason carries its `+/-` (`(2.638 +/- 0.002) x 10^-25 s, hbar/width`, PDG 2024).
4. `01-fraction-clock/DeepPages.ps1` and `01-fraction-clock/tests/DeepPages.Tests.ps1`: century page reads `descent.j2000Day.j2000Day` instead of `descent.tt.j2000Day` so `T` no longer prints `~0.0000`; dated sky facts (11 dec 2026 Moon apogee/perigee and full moon, Jupiter 40.5 min, Earth 30.26 km/s, winter 2026-27) are replaced with timeless ranges or shown only when still true; snapshot-leak regression test across all 26 rungs.
5. `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/tests/FractionClockV2.Tests.ps1`: offline how-we-know names `a lab's UTC(k)` (`bipm:utc-k`) instead of `UTC(NIST)`, and stratum-1 with blank refid prints `stratum 1 (refid not given)`; updated descent assertions.
6. `01-fraction-clock/Receipt.ps1` and `01-fraction-clock/tests/Receipt.Tests.ps1`: receipt directory uses `[System.IO.Path]::Combine` so Windows path overrides pass on Linux `pwsh`.

## verification

check verbose-coding and 7-bit ASCII rules on all touched `.ps1` files, run `run-tests.ps1` through `tools/rec.ps1` on both `winps-5.1` and `pwsh-7`, obtain `reviewer` PASS, commit on `main` as `Commit 15: fraction clock v2 step 7 - fact pass`, and push `origin main`.
