# hummer (codename)

A house of small, honest instruments, one folder per question. Built on a Windows laptop first, later also on a Raspberry Pi at home.

- `shared/` output style, ± and age handling, anything two or more instruments use
- `01-when/` how does my laptop know what time it is (the first instrument)
- later: `02-then/`, `03-.../` and so on

## Rules every instrument follows (tangoSHELL)
The full style guide is the `tangoshell` skill in `.agents/skills/`. The short version:

- Never invent a number. Unknown prints `--` with a reason, never 0, never a default, never a stale value shown as current.
- Displayed precision equals measured precision. Every reading carries its ± and its age.
- Mark every reading M (measured here), C (computed here, inputs listed) or S (stated by someone else, source named).
- Output lines: `key ..... value`, dot leaders computed from the real window width. Never wider than the window.
- Checks end in `[ OK ]`, `[WARN]` or `[FAIL]`. Errors: `✕ word`, then `why .....` and `try .....`.
- Exit codes: 0 ok, 1 warn, 2 usage, 3 failed, 4 crashed (a try/catch wrapper turns a crash into 4).
- Flags: `-Json`, `-Plain` (also honour `NO_COLOR`). JSON is the source of truth; the screen is a view of it.
- PowerShell first and it must run in Windows PowerShell 5.1 with no installs. Source files stay ASCII; build glyphs from code points. Python twins come later.
- Instruments will also run on a Raspberry Pi 5 (Linux) and spare laptops. Keep shared/ and tools/ working in PowerShell 7 on Linux as well as Windows PowerShell 5.1; put Windows-only parts (w32tm, event log, registry) behind a clear check that prints -- with a reason on other systems.
- No spinners or progress bars without a real counter behind them.
- Voice: calm, plain, lowercase prose. No hype, no emoji, no apologies, no exclamation marks.

## How to work here
- Plan with me before writing code, and ask questions when something is unclear.
- Small steps. One commit per working step, with a clear message. The history is part of the project.
- Tests must run without the internet (fake servers on loopback).
- Every claim about the outside world goes in a short note in `research/` with its source.
- Explain what you are doing as you go.
- All commands run through tools/rec.ps1; the build log in buildlog/ is part of the project.
