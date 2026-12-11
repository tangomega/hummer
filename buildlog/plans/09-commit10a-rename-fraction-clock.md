# commit 10a plan: rename chapter 1 from when to fraction clock

rename chapter one's app from `when` to `fraction clock` (no behavior change, except rounding rtt on the how-we-know screen to whole ms).

## changes

1. `git mv` `01-when/` to `01-fraction-clock/`, rename `when.ps1`, `when.cmd`, `when.sh`, `when.desktop`, `WhenScreens.ps1`, `tests/When.Tests.ps1`, `tests/WhenV2.Tests.ps1`, and `.agents/rules/01-when.md` to `fraction-clock.*`, `FractionClockScreens.ps1`, `FractionClock*.Tests.ps1`, and `01-fraction-clock.md` preserving git history.
2. update all references across `01-fraction-clock/`, `tools/install-shortcut.ps1`, `AGENTS.md`, `.agents/rules/01-fraction-clock.md`, `run-tests.ps1`, `shared/`, and `research/`, plus rename functions carrying `When` to `FractionClock`, update screen headers (`t> fraction clock 2.0.0-dev`), logo-drop caption (`tangoSHELL . fraction clock 2.0.0-dev`), window titles (`fraction clock`), and `-Json` `app` / `instrument` fields. leave `buildlog/` history and historical fixtures as they are.
3. add the all-chapters naming rule to `AGENTS.md` and `.agents/rules/01-fraction-clock.md`: an app is named for what its first screen shows, in plain literal objective words, lowercase with hyphens for files and spaces for display; no praise words or metaphors.
4. round rtt on the how-we-know screen to whole ms in `Build-FractionClockV2Data`.

## verification

run `run-tests.ps1` via `tools/rec.ps1` across `winps-5.1` and `pwsh-7`, run one live `01-fraction-clock/fraction-clock.ps1 -Plain` check and `-Offline -Json` check via `tools/rec.ps1`, grep outside `buildlog/` for stale `when` paths, run `reviewer`, and commit locally without pushing.
