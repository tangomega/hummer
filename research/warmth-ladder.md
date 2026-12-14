# the ladder of warmth: sources

every rung in `02-since-breakfast/data/warmth-rungs.json` traces to a source below. quotes are under 15 words; "(no quote)" means the value was read from a table or page and no short sentence is copied. checked 2026-12-14. ITS-90 values are on the 1990 scale. a rung with no stated uncertainty is shown with `--` and the reason, never a guess.

## absolute zero (0 K, exact)

- source: BIPM, SI Brochure 9th edition (2019), definition of the kelvin. https://www.bipm.org/en/si-base-units/kelvin
- the kelvin is defined by fixing the Boltzmann constant at 1.380649e-23 J/K, so 0 K is the zero of the scale by definition.
- quote: (no quote)

## coldest reached in a lab (below 500 pK, 2003)

- source: Leanhardt et al., "Cooling Bose-Einstein Condensates Below 500 Picokelvin", Science 301, 1513 (2003). https://doi.org/10.1126/science.1088876 ; press note https://news.mit.edu/2003/cooling-0917
- quote: "The new record set by the MIT group is 500 picokelvin" (MIT News)
- the paper title gives an upper bound; a lowest measured 450 pK appears only in press reports (Physics World), so the rung carries 500 pK with no stated uncertainty. it is a kinetic temperature of trapped sodium atoms. colder claims in later work exist and were not verified, so they are not used. the abstract text itself could not be fetched.

## cosmic microwave background (2.72548 +/- 0.00057 K)

- source: Fixsen 2009, "The Temperature of the Cosmic Microwave Background", ApJ 707, 916. https://arxiv.org/abs/0911.1955
- quote: "2.72548 +/- 0.00057 K" (abstract, combined estimate)

## liquid nitrogen boiling (77.355 K, 1 atm)

