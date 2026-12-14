# since breakfast 0.1.0: what is done (2026-12-14)

note: for the demo. updated 2026-12-14 1:25 PM eastern, after a second review, with captures at replay 13:00. every room capture here is of the REPLAY house (a recorded low-energy house in Belgium, 2016, UCI dataset, CC BY 4.0), never this house; each one shows the REPLAY line. the home screen also has a LIVE block: this laptop's own chip sensors, read by the always-on service since 12:40 PM, under the same rules.

## the question

is the kitchen colder than it was at breakfast (08:15)? at replay 2016-01-12 13:00 the app answers `0.4 C warmer than at 08:10 +- 0.2 C` (at 11:30 it says `no change larger than +- 0.2 C`: a change counts only when it is larger than its bound as shown, and bounds are rounded up). the bound is measured from the same sensor's quiet night hours, so the sensor's fixed offset cancels. the source states no absolute accuracy, so absolute values are never shown with a bound.

## captures (this folder)

| file | what it shows |
|---|---|
| `since-breakfast-screen-home.png` | the one-glance answer: kitchen first, then every room, then this laptop's own chip sensors (whole kelvin, accuracy not documented, M, age) |
| `since-breakfast-screen-rooms.png` | each room: which two readings were compared, the change, how its bound was measured |
| `since-breakfast-screen-day.png` | the day so far, one dithered row per room, breakfast tick, range +- bound |
| `since-breakfast-screen-floor.png` | floor plan, a labelled schematic (the recorded house's layout is not published) |
| `since-breakfast-screen-know.png` | how we know: every source and where measurement stops |
| `since-breakfast-screen-heat.png` | the house as a heat machine: each room's cooling time constant from the windows where it really cooled (bathroom and parents room about 8 h, kitchen about 44 h); no room is ranked, because every room's spread overlaps another's |
| `since-breakfast-screen-ladder.png` | ladder of warmth, absolute zero to the Sun's core, the kitchen among them |
| `since-breakfast-screen-sensors.png` | sensors from anything: 7 plugins, what each measures, whether it runs here |
| `since-breakfast-screens-2016-01-12-1300.txt` | all 8 screens as plain text (`-Plain -Screen all`) |
| `since-breakfast-phone.png`, `.html` | the phone page (`-Serve`, port 8643) |
| `since-breakfast-fridge-2016-01-12.png`, `.html` | printed daily fridge chart, A4 |
| `since-breakfast-almanac-2016-01-12-to-18.png`, `.html` | printed weekly almanac, A4 |
| `since-breakfast-outbox-2016-01-12-to-18.txt` | a week of texts the rules would write (130), to a local file only; nothing is sent |

## how to run it

- double-click `02-since-breakfast/since-breakfast.cmd` (logo drop, then the screens; enter for more, ? why, q done)
- `pwsh 02-since-breakfast/since-breakfast.ps1 -Plain -Screen all -ReplayTime 11:30`
- `pwsh 02-since-breakfast/since-breakfast.ps1 -Json` (the model; the screens are views of it)
- `pwsh 02-since-breakfast/since-breakfast.ps1 -Serve` (phone page on the same Wi-Fi)
- `pwsh 02-since-breakfast/since-breakfast-service.ps1 -Once` (one service tick: HonestNow stamp, ledger, outbox)

## built today

26 commits (18 to 43 and this one), each with tests on Windows PowerShell 5.1 and PowerShell 7; full suite 70 runs, 0 failed. two independent reviews found 23 problems; all but the open items below are fixed. chapter 2 has about 9,700 lines of PowerShell (code and tests), plus the replay data (19,735 rows) and research notes.

## not done, and why

- real rooms: no sensor in the house yet (the optional kit is about 35 USD); the SHT45 and pvvx parsers are ready.
- live outside: needs a location typed once into `config.json`; none is assumed.
- Frank's real floor plan: the schematic stands in.
- side-by-side runs: need a reference with a stated bound (the SHT45).
- the Antigravity chat: it is a desktop IDE here, which computer control may only click, not type into.
