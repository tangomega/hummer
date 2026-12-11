# 01-fraction-clock v2 plan: "fraction clock" as an app

context: the tool works, but it should feel like an app you double-click: calm instead of cluttered, and much deeper. the new idea is a "ladder of now" from the second up to the universe. we rebuild 01-fraction-clock in 7 small commits, one working step each.

## the 7 steps

1. **launcher** (commit 9). `fraction-clock.cmd` opens its own console window titled "fraction clock", 100x34, runs `fraction-clock.ps1`, shows "press any key to close", passes the exit code through. `tools/install-shortcut.ps1` makes a desktop shortcut on request. `fraction-clock.sh` and `fraction-clock.desktop` for the Raspberry Pi. `fraction-clock.ps1` logic unchanged.
2. **screen engine and home.** the answer with a ruler, plus a how-we-know page. paced one line at a time. keys: enter, b, q, ?, arrows. fixed 100 columns. `-Plain` and `-Json` projections.
3. **descent maths** in `shared/TimeScales.ps1`. UTC to TAI (leap table, S), TT, JD, J2000 day, UT1 from cached IERS DUT1 (S with age, `--` if stale), TCB (IAU 2006 B3), caesium count. tests against published values. shown as a stair with one "- opinion removed" line between readings.
4. **climb.** one row per rung, second to universe, short to long. columns: keeper, a bar of where now sits, "laptop off by" (shrinks as rungs grow). a handover line where the rocks' uncertainty becomes bigger than the laptop's. open-ended dotted bars above it. Moon via Meeus, seasons via Meeus, sunrise via NOAA with a location typed once, else `--`. geologic and cosmic rungs come from a data file (S, source, +/-).
5. **deep page per rung** from `data/rungs/*.json`: a "what you are looking at" line, a ruler with numbered ticks and a key, an optional zoom ruler, an off-line, 3 facts, a why-line.
6. **receipt** and `shared/HonestNow.ps1` for chapter 2.
7. **fact pass** and a new snapshot.

## rules for every step

see the "app v2" section in `.agents/rules/01-fraction-clock.md`. M/C/S labels and the +/- rules do not change.
