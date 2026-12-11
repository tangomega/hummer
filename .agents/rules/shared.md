---
trigger: glob
globs: "shared/**"
description: "Rules for shared/ tangoSHELL primitives, linter checks, and offline test harness."
---

# `shared/` Rules

- keep `shared/` minimal: only implement primitives actually used by current instruments (no speculative UI widgets such as dither meters or corner frames until an instrument needs them).
- keep all `.ps1` files strictly 7-bit ASCII and compatible with both Windows PowerShell 5.1 and PowerShell 7 (`pwsh` on Windows and Linux). use nested `Join-Path` calls and never assign or bind `$IsWindows`, `$IsLinux`, `$IsMacOS`, or `$IsCoreCLR`.
- `New-TangoReading` and `Format-TangoPrecisionValue` must never invent trailing decimals for non-integer values without a positive numeric `±` uncertainty; degrade real decimals lacking uncertainty to `--` with reason `"no uncertainty"`.
- JSON (`-Json`) is the single source of truth; screen and `-Plain` / `NO_COLOR` outputs are projections bounded to the measured terminal width.
- exit codes follow `hummer-warn-1`: `0` ok, `1` warn (`3` with `-Strict`), `2` usage, `3` failed, `4` crashed. the one stated bend: on unhandled crash (`exit 4`), emit `exit 4 · crashed` and `why ..... <message>` without inventing a new error word outside the closed list.
- keep `shared/TangoLint.ps1` enforcing ASCII, syntax, `Join-Path` portability, `reserved-name`, `overflow`, `full-box`, `hype`, `apology`, `emoji`, `hue`, `fake`, `stale`, `precision`, and `usage`.
- code verbosely: every script and function opens with a comment block saying what it does, its inputs and outputs, and units; every non-obvious line (maths, constants, time-scale offsets, regex) gets a comment saying WHY, with the source of each constant (e.g. IERS Bulletin C, IAU 2000 ERA); use full descriptive names (no 1-2 letter variables except loop counters); prefer clear multi-line code over clever one-liners; comments stay ASCII-only and never restate the obvious.
