# UCI appliances energy prediction dataset (the replay house)

Notes for `02-since-breakfast/sources/ReplaySource.ps1` and `02-since-breakfast/data/replay/uci-appliances-energy-2016.csv`. Checked 2026-12-14.

## the dataset

Source: https://archive.ics.uci.edu/dataset/374/appliances+energy+prediction

- License: Creative Commons Attribution 4.0 International (CC BY 4.0). DOI 10.24432/C5VC8G.
- 19,735 instances, at 10-minute intervals. The page gives no calendar dates, only "about 4.5 months".
- Variables used here, as the page lists them (temperature in degrees C):
  `T1` kitchen, `T2` living room, `T3` laundry room, `T4` office, `T5` bathroom, `T6` outside (north side),
  `T7` ironing room, `T8` teenager room 2, `T9` parents room, and the outside temperature from the Chievres
  weather station. The page names that last column `To`; the data file's own header calls it `T_out`, and this repo
  keeps `T_out`.
- Collection, per the page: temperature and humidity came from a ZigBee wireless sensor network, each node sending
  "around 3.3 min", averaged over 10-minute periods. Outside weather came from Chievres Airport, Belgium, via rp5.ru
  (Reliable Prognosis); the hourly data was "then interpolated" and merged by date and time.
- The page also lists humidity, pressure, wind, visibility, dew point, energy use of appliances and lights, and two
  random variables. This repo does not use them.

## the paper

Candanedo, L. M., Feldheim, V., Deramaix, D. (2017). Data driven prediction models of energy use of appliances in a
low-energy house. Energy and Buildings 140, 81-97. DOI 10.1016/j.enbuild.2017.01.083.

Cited from the dataset's own page as its source paper; the paper itself was not re-read for this note.

## what is not stated

The dataset page states none of these, so the repo shows none of them:

- sensor model
- sensor accuracy (so every absolute replay reading has no bound: `--`, "accuracy not stated by source")
- time zone (timestamps are shown as recorded local time, never converted to UTC)
- the town of the house (only the weather station's location, Chievres Airport, Belgium)

Rows are 10-minute averages, so a replay value is not one instant's reading.

## span of the file

Counted from the repo's file with `ReadAllLines`, not from the page:

- first row `2016-01-11 17:00:00`, last row `2016-05-27 18:00:00`
- 19,735 data rows (19,736 lines with the header), matching the instance count on the page
- `ReplaySource.Tests.ps1` checks the header, the row count and both end timestamps.

## how the repo trims it

- Columns kept: `date`, `T1` to `T9`, `T_out`. All other columns are dropped.
- Values are rounded to 4 decimals with awk `printf %.4f` from the original 15 to 17 significant digit floats.
- Nothing else is changed: no rows dropped or reordered, no timestamps shifted, no gaps filled.
- Test fixtures `02-since-breakfast/tests/fixtures/replay-slice*.csv` are verbatim rows of that trimmed file; the
  `-gap` file has one deliberately blanked cell (see the README beside them).
