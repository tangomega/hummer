---
trigger: glob
globs: "01-fraction-clock/**"
description: "Rules for 01-fraction-clock/ read-only time collectors, SNTP probe, chain climb, and offline fixtures."
---

# `01-fraction-clock/` Rules

- keep `01-fraction-clock/` strictly read-only and unprivileged: never modify system time, trigger `w32tm /resync`, or require elevation.
- put Windows-only probes (`w32tm`, `Get-Service w32time`, registry, `Get-WinEvent`, Win32/CIM) behind `Test-TangoIsWindows` so non-Windows systems (Raspberry Pi 5 / Linux) print `--` with reason `"windows only"` cleanly (using `/proc/uptime` for uptime/boot on Linux when available).
- `utc now` shows whole seconds (`± --` with `"no recent sync"` when unsynchronized, never milliseconds); `local time` is `C` (`utc_now` + `timezone`); `clock tick` (`100 ns` units) and `Stopwatch.Frequency` are `S` with no invented uncertainty.
- never run tests against the live clock, live OS state, or the internet: decouple pure builders/parsers (`Build-*`, `Parse-*`) and test offline against sanitized fixtures in `01-fraction-clock/tests/fixtures/` and loopback servers (`127.0.0.1`).
- scrub hostnames, usernames, domains, and RFC 1918 private IPs from captured fixtures; label synthetic fixtures `"hand-written"` on line 1.
- document every external protocol or OS claim (`w32time`, `SNTP`, `Kerberos`, quartz/SI second) in `research/` with primary sources.

## app v2

- source stays strictly ASCII: draw ruler and box glyphs with `[char]` codes, never literal characters.
- the screen is 100 columns wide, fixed.
- reveal one line at a time (paced), never a wall of text at once.
- every screen has a plain "what you are looking at" line.
- M/C/S labels and the +/- rules are unchanged: unknown prints `--` with a reason, every reading carries its `+/-` and age.
- the launcher (`fraction-clock.cmd`, `fraction-clock.sh`) only starts `fraction-clock.ps1`; it adds no logic and never changes the exit code.
- every tool shows its version from a single VERSION file.
- every app opens with its own brief t>s logo drop, skippable, never in plain or data output.
- naming (all chapters): an app is named for what its first screen shows, in plain literal objective words, lowercase with hyphens for files and spaces for display; no praise words or metaphors.
