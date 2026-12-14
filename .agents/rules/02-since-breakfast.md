---
trigger: glob
globs: "02-since-breakfast/**"
description: "Rules for 02-since-breakfast/ house temperature ledger, source plugins, replay house, and screens."
---

# `02-since-breakfast/` Rules

- chapter 1's "app v2" rules apply unchanged: 7-bit ASCII sources, 100-column screens, one line at a time, a "what you are looking at" line on every screen, one VERSION file, a skippable logo drop never shown in plain or data output, and the launcher only starts the script.
- name every reading for what it measures (`air`, `chip`, `battery`, `outside air`). a laptop chip temperature is never shown as room air.
- absolute bounds come only from a source or datasheet that states them; otherwise `--` with the reason. a change on one sensor may carry the repeatability measured from the ledger (`C`, 3 standard deviations of successive differences in quiet hours, floored at the sensor's resolution), and the difference is not widened a second time.
- whole-unit sources (Windows thermal zones report whole kelvin) are shown in whole units; the unit step is a floor on any bound, never the bound itself.
- replay rows keep the recording's own timestamps (the source states no time zone, so they are shown as recorded local time with that reason) and live in their own ledger folder. a 2016 replay reading is never shown as current: replay screens show a replay cursor with its date and time, and the first line `REPLAY . a low-energy house in Belgium . not this house`.
- breakfast is the last ledger reading at or before the breakfast time on the same day, within 10 minutes; no interpolation. no breakfast time set means `--`, never a default.
- the tool reports temperatures only: no claims about who was home, cooking, doors, or why a room changed.
- no default location for weather: `--` until a location is typed. network requests send a generic client name and no personal data.
- tests never read live sensors, the live clock, or the network: pure `Build-*`/`ConvertFrom-*` functions, small replay slices, hand-written fixtures, and loopback fakes on `127.0.0.1`.
