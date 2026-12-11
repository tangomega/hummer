# commit 11 plan: fraction clock v2, step 3 of 7 (descent maths and opinions taken off)

full v2 plan: `01-fraction-clock/PLAN-v2.md`.

## changes

1. `research/time-scales.md`: primary-source notes for IERS Bulletin C 72 (`TAI - UTC = 37 s` since `2017-01-01`, `validUntilUtc` `2027-06-28`), `TT = TAI + 32.184 s` (IAU), `J2000.0` (`JD 2451545.0` = `2000-01-01 12:00:00 TT`), IAU 2000 Earth Rotation Angle (`ERA`), IAU 2006 Resolution B3 `TCB - TT` (`L_B = 1.550519768e-8`, `T0 = 1977-01-01 00:00:32.184 TAI`), and the SI caesium-133 frequency (`9 192 631 770 Hz`).
2. `shared/data/leap-seconds.json`: 28 official IERS `TAI - UTC` steps (`1972-01-01` through `2017-01-01`) with `source`, `issuedUtc`, and `validUntilUtc` from IERS Bulletin C 72.
3. `shared/TimeScales.ps1`: pure, offline time-scale conversion functions (`Get-TimeScaleLeapTable`, `ConvertFrom-UtcToTai`, `ConvertFrom-TaiToTt`, `ConvertTo-JulianDate`, `ConvertTo-J2000Day`, `ConvertTo-EraTurns`, `ConvertFrom-TtToTcb`, `ConvertTo-CaesiumCount`, `Build-TimeScaleDescent`) carrying `M`/`C`/`S` labels, table age, explicit `UT1 = UTC` (`|DUT1| < 0.9 s` added to `+/-`), expired-table `--` degradation, and uncertainty propagation with no invented digits.
4. `01-fraction-clock/FractionClockScreens.ps1` and `01-fraction-clock/fraction-clock.ps1`: add the `opinions taken off` stair screen (`wall`, `world`, `day count`, `atoms`, `astronomers`, `sun-free`, `caesium` with dim purple `- opinion` lines and right-aligned `M`/`C`/`S`), add `enter opinions taken off` to `how we know`, add a stub `the ladder` screen for `enter`, expose `-Screen descent`, include all three screens in default `-Plain` and `descent` data in `-Json`.
5. `shared/tests/TimeScales.Tests.ps1` and `01-fraction-clock/tests/FractionClockV2.Tests.ps1`: offline tests against published constants (`J2000`, `TAI-UTC`, `TT-TAI`, `TCB-TT`, fixed instant `2026-12-11T20:40:07.5Z` JD/ERA/caesium), expired leap-second table handling, `-Plain`/`-Json` parity, navigation, and `TangoLint` compliance.
6. `.agents/rules/shared.md` and verbose coding pass: add Frank's standing verbose-coding rule (script/function opening comment blocks with purpose/inputs/outputs/units, WHY + source comments on non-obvious lines, descriptive variable names with no 1-2 letter locals outside loop counters, clear multi-line blocks, ASCII-only comments) and apply it across all Commit 11 `.ps1` files without changing behaviour.

## verification

run `run-tests.ps1` via `tools/rec.ps1` across `winps-5.1` and `pwsh-7`, capture one live `01-fraction-clock/fraction-clock.ps1 -Plain` run showing all three screens via `tools/rec.ps1`, run `reviewer`, and commit locally without pushing.