- source: NIST Temperature Scale Database SRD 60, entry from Span et al. 2000. https://its90.nist.gov/FixedpointByRef/2000SPA
- T90 = 77.3550 K, u = 0.0008 K (the page's column units are ambiguous: it also prints the number under mK; 0.0008 K = 0.8 mK is used). the NIST WebBook lists 77.34 K from other sources, within 0.02 K.
- quote: (no quote)

## coldest measured air on earth (-89.2 C = 183.95 K)

- source: WMO World Archive of Weather and Climate Extremes, lowest temperature. https://wmo.int/asu-map?map=Temp_020
- Vostok station, Antarctica, 21 July 1983; formal WMO review in 2011. some sources print -89.4 C, which the page attributes to a unit-rounding error; the station logbook shows -89.2 C. no uncertainty is stated.
- quote: (no quote; the page's own wording was summarised, not copied)

## zero on the celsius scale (273.15 K, defined)

- shown on screen as "zero on the celsius scale", not "water freezing": the value is the definition of the celsius zero, and water at 1 atm is not claimed to freeze at exactly this temperature.

- source: BIPM SI Brochure 9th edition (2019), appendix 2, mise en pratique for the kelvin. https://www.bipm.org/utils/en/pdf/si-mep/SI-App2-kelvin.pdf
- the celsius scale is defined by t = T - 273.15 K, so 0 C = 273.15 K exactly (this rung is that definition, not a measured freezing of a sample).
- after the 2019 redefinition the triple point of water stays at 273.16 K but is no longer exact: u(T_TPW) = 0.1 mK, carried over from the old 3.7e-7 relative uncertainty of k. reproducibility of a triple point cell is better than 50 uK. NIST SRD 60 still lists the triple point as 273.16 K with u = 0, which is the pre-2019 convention.
- quote: (no quote; statements paraphrased from a search summary of the appendix, the PDF itself returned an error on direct fetch)

## a kitchen (live)

- no outside source. value from this house's sensor; measured here (`M`) with that sensor's own uncertainty and age, or `--`.

## human body (35.73 to 37.41 C, oral, 95 percent range)

- source: Geneva, Cuzzo, Fazili, Javaid, "Normal Body Temperature: A Systematic Review", Open Forum Infect Dis 6(4), ofz032 (2019). https://pmc.ncbi.nlm.nih.gov/articles/PMC6456186
- oral mean 36.57 C (SD 0.42, table 3); 95 percent range (mean +/- 2 SD) 35.73 to 37.41 C. this is a reference range, not a measurement uncertainty. converted: 36.57 C = 309.72 K, range 308.88 to 310.56 K.
- quote: (no quote)

## hottest measured air on earth (56.7 C = 329.85 K)

- source: WMO World Archive of Weather and Climate Extremes, highest temperature. https://wmo.int/asu-map?map=Temp_001
- Furnace Creek (Greenland Ranch), Death Valley, California, 10 July 1913; WMO review 2010-2012 and the WMO stands by the record. disputes: the page says the reading "may be the result of a sandstorm", and others (a historian at Weather Underground) call it doubtful. the earlier 58 C record from El Azizia, Libya (1922) was rejected by the WMO archive. no uncertainty is stated.
- quote: "may be the result of a sandstorm" (WMO page)

## water boiling (373.124 +/- 0.001 K, 1 atm)

- source: NIST SRD 60, ITS-90 terminology page. https://its90.nist.gov/TerminologyFPoint ; ITS-90 itself: Preston-Thomas, Metrologia 27, 3-10 (1990).
- quote: "the boiling point of water at 373.124(1) K"
- NIST's fixed-point table also lists 373.1243 K with 0.0035 K (Wagner and Pruss 2002); the 0.001 K figure matches the (1) in the quote and is used. the page gives no primary reference for the 373.124 value.

## venus surface (737 K mean)

- source: NASA NSSDC Venus Fact Sheet, updated 2024-01-11. https://nssdc.gsfc.nasa.gov/planetary/factsheet/venusfact.html
- quote: "Average temperature: 737 K (464 C)"
- no uncertainty stated; surface pressure 92 bar.

## the sun's surface, IAU nominal (5772 K, defined)

- source: IAU 2015 General Assembly Resolution B3. https://www.iau.org/common/Uploaded%20files/IAUGA2015-Resolution-B3-recommended-nominal-conversion.pdf (text mirror: https://www.pas.rochester.edu/~emamajek/IAU/IAUres_B3.pdf); Prsa et al. 2016, AJ 152, 41. https://arxiv.org/abs/1605.09788
- 5772 K is a nominal effective temperature, a conversion value fixed by the resolution (derived from nominal luminosity and radius), so it is exact by resolution and is not a measurement of the Sun.
- quote: (no quote)

## the sun's corona (about 1 to 2 MK)

- source: Del Zanna and Mason, "Solar UV and X-ray spectral diagnostics", Living Reviews in Solar Physics 15, 5 (2018). https://link.springer.com/article/10.1007/s41116-018-0015-3 (arXiv 1809.01618)
- lines of highly ionised atoms (Fe XIV 5303 A, Fe X 6374 A) form around 1-2 MK. measured by spectroscopy. the full text was not read, only the review's stated range; `value_k` 1.5 MK is the midpoint used only for ordering.
- quote: (no quote)

## the sun's core (15.67 MK, modelled, not measured)

- source: Bahcall, Serenelli and Basu, "10,000 Standard Solar Models: a Monte Carlo Simulation", ApJS 165, 400 (2006), table 7. https://arxiv.org/abs/astro-ph/0511337 ; model update: ApJ 621, L85 (2005), https://arxiv.org/abs/astro-ph/0412440
- T_c = 15.67 MK for the GS98 composition and 15.48 MK for AGS05. the table gives no uncertainty; the two values show the spread from composition. journal and volume are from memory of the arXiv listing and the search result, not read from the paper.
- quote: (no quote)

## dropped

- tungsten melting point (3695 K): the value appears on Wikipedia and WebElements, but no primary source with a stated uncertainty could be read. NIST SRD 60 cites Hiernaut et al. 1986 (High Temp High Press 18, 627) for it, though the table cells did not load. dropped until the paper is read.
