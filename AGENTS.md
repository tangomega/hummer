# hummer (codename)

A house of small, honest instruments, one folder per question. Built on a Windows laptop first, later also on a Raspberry Pi 5 (Linux) and spare laptops.

- `shared/` output style, `±` and age handling, linter, and test harness (see `.agents/rules/shared.md`)
- `tools/` build recorder and lifecycle hooks (see `.agents/rules/tools.md`)
- `01-fraction-clock/` how does my laptop know what time it is (see `.agents/rules/01-fraction-clock.md`)
- `02-since-breakfast/` is the kitchen colder than it was at breakfast (see `.agents/rules/02-since-breakfast.md`)

## Core rules (tangoSHELL)
The full style guide is `.agents/skills/tangoshell/SKILL.md`:

- Never invent a number. Unknown prints `--` with a reason, never `0`, never a default, never a stale value shown as current.
- Displayed precision equals measured precision. Every reading carries its `±` (or `--` with reason) and its age.
- Mark every reading `M` (measured here), `C` (computed here, inputs listed), or `S` (stated by someone else, source named).
- Output lines: `key ..... value`, dot leaders computed from the real window width. Never wider than the window.
- Checks end in `[ OK ]`, `[WARN]`, or `[FAIL]`. Errors: `✕ word`, then `why .....` and `try .....`.
- Exit codes: `0` ok, `1` warn (`3` with `-Strict`), `2` usage, `3` failed, `4` crashed.
- Flags: `-Json`, `-Plain` (also honour `NO_COLOR`). JSON is the source of truth; the screen is a view of it.
- PowerShell first, strictly 7-bit ASCII sources (glyphs from code points), working in both Windows PowerShell 5.1 and PowerShell 7 on Linux. Python twins come later.
- No spinners or progress bars without a real counter behind them.
- Voice: calm, plain, lowercase prose. No hype, no emoji, no apologies, no exclamation marks.
- Naming (all chapters): an app is named for what its first screen shows, in plain literal objective words, lowercase with hyphens for files and spaces for display; no praise words or metaphors.

## How to work here
- Plan first (`buildlog/plans/<nn>-<name>.md`), ask when unclear, and wait for approval before writing code.
- Small steps, one commit per working step, with clear messages. Use `.agents/skills/commit-step/SKILL.md` and `.agents/agents/reviewer.md`.
- Tests run offline (loopback fake servers and sanitized fixtures), passing under all available PowerShell engines via `run-tests.ps1`.
- Every claim about the outside world goes in a short note in `research/` with its primary source.
- All commands run through `tools/rec.ps1`; the build log in `buildlog/` (`steps.md` notes and `<yyyy-mm-dd>.jsonl`) is part of the project.
