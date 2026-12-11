---
trigger: glob
globs: "01-when/**"
description: "Rules for 01-when/ read-only time collectors, SNTP probe, chain climb, and offline fixtures."
---

# `01-when/` Rules

- keep `01-when/` strictly read-only and unprivileged: never modify system time, trigger `w32tm /resync`, or require elevation.
- put Windows-only probes (`w32tm`, `Get-Service w32time`, registry, `Get-WinEvent`, Win32/CIM) behind `Test-TangoIsWindows` so non-Windows systems (Raspberry Pi 5 / Linux) print `--` with reason `"windows only"` cleanly (using `/proc/uptime` for uptime/boot on Linux when available).
- `utc now` shows whole seconds (`± --` with `"no recent sync"` when unsynchronized, never milliseconds); `local time` is `C` (`utc_now` + `timezone`); `clock tick` (`100 ns` units) and `Stopwatch.Frequency` are `S` with no invented uncertainty.
- never run tests against the live clock, live OS state, or the internet: decouple pure builders/parsers (`Build-*`, `Parse-*`) and test offline against sanitized fixtures in `01-when/tests/fixtures/` and loopback servers (`127.0.0.1`).
- scrub hostnames, usernames, domains, and RFC 1918 private IPs from captured fixtures; label synthetic fixtures `"hand-written"` on line 1.
- document every external protocol or OS claim (`w32time`, `SNTP`, `Kerberos`, quartz/SI second) in `research/` with primary sources.

## app v2

- source stays strictly ASCII: draw ruler and box glyphs with `[char]` codes, never literal characters.
- the screen is 100 columns wide, fixed.
- reveal one line at a time (paced), never a wall of text at once.
- every screen has a plain "what you are looking at" line.
- M/C/S labels and the +/- rules are unchanged: unknown prints `--` with a reason, every reading carries its `+/-` and age.
- the launcher (`when.cmd`, `when.sh`) only starts `when.ps1`; it adds no logic and never changes the exit code.
- every tool shows its version from a single VERSION file.
- every app opens with its own brief t>s logo drop, skippable, never in plain or data output.
