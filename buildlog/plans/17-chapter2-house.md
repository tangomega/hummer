# chapter 2 plan: "is the kitchen colder than it was at breakfast?"

status: approved by Frank on 2026-12-14 ("Yes", one yes covering every step). breakfast is
08:15. name chosen: `since breakfast`.

prompt for chapter 2: "is the kitchen colder than it was at breakfast?" the answer reads like
`kitchen ..... 1.8 C colder than at 08:15 +/- 0.2 C`. the scope is the whole house: every room plus
outside, an always-on service (on the laptop now, on the Pi 5 later) that writes every reading to a
ledger stamped by chapter 1's clock (`shared/HonestNow.ps1`), the answer shown in five places (the
double-click app, a phone page, a printed daily fridge chart, a printed weekly almanac, and short
texts written to a local outbox), and three deep tools behind enter: the house as a heat machine,
a ladder of warmth, and a sensors page where any device can become a thermometer.

it reports temperatures only. it never says who was home, who cooked, or that a door opened. a
reader may see a morning in the chart; the tool does not claim one.

scale: chapter 1 was 17 commits and about 13,500 lines. chapter 2 is planned at about 30 commits
(18 to 47), with fixes as lettered commits, as in chapter 1.

## name

folder `02-since-breakfast/`, display name `since breakfast`. the first screen shows each room's
change since breakfast, so the name says what the first screen shows (naming rule).

## budget

Frank set $200 for hardware across the whole film. chapter 2 requires no purchase. it is built and
tested with what he owns (this laptop, his phone, the spare laptops, his Pi 5) and free public data.
an optional kit (about $35) is listed at the end.

## where the readings come from: a plugin per source

every source is one file in `02-since-breakfast/sources/`, with the same two functions:
`Get-<Name>SourceInfo` (what it is, what it measures, its stated or measured bound, where that bound
comes from) and `Read-<Name>Source` (returns readings). every reading has the same shape: `room`,
`sensor`, `quantity` (what is actually measured: `air`, `chip`, `battery`, `outside air`),
`celsius`, `uncertainty_c` (or `--` with reason), `stamp` from `HonestNow` with its own +/-,
`age_s`, `label` (`M` measured here, `C` computed here with inputs, `S` stated by someone else) and
`source`.

| source | label | now or later | what it gives honestly |
|---|---|---|---|
| replay | `S` | now | the UCI "appliances energy prediction" house (Candanedo, Feldheim, Deramaix 2017, CC BY 4.0): 8 rooms, outside north side, and the Chievres airport station, 2016-01-11 to 2016-05-27, 10-minute averages. labelled `REPLAY . a low-energy house in Belgium . not this house` on every surface. the source states no sensor accuracy, so absolute values print `--` with that reason; changes on one sensor carry a bound measured from the recording itself (below) |
| windows thermal zones | `M` | now, this laptop | `\Thermal Zone Information(*)\Temperature`, readable without admin, whole kelvin. it measures the laptop's insides, not the room. labelled `chip`, never `air` |
| linux sysfs | `M` | now (tested on fixtures), live on the Pi and spare laptops | `/sys/class/thermal`, `/sys/class/power_supply/*/temp`, `/sys/class/hwmon`. same rule: named for what it measures |
| weather.gov | `S` | now | nearest US National Weather Service station's latest observation, station named, its observation time as age. needs a latitude and longitude typed once; until then `-- (location not set)` |
| peer | `M` | now (loopback tests), live when a spare laptop runs the service | another laptop's readings over the house network, stamped here, aged by the round trip |
| fixtures | hand-written | tests only | labelled `hand-written` on line 1 |
| sht45 | `M` | parser now, live with the optional kit | I2C bytes, CRC-8, datasheet conversion |
| pvvx bluetooth | `M` | parser now, live with the optional kit | the pvvx firmware's advertisement format |

no source fills a gap. a sensor that has not answered prints `--` with the reason and the age of its
last real reading.

