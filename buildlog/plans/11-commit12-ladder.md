# commit 12 plan: fraction clock v2, step 4 of 7 (the ladder)

full v2 plan: `01-fraction-clock/PLAN-v2.md`.

## changes

1. `research/ladder-rungs.md`: primary-source notes for NOAA solar calculations (90.833 deg zenith, Kansas City `39.0997 N 94.5786 W` stand-in, +/- 2 min), Jean Meeus *Astronomical Algorithms* (2nd ed.) chapter 49 (lunar phases, +/- 2 min) and chapter 27 (solstices, +/- 2 min), ISO 8601 week numbering, Gregorian ordinal decades/centuries/millennia (no year 0), ICS chronostratigraphic chart boundaries (Meghalayan `4250 b2k +/- 30 yr`, Holocene `11700 b2k +/- 99 yr`, Quaternary `2.58 Ma` with no +/- in ICS chart, Cenozoic `66.05 +/- 0.04 Ma`, Phanerozoic `538.8 +/- 0.6 Ma`), CAI meteorite Pb-Pb solar system age (`4567.3 +/- 0.16 Ma`), Planck 2018 Lambda-CDM universe age (`13.787 +/- 0.020 Ga`), and PDG 2024 Z boson lifetime (`~2.638 x 10^-25 s`).
2. `shared/data/ladder-rungs.json`: 7-bit ASCII source-backed data file for the 7 rock and cosmos rungs (`S` provenance, named sources, +/- bounds, `uncertaintyReason` for Quaternary) plus Kansas City stand-in coordinates and all-of-time bounds.
3. `shared/Ladder.ps1`: pure, offline ladder calculations for all 25 rungs (8 sub-second units derived from live +/-, the second, 9 calendar rungs counted from local midnight including NOAA sunrise/sunset, Meeus lunar age and next new moon, Meeus solstice, ISO week, 2020s + 2021-2030 decade, century, millennium, and 7 rock/cosmos rungs), handover tracking, and the 1 ys .. universe log ruler.
4. `shared/TangoScreen.ps1`: support `down`/`[` (shorter), `up`/`]` (longer), `a` (all of time), per-screen `subViews`, `onTransition` animation callback, `allowFix`, and clean no-op key handling.
5. `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/fraction-clock.ps1`: build the interactive ladder views (home showing only the second; `down`/`[` falling ~300 ms to shorter; `up`/`]` rising ~300 ms to longer; `a` all-of-time log ruler; `b` back; view-specific footers and `what you are looking at` lines), `-Plain` stacked labelled lists, `-Json` ladder object + `THE LADDER` section, and `-Screen ladder`.
6. `shared/tests/Ladder.Tests.ps1`, `shared/tests/TangoScreen.Tests.ps1`, and `01-fraction-clock/tests/FractionClockV2.Tests.ps1`: offline tests verifying all fixed-instant values at `2026-12-11 14:40:07.5 Central (20:40:07.5 UTC)`, dynamic short-rung counts, offline `--` degradation, navigation isolation, ~300 ms transition animation (skipped in `-Plain`/redirected), `-Plain`/`-Json` parity, and `TangoLint`.

## verification

run `run-tests.ps1` via `tools/rec.ps1` across `winps-5.1` and `pwsh-7`, run one live `01-fraction-clock/fraction-clock.ps1 -Plain -Screen ladder` check via `tools/rec.ps1`, invoke `reviewer`, and commit locally without pushing.
