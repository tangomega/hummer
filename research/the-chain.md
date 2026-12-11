# the chain: quartz, stratum 1, and the SI second

short reference for the physical chain below `01-when/`: from the oscillator inside the laptop to the definition of the second.

## the local quartz crystal (`32 768 Hz`)

- motherboard real-time clocks (RTC / CMOS clocks) and wristwatches keep time while powered down using a tuning-fork quartz crystal cut to resonate at `32 768 Hz` (`32.768 kHz`).
- `32 768 = 2^15`. passing that oscillation through a 15-stage binary ripple counter divides the frequency by 2 fifteen times, yielding exactly `1 Hz` (one pulse per second) with minimal digital logic and microamp power draw.
- `32 768 Hz` sits above the nominal human hearing upper bound (~`20 kHz`), so the vibrating crystal is inaudible.
- uncompensated room-temperature quartz crystals typically drift on the order of `±20 ppm` (about `±1.7 seconds per day`), varying with temperature and aging. that drift is why a laptop running on `Local CMOS Clock` without NTP gradually walks away from UTC.
- **sources:** NIST Time and Frequency Division, *Time and Frequency Division* (quartz oscillators and timekeeping), https://www.nist.gov/pml/time-and-frequency-division ; IEEE Std 1139 / standard `2^15 Hz` (`32.768 kHz`) watch-crystal frequency standard.

## what stratum 1 locks to

a stratum 1 NTP server sits directly attached to a physical primary reference clock rather than another NTP server over the network. common reference classes (matching RFC 5905 stratum 1 `RefID` codes):

- **GNSS / GPS (`GPS`, `GAL`, `GLO`, `GNSS`):** receivers lock to navigation satellites carrying onboard rubidium and caesium atomic clocks steered by ground control segments to UTC (for GPS, steered to `UTC(USNO)` within nanoseconds, after correcting for special and general relativity). receivers commonly emit a 1 pulse-per-second (`PPS`) hardware signal alongside time-of-day messages.
- **radio time broadcasts (`WWVB`, `DCF`, `MSF`, `JJY`, `CHU`):** low- and high-frequency terrestrial radio transmitters run by national metrology institutes (for example NIST `WWVB` at `60 kHz` in Fort Collins, Colorado; PTB `DCF77` at `77.5 kHz` in Mainflingen, Germany; NPL `MSF` at `60 kHz` in Anthorn, UK).
- **local atomic standards (`ATOM`, `PPS`, `CESM`, `RUBI`, `HBG`):** caesium beam/fountain clocks, rubidium oscillators, or hydrogen masers installed directly at national labs, observatories, or data centers, often paired with a `1 PPS` interface for sub-microsecond edge discipline.
- **sources:** IETF RFC 5905, section 7.3 (*Reference Identifier*), https://www.rfc-editor.org/rfc/rfc5905 ; NIST Time and Frequency Division, *Radio Station WWVB*, https://www.nist.gov/pml/time-and-frequency-division/time-distribution/radio-station-wwvb ; PTB, *DCF77*, https://www.ptb.de/cms/en/ptb/fachabteilungen/abt4/fb-44/ag-442/dissemination-of-legal-time/dcf77.html

## the SI second (caesium-133)

- the SI unit of time, the second (symbol `s`), is defined by fixing the numerical value of the unperturbed ground-state hyperfine transition frequency of the caesium-133 atom, $\Delta\nu_{\text{Cs}}$, to be exactly `9 192 631 770` Hz (where `1 Hz = 1 s^-1`).
- equivalently, one second is the duration of `9 192 631 770` periods of the radiation corresponding to the transition between the two hyperfine levels of the unperturbed ground state of the caesium-133 atom.
- this definition was adopted by the 13th CGPM in 1967 and restated in terms of the fixed defining constant $\Delta\nu_{\text{Cs}}$ by the 26th CGPM in 2018 (effective 20 May 2019).
- International Atomic Time (`TAI`) is a weighted average computed by the BIPM from hundreds of atomic clocks worldwide; Coordinated Universal Time (`UTC`) runs at the `TAI` rate and stays within `0.9 s` of Earth's rotation (`UT1`) via integer leap seconds.
- **sources:** BIPM, *The International System of Units (SI)* (SI Brochure, 9th edition, 2019, section 2.3.1 — definition of the second), https://www.bipm.org/en/publications/si-brochure ; BIPM, *SI base units — second*, https://www.bipm.org/en/measurement-units/si-base-units ; BIPM, *Time (TAI and UTC)*, https://www.bipm.org/en/time-metrology