## bounds, exactly

- **absolute bound:** only what a source or datasheet states. otherwise `--`.
- **change bound on one sensor** (what the breakfast question needs): a sensor's fixed offset cancels
  in a difference, so the change is bounded by the sensor's short-term repeatability, not its
  accuracy. the repeatability is measured from the ledger: the spread of successive 10-minute
  differences during the quietest hours (3 standard deviations, the definition Sensirion uses for
  repeatability), labelled `C` with its inputs listed. a sensor with too few quiet readings prints
  `--`.
- **device-as-room bound:** a laptop chip is not the room. it becomes a room thermometer only after a
  side-by-side comparison with a stated-bound reference. the measured offset and spread are then its
  bound (`C`). with no reference, `-- (no reference to compare against)`.

## what "colder than at breakfast" means exactly

- breakfast is 08:15 local, stored in `02-since-breakfast/config.json`, changeable. no default if
  the file is missing: `-- (breakfast time not set)`.
- the breakfast reading is the ledger reading nearest 08:15 on the same day, within 10 minutes.
  otherwise `-- (no reading near 08:15)`. before 08:15 the comparison is with yesterday's breakfast,
  and says so.
- `colder` or `warmer` only when the change is larger than its bound. otherwise
  `no change larger than +/- 0.2 C`.

## the three deep tools

1. **the house as a heat machine.** when a room cools with no heat source, Newton's law of cooling
   says its excess over outside falls as exp(-t / tau). the tool finds quiet cooling windows in the
   ledger, fits tau by least squares on the log of the excess, and shows each room's time constant
   with its +/- from the fit, and a leakiness ranking. it says which windows were used and why
   others were rejected. it never says why a room cooled.
2. **a ladder of warmth,** like chapter 1's ladder of time: from absolute zero (exact by definition,
   the kelvin since 2019 via the fixed Boltzmann constant) up through the cosmic background,
   freezing water, the kitchen now, the hottest and coldest measured air on Earth, to the Sun's
   surface and core. each rung is `S` with its source and +/-, or exact by definition. the kitchen's
   reading sits on it as a live rung.
3. **sensors from anything.** a page that lists every source found on this machine and the network,
   what each one measures, its bound, and where the bound came from, plus a side-by-side comparison
   that turns a device into a room thermometer when a reference exists.

## commit sequence

