# Fact pass for commit 15 (checked 2026-12-11 ~9:40 PM Central)

The 26 rung files were researched at one instant: 2026-12-11 14:40:07.5 Central
(20:40:07.5 UTC), when the laptop read 0.36 s slow +/- 0.02 s. Commit 15 makes every
screen honest at the moment it is shown.

## 1. Already fixed in the data (this branch)
- microsecond: headline_accent "07.5????? unsure" -> "which microsecond: --".
- geologic-age: BCE -> BC; 4 250 b2k is 2251 BC (no year 0), zoom edge 9701 BC;
  the stalagmite fact now reads its youngest dated layer, 3 654 +/- 20 yr BP
  (230Th, Climate of the Past 2018 preprint cp-2018-92; the authors note the top
  date may be affected by diagenesis, so "stopped growing" was dropped).
- eon: Wells 1963 "about 400 lines per yearly band" is an average with no +/-, now
  says so; the T. rex line uses published ranges (68-66 Ma, Stegosaurus 155-150 Ma).
- zeptosecond: 247 zs is the light-crossing time of H2's 0.74 A bond (0.74e-10 m / c
  = 247 zs, exact arithmetic); the Science 2020 paper (Grundmann et al., 370, 339)
  publishes no +/- for it. The line now says both.
- nanosecond: "the world's clocks agree to about 1 ns" -> "the best national clocks
  stay within a few ns of UTC (BIPM Circular T)".

## 2. Snapshot values the renderer must recompute live
Any of these in the data is the 2:40 PM snapshot. Replace with the live reading
(offset, +/-, instant) and recompute the derived figure, or show `--` with the reason:
- "0.36 s" (laptop offset): attosecond marker, day off_line (1 in 240 000 of a day),
  femtosecond marker, era off_line, nanosecond marker, gigayear off_line + label,
  month off_line (1 in 7 million), minute fact (5.4 arcsec, 167 m at the equator:
  15 arcsec of longitude per second of time, 463.8 m/s at the equator).
- "+/- 0.02 s" / "20 ms" / "2 x 10^n" counts in sublines and off_lines (milli, micro,
  nano, pico, femto, atto, zepto, yocto, second, year): use the live +/-.
- "20:40:07.5 utc" in millisecond and microsecond sublines; "now ~500 million ns into
  :07" in nanosecond; "about 4.6 billion caesium waves in" in second: use the live
  instant (caesium waves into this second = fraction x 9 192 631 770).
- hour fact "the Moon slid 0.49 deg this hour": computed for the 2 PM hour; recompute
  (Meeus) or drop.
- universe "fastest of the year about 14 dec": fine as a date, keep.

## 3. Rules to test
- no "BCE", " CE ", "Common Era", "unsure", "?" in any rendered screen;
- every number on screen has a unit, a label (M/C/S) and a +/- or `--` with a reason;
- every line <= 100 columns.

## 4. Found by the cold read of commit 12 (review/clarity-cold-read-c12.md)
- descent screen: "leap seconds (37 so far)" is wrong. 27 leap seconds have been added
  since 1972; TAI-UTC is 37 s because it started at 10 s. Fix: "- leap seconds (27 so far,
  TAI-UTC = 37 s)".
- shared/data/ladder-rungs.json eon: Phanerozoic base is 538.8 +/- 0.2 Ma on the ICS chart
  (not +/- 0.6). Fixed in eon.json here; fix ladder-rungs.json in the code.
- shared/data/ladder-rungs.json era: 66.05 +/- 0.04 Ma is NOT the ICS chart (the chart gives
  66.0 with no +/-). Source it to Sprain et al. 2019, Science 363:866: 66.052 +/- 0.043 Ma
  (Ar-Ar, full uncertainty), label S.
- descent screen: the caesium count is TT/TAI seconds x 9 192 631 770, not derived from TCB;
  place or word it so it does not read as following from the TCB line.
- offline "how we know" must not name UTC(NIST) as the next hop when no server answered.
