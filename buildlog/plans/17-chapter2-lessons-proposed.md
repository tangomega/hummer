# chapter 2 lessons: proposed edits to the tangoshell skill

note: proposals only. no skill file was edited. each one names the section of `.agents/skills/tangoshell/SKILL.md` it would change, the text to add, and the moment in chapter 2 that taught it.

## 1. The four laws, L2 RESOLUTION: a change has its own bound

add after "Unknown is `--`, never zero. Bounded is `±n`.":

> - A change can be known when the absolute value is not. When two readings come from the same sensor, its fixed offset cancels, so the change takes the sensor's repeatability as its bound (measured, for example, from quiet hours) while the absolute value stays `--` with its reason. Say which of the two a number is.

taught by: the replay house states no accuracy, yet "0.2 °C warmer than at 08:10 ± 0.1 °C" is honest.

## 2. L2 RESOLUTION: round a bound up, never down

add:

> - Round a bound away from zero (0.103 shows as `± 0.11` or `± 0.2`, never `± 0.1`). A bound rounded down claims more than was measured.

taught by: the review found 0.1033 displayed as `± 0.1`, making a 0.14 change look like it sat inside its bound.

## 3. L1 TRUTH: names claim things too

add to "Real data only":

> - A label is a claim. Name a defined value as a definition (`zero on the celsius scale`, `the sun's surface, IAU nominal`), not as a physical event (`water freezing`). A range shows as a range; a midpoint used only for ordering is never printed.

taught by: the warmth ladder printed `273.15 K exact` beside `water freezing`.

## 4. L1 TRUTH: an order is a reading

add:

> - A ranking is a reading and needs a bound. Rank two items only when their spreads do not overlap; otherwise show them as tied, with the reason.

taught by: rooms with cooling times 7.7 h (1.8 to 23.3) and 8.1 h (3.0 to 27.0) were ranked 1 and 2.

## 5. L1 TRUTH: a fit needs the event it fits

add:

> - A fitted number (a time constant, a rate) is shown only when the data contains the event the model describes, checked by a rule larger than the noise. Otherwise `--` with the reason.

taught by: a room that never cooled was fitted a 7 h cooling time.

## 6. A new section, "Replay and recorded data"

> - Recorded data from somewhere else is allowed when every surface that shows it, every capture and every export carries one fixed line, such as `REPLAY . a low-energy house in Belgium . not this house`, and its times are kept as recorded, never shifted to now.
> - Data from another place never mixes with this place's readings in one list without its label.

taught by: three screens first lacked the REPLAY line because they showed no room numbers; a capture without the line could be taken for the real house.

## 7. Scripts: services and repeat runs

add:

> - A service that re-reads a window of history each tick must keep where it got to (last row read per sensor), or every alert in the window fires again.
> - A source that fails still writes a row: no value, the reason, and the time of the attempt. A failure must never stop the service.
> - Silence is judged per source against its own normal interval (a weather station reports hourly; a room sensor every minute).
> - `-Offline` means no network call at all, including peers on the house network.

taught by: the review found a repeating below-zero text, an hourly silence text, and a service crash on a failed weather call.

## 8. Scripts: provenance comes from config, never code

> - Who set a value (a breakfast time, a location) is read from where it was set. A person's name never appears in code.

## 9. Scripts: PowerShell traps met in chapter 2

> - A function that returns a one-element array unrolls it: call as `@(fn)`.
> - The comma binds tighter than arithmetic: `@(a, b, 0.5 * $x)` multiplies the whole array; write `@(a, b, (0.5 * $x))`.
> - `exit (fn)` with output inside `fn` breaks the exit code; return lines, print them, then `exit n`.
> - `Group-Object name` does not group hashtables; use `Group-Object { $_.name }`.
> - Captures for people must clear `NO_COLOR` in the capture process only.