| commit | step |
|---|---|
| 18 | folder, VERSION `0.1.0-dev`, rules file, AGENTS.md line, config with breakfast 08:15 |
| 19 | research notes: replay dataset, NWS API, Windows thermal zones, Linux sysfs, repeatability, Newton cooling, kelvin |
| 20 | replay data: trimmed CSV of the dataset (date, T1 to T9, T_out) with attribution, and its loader |
| 21 | reading shape and append-only daily ledger (`shared/Ledger.ps1`), stamped by `HonestNow` |
| 22 | source plugin registry, fixture source, replay source |
| 23 | breakfast comparison and change-bound maths (`Breakfast.ps1`, `Repeatability.ps1`) |
| 24 | double-click launcher (`.cmd`, `.sh`, `.desktop`), logo drop, version, home screen, `-Plain`, `-Json` |
| 25 | room page and how-we-know page behind enter |
| 26 | dithered day chart screen |
| 27 | windows thermal zone source: this laptop as a live test room |
| 28 | linux sysfs source: Pi and spare laptops |
| 29 | weather.gov source: live outside |
| 30 | side-by-side comparison: device-as-room bound |
| 31 | floor plan screen (replay rooms in a labelled schematic; Frank's real layout later) |
| 32 | the always-on service: polls every source, writes the ledger; systemd unit and Windows launcher |
| 33 | peer source: spare laptops over the house network |
| 34 | phone page for the house |
| 35 | heat machine maths: cooling windows and Newton fits |
| 36 | heat machine screen |
| 37 | ladder of warmth data (`data/warmth-rungs.json`) and research |
| 38 | ladder of warmth screen and deep pages |
| 39 | printed daily fridge chart (A4, SVG in HTML, print from a browser) |
| 40 | printed weekly almanac |
| 41 | text rules and local outbox |
| 42 | sht45 parser and source |
| 43 | pvvx bluetooth parser and source |
| 44 | sensors page |
| 45 | clarity pass |
| 46 | fact pass and snapshot |
| 47 | lessons for the tangoshell skill, sent to the coordinator as proposed edits (no skill file edited) |

each commit works and passes `run-tests.ps1` on `winps-5.1` and `pwsh-7` on its own.

## how it gets built

- the Antigravity chat in Chrome first (Gemini and Claude, one prompt at a time, Frank's account,
  never its settings or sign-in, stop on any Google warning). on 2026-12-14 Claude in Chrome was not
  connected on this laptop, so the build started in Claude Code here (Frank's stated fallback);
  Chrome is checked again between steps.
- in Claude Code: independent pieces (each source, the heat machine maths, the ladder data, the
  prints, the text rules) are written in parallel by subagents on their own files with their own
  tests; shared contracts, screens, review and every commit are done in the main session.
- every step: plan note in `steps.md`, commands through `tools/rec.ps1`, tests on both engines,
  reviewer pass, one commit, push to `main` when green.

## after Frank is home (optional)

with no purchase: install the service on the Pi 5, put a spare laptop in the kitchen, type a
location for live outside. with the optional kit (about $35: one SHT45 on the Pi for the kitchen at
$12.50 checked 2026-12-14, a long STEMMA QT cable about $2, four Xiaomi LYWSD03MMC thermometers on
pvvx firmware about $5 each, unverified): run them side by side for 24 hours, then place them.
a LYWSD03MMC whose hardware revision has an undocumented sensor (B1.4, SHTV3) prints `--` until that
side-by-side run measures it.

## open questions (not blocking)

1. who should receive texts, and how? until then they only go to the local outbox.
2. his latitude and longitude for live outside (rounded to 2 decimals, sent only to api.weather.gov).
3. his real rooms and layout for the floor plan.

## note on the tangoshell skill

the section "tools from a mundane prompt" lives in Frank's claude.ai copy of the skill (saved
2026-12-11), not in the copies on this laptop. this plan follows `.agents/rules/01-fraction-clock.md`.
step 47 sends chapter 2's lessons to the coordinator as proposed edits.

## as built (2026-12-14)

the plan above had 30 steps (18 to 47). the build packed them into 17 commits, each a working step
with tests on both engines. every planned step landed except the clarity pass as its own commit
(folded into 30 and 34) and the lessons (sent to the coordinator, no file edited).

| commit | what landed | planned steps it covers |
|---|---|---|
| 18 | folder, VERSION, rules file, AGENTS.md line, config with breakfast 08:15 | 18 |
| 19 | reading shape, source plugin contract | 21, 22 |
| 20 | windows thermal zones and linux sysfs sources | 27, 28 |
| 21 | weather.gov source | 29 |
| 22 | sht45 and pvvx parsers | 42, 43 |
| 23 | heat machine maths | 35 |
| 24 | ladder of warmth data | 37 |
| 25 | append-only ledger in `shared/` | 21 |
| 26 | replay house data and source | 20, 22 |
| 27 | breakfast answer and change bound, source registry | 23, 22 |
| 28 | text rules and local outbox | 41 |
| 29 | printed fridge chart and weekly almanac | 39, 40 |
| 30 | the app: 8 screens, logo drop, -Plain, -Json, launchers, phone page | 24, 25, 26, 31, 34, 36, 38, 44 |
| 31 | always-on service, systemd unit, Windows launcher | 32 |
| 32 | side-by-side comparison | 30 |
| 33 | peer machines | 33 |
| 34 | fact pass | 45, 46 |
| 35 | version 0.1.0, this table, handoff | 46 |