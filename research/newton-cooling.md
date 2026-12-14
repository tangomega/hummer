# newton's law of cooling and the straight-line fit

what the heat machine (`02-since-breakfast/HeatMachine.ps1`) relies on, with where each claim comes from. checked 2026-12-14.

## the cooling model

- claim: a body (here, a room's air treated as one lump) at uniform temperature, losing heat to surroundings at a steady temperature, approaches them exponentially: (T - T_out) / (T_start - T_out) = exp(-t / tau), with tau = rho * V * c / (h * A) (a heat capacity divided by a heat-loss conductance).
- source: MIT, "Thermodynamics and Propulsion" notes (Unified Engineering, 16.unified), section 18.3 "Transient Heat Transfer (Convective Cooling or Heating)": https://web.mit.edu/16.unified/www/FALL/thermodynamics/notes/node129.html . it assumes "a spatially uniform temperature that is a function of time only" and gives the solution (T - T_inf) / (T_i - T_inf) = exp(-h A t / (rho V c)).
- a second, plainly electrical-analogy statement of the same first-order model: MIT OpenCourseWare 2.14 (Spring 2014), Lab 2 "TherEx": https://ocw.mit.edu/courses/2-14-analysis-and-design-of-feedback-control-systems-spring-2014/30a17ce0aae8cec86c78646604865cd0_MIT2_14S14_Lab_2-TherEx.pdf (a cooling bulb modelled as thermal resistance and capacitance, time constant about 180 s there).
- validity: the lumped model is a standard approximation when the Biot number is small (commonly below 0.1); a house is not a solid body, so this tool uses the model as a description of how fast excess temperature fell, not as a proof the room is lumped. not checked against a primary heat-transfer textbook here; Incropera and DeWitt's "Fundamentals of Heat and Mass Transfer" (lumped capacitance method chapter) is the usual one and should be read before any stronger claim is made.

## the straight-line fit

- ln(excess) = a - t / tau is fitted by ordinary least squares, time in hours.
- source for least squares itself: NIST/SEMATECH e-Handbook of Statistical Methods, 4.4.3.1 "Least Squares": https://www.itl.nist.gov/div898/handbook/pmd/section4/pmd431.htm .
- slope standard error: se(slope) = sqrt( s^2 / Sxx ), where s^2 = SSres / (n - 2) and Sxx = sum (x - xbar)^2. this is the standard simple-linear-regression result found in any regression textbook.
- not confirmed from a NIST page: the e-Handbook pages read for this note (4.4.3.1 Least Squares, 4.4.3.2 Weighted Least Squares, 1.4.2.6.3 Quantitative Output and Interpretation, 2.3.6.7.2 linear calibration with check standards) show or name the slope's standard error ("Stan. Error", residual standard deviation with n - 2 degrees of freedom, Dataplot `LINEAR SLOPE SD`: https://itl.nist.gov/div898/software/dataplot/refman2/auxillar/lineslsd.htm) but none printed the closed form. the form above should be checked against a textbook (for example Draper and Smith, "Applied Regression Analysis", or the e-Handbook section on simple linear regression) before it is relied on in print.
- propagation to tau: tau = -1 / slope, so d tau = tau^2 * d slope (first-order). the tool reports 2 * tau^2 * se(slope).

## what the fit does not claim

the bound is a 2-sigma (about 95 percent for normal scatter) statistical bound of the straight-line fit to one window's readings only. it does not include sensor bias or drift, a changing outside temperature the single-lump model does not capture, or whether a room obeys the model at all, and the tool says nothing about why a room cooled (it reports temperatures only). the per-room spread (min..max across windows) is a range of observed windows, not a bound.
