# time scales: UTC, TAI, TT, JD, ERA, TCB, and caesium cycles

reference note for `shared/TimeScales.ps1` and the `opinions taken off` screen in `01-fraction-clock/`. every external constant and relation used in the descent has a named primary source below.

## UTC to TAI (`leap-seconds.json`)

- International Atomic Time (`TAI`) is a continuous atomic time scale with no leap seconds, computed by the BIPM from about `450` atomic clocks in about `80` national laboratories.
- Coordinated Universal Time (`UTC`) ticks at the `TAI` rate (`1` SI second) and differs from `TAI` by an integer number of seconds: `TAI - UTC = 10 s` starting `1972-01-01T00:00:00Z`, stepping by `1 s` across `27` subsequent positive leap seconds through `2017-01-01T00:00:00Z`, where `TAI - UTC = 37 s`.
- **IERS Bulletin C 72** (issued `2026-07-06` by the International Earth Rotation and Reference Systems Service) announces no leap second at the end of December `2026`, keeping `TAI - UTC = 37 s` from `2017-01-01` until further notice. the corresponding IERS `leap-seconds.list` expiration date is `2027-06-28T00:00:00Z`.
- as recorded in `research/the-chain.md`, on `15 October 2026` the 28th CGPM adopted Resolution 5, increasing the maximum `|UTC - UT1|` bound from `0.9 s` to `3600 s` effective `20 May 2027`. while the table remains valid, `TAI - UTC` is marked `S` with the table's age since `issuedUtc`; once `utc > validUntilUtc`, the offline instrument cannot know whether a new leap second occurred and prints `--` with the expiry reason.
- **sources:** IERS Bulletin C (`https://hpiers.obspm.fr/iers/bul/bulc/bulletinc.dat`, `https://www.iers.org/IERS/EN/Publications/Bulletins/bulletins.html`); IERS `leap-seconds.list` (`https://hpiers.obspm.fr/iers/bul/bulc/ntp/leap-seconds.list`).

## Terrestrial Time (`TT`)

- Terrestrial Time (`TT`) is the geocentric coordinate time scale for Earth-surface ephemerides, defined by the International Astronomical Union (IAU 1976, 1991 Recommendation IV, and IAU 2000 Resolution B1.9) with a fixed offset from `TAI`:
  - `TT = TAI + 32.184 s` (exact by definition; `32.184 s` preserves continuity with Ephemeris Time when `TAI` began).
- **sources:** IAU 2000 Resolution B1.9 (*Re-definition of Terrestrial Time TT*), https://www.iau.org/static/resolutions/IAU2000_French.pdf ; IERS Conventions (2010), section 10.1 (*IERS Technical Note No. 36*), https://iers-conventions.obspm.fr/content/tn36.pdf

## Julian Date (`JD`) and `J2000.0`

- Julian Date (`JD`) counts continuous days and fractional days since noon `1 January 4713 BC` on the proleptic Julian calendar (`1 day = 86400 s`).
- the standard astronomical epoch `J2000.0` is defined at `JD 2451545.0` on the `TT` scale: `2000-01-01 12:00:00 TT`.
- on `2000-01-01`, `TAI - UTC = 32 s` and `TT - TAI = 32.184 s`, so `J2000.0` corresponds to `2000-01-01 11:58:55.816 UTC` (`64.184 s` before `2000-01-01 12:00:00 UTC`).
- **sources:** IAU SOFA (*Standards of Fundamental Astronomy*, `iauCal2jd` and `DJ00 = 2451545.0`), https://www.iausofa.org/ ; IERS Conventions (2010), section 1.2.

## Earth Rotation Angle (`ERA`)

- IAU 2000 Resolution B1.8 defines Earth Rotation Angle `theta(UT1)` relative to the Celestial Intermediate Origin (`CIO`) and Terrestrial Intermediate Origin (`TIO`) as a linear function of `UT1`:
  - `theta(UT1) = 2 * pi * (0.7790572732640 + 1.00273781191135448 * Tu)` radians, where `Tu = JD(UT1) - 2451545.0`.
  - turns of Earth rotation elapsed since `J2000.0` equal `1.00273781191135448 * Tu` (the nominal rate of Earth rotation in revolutions per `UT1` day).
- when `DUT1 = UT1 - UTC` is not fetched from IERS Bulletin A/B, approximating `UT1 = UTC` introduces an unknown offset bounded historically by the `UTC` leap-second rule `|DUT1| < 0.9 s` (about `1.04e-5` turns). `shared/TimeScales.ps1` states `UT1 = UTC` explicitly and adds `0.9 s` to the `±` bound before computing the uncertainty in turns.
- **sources:** IAU 2000 Resolution B1.8 (*Definition of the Celestial Ephemeris Origin and Earth Rotation Angle*), https://www.iau.org/static/resolutions/IAU2000_French.pdf ; IERS Conventions (2010), equation 5.15 (`https://iers-conventions.obspm.fr/content/tn36.pdf`).

## Barycentric Coordinate Time (`TCB`)

- `TCB` is the coordinate time scale centered at the Solar System barycenter. because Earth sits inside the Sun's gravitational potential well and moves along its orbit, a clock on Earth's geoid (`TT`) ticks slower than `TCB`.
- IAU 2006 Resolution B3 fixes the secular linear rate constant `L_B = 1.550519768e-8` (defining `TDB` from `TCB`) anchored at `T0 = 1977-01-01 00:00:32.184 TT` (`1977-01-01 00:00:00 TAI`, `JD 2443144.5003725`).
- neglecting sub-2-millisecond periodic relativistic terms (annual amplitude ~`1.7 ms`, smaller than typical SNTP `± 20 ms`), the secular linear relation gives:
  - `TCB - TT = (L_B / (1 - L_B)) * (TT - T0)` seconds.
- **sources:** IAU 2006 Resolution B3 (*Re-definition of Barycentric Dynamical Time, TDB*), https://www.iau.org/static/resolutions/IAU2006_Resol3.pdf ; IERS Conventions (2010), section 10.1.

## Caesium-133 cycles since `J2000.0`

- by the SI definition of the second (`26th CGPM`, 2018; effective `20 May 2019`), the ground-state hyperfine transition frequency of caesium-133 is exactly `9 192 631 770` Hz.
- the number of SI atomic seconds elapsed since `J2000.0` (`2000-01-01 12:00:00 TT`) equals `TT(now) - TT(J2000)` = `(UTC(now) - 2000-01-01T11:58:55.816Z) + (leap seconds added since J2000)`, where `5` leap seconds have been added between `J2000.0` (`TAI - UTC = 32 s`) and `2017-01-01` (`TAI - UTC = 37 s`).
- multiplying atomic seconds since `J2000.0` by `9 192 631 770` yields the total caesium oscillations elapsed since `J2000.0`, formatted at the precision supported by the reading's `±` uncertainty (`± uncertainty_sec * 9.192631770 x 10^9`).
- **sources:** BIPM, *The International System of Units (SI)*, 9th edition (2019), section 2.3.1, https://www.bipm.org/en/publications/si-brochure
