# the ladder: astronomical, calendar, and geologic sources

every outside-world constant and algorithm used in `shared/data/ladder-rungs.json` and `shared/Ladder.ps1` traces to a primary published source below.

## solar calculations (sunrise and sunset)

- **NOAA Global Monitoring Laboratory solar calculator** (https://gml.noaa.gov/grad/solcalc/calcdetails.html)
- uses Julian century `T` from J2000.0, geometric mean longitude `L0`, mean anomaly `M`, Earth orbit eccentricity `e`, Sun equation of center `C`, apparent longitude, corrected obliquity of the ecliptic, solar declination `delta`, equation of time, and sunrise/sunset hour angle for apparent zenith `90.833 deg` (`90 deg 50'` accounting for standard atmospheric refraction and solar semi-diameter).
- **stand-in place**: Kansas City (`39.0997 N, 94.5786 W`), explicitly labelled as a stand-in, accuracy stated as `+/- 2 min` for mid-latitudes (refraction varies with weather).

## lunar phases and solstices

- **Jean Meeus, *Astronomical Algorithms* (2nd edition, Willmann-Bell, 1998)**
  - **chapter 49 (phases of the moon)**: mean new moon `JDE0 = 2451550.09766 + 29.530588861 * k + 0.00015437 * T^2 - 0.000000150 * T^3 + 0.00000000073 * T^4`, corrected with solar anomaly `M`, lunar anomaly `M'`, argument of latitude `F`, ascending node `Omega`, 25 periodic New Moon terms, and 14 planetary arguments `A1..A14`. converts `JDE` (dynamical time / TT) to UTC via `TT - UTC` (`69.184 s` at 2026). accuracy better than `+/- 2 min`.
  - **chapter 27 (equinoxes and solstices)**: Tables 27.B (June and December solstice mean `JDE0` polynomials for years +1000 to +3000) and 27.C (24 periodic cosine terms + `DeltaLambda` correction). converts `JDE` (TT) to UTC via `TT - UTC`. accuracy better than `+/- 2 min`.

## calendar conventions

- **ISO 8601 week dates**: weeks start on Monday (`1`) and end on Sunday (`7`). week 1 of an ISO week-year is the week containing the first Thursday of that year (equivalently January 4).
- **Gregorian ordinal boundaries (no year 0)**: ordinal centuries and millennia begin in year `...1` (`2001-2100` for the 21st century; `2001-3000` for the 3rd millennium). decades are commonly counted both culturally (`2020s` = `2020-2029`) and strictly ordinally (`2021-2030`); `the ladder` shows the `2020s` as primary and the `2021-2030` ordinal count on a dim line beneath.

## geologic time scale (`S`)

- **b2k convention**: years before AD `2000.0`, so `years_in = start_b2k + (now_decimal_year - 2000.0)`.
- **Meghalayan age**: began `4250 b2k +/- 30 yr` (`U-Th` dating, `2 sigma`, Mawmluh Cave stalagmite GSSP, ratified 14 Jun 2018; Walker et al., *Episodes* 41(4), 2018).
- **Holocene epoch**: began `11700 b2k +/- 99 yr` (`NGRIP2` Greenland ice core GSSP, `2 sigma`; Walker et al., *Journal of Quaternary Science* 24(1), 2009).
- **Quaternary period**: began `2.58 Ma` (Monte San Nicola GSSP, Sicily; International Commission on Stratigraphy International Chronostratigraphic Chart v2024/12). the ICS chart lists no `+/-` uncertainty for this boundary, so `+/-` is reported as `--` with that reason.
- **Cenozoic era**: began `66.05 +/- 0.04 Ma` (ICS International Chronostratigraphic Chart).
- **Phanerozoic eon**: began `538.8 +/- 0.6 Ma` (ICS International Chronostratigraphic Chart).

## solar system, universe, and subatomic bounds (`S`)

- **solar system age (gigayear rung)**: `4567.3 +/- 0.16 Ma` (`U-Pb` dating of calcium-aluminium-rich inclusions in meteorites; Connelly et al., *Science* 338, 2012). places the present inside the 5th gigayear (`4.5673 Ga` = `56.73 %` through gigayear 5).
- **age of the universe**: `13.787 +/- 0.020 Ga` (Planck 2018 Collaboration VI, *Astronomy & Astrophysics* 641, A6, 2020, Table 2 `TT,TE,EE+lowE+lensing` under the Lambda-CDM standard model; explicitly labelled `read through the standard model`, with left edge `start . --`).
- **Z boson lifetime (all-of-time left bound)**: `tau_Z = hbar / Gamma_Z ~ 2.638 x 10^-25 s` (`0.264 ys`) from Particle Data Group (PDG 2024) total width `Gamma_Z = 2.4955 +/- 0.0023 GeV`. on the `1 ys` (`10^-24 s`) to universe log ruler, left of the Z boson lifetime is `--` and older than the universe is `--`.
