# buildlog steps

note: entries in this file are plain prose notes written by hand before and after each step. they are notes, not instrument readings.

## commit 1 (backfilled) — `e5d762b`

**plan (backfilled)**
initialize `c:\hummer` as a git repository on `main`, replace the empty `01 - honest clock` folder with `01-when/`, and copy `AGENTS.md` and the `tangoshell` skill from `Downloads` without modifying the originals. add `.gitignore` and folder placeholders so the repo layout is visible from commit 1.

**what happened (backfilled)**
removed the empty `01 - honest clock` folder, ran `git init -b main`, copied `AGENTS.md` and `.agents/skills/tangoshell/SKILL.md` (verified byte-identical via SHA-256 against `Downloads`), added `.gitignore` (73 bytes, pure ASCII) and `.gitkeep` placeholders in `shared/`, `01-when/`, and `research/`. committed as `e5d762b3ffbc1ea099a0f41c984c87f731c1e223` with a clean working tree.

## commit 2 — build recorder, post-commit hook, backfill, and origin

**plan**
add `tools/rec.ps1` to pass any command's stdout, stderr, and exit code through unchanged while logging every line to `buildlog/<yyyy-mm-dd>.jsonl`, plus `tools/post-commit.ps1` and `tools/install-hooks.ps1` to log commits automatically. backfill `buildlog/plans/01-scaffold.md`, `steps.md`, and `e5d762b` in the jsonl, add the build-log rule to `AGENTS.md`, test `rec.ps1` offline, and add `https://github.com/tangomega/hummer.git` as `origin` without pushing.

**what happened**
created `tools/rec.ps1`, `tools/post-commit.ps1`, `tools/install-hooks.ps1`, and `tools/tests/Rec.Tests.ps1` (all 7-bit ASCII). copied `implementation_plan.md` to `buildlog/plans/01-scaffold.md`, backfilled `e5d762b` in `buildlog/2026-12-11.jsonl` with `"backfilled": true`, and updated `AGENTS.md`. ran `Rec.Tests.ps1` (5 passed, 0 failed), installed `.git/hooks/post-commit`, and added `origin` (`https://github.com/tangomega/hummer.git`) through `tools/rec.ps1` without pushing.

## commit 3 — sourced research notes

**plan**
write three short, sourced notes in `research/` (`windows-time.md`, `ntp-sntp.md`, and `the-chain.md`) so every external claim used by `01-when` has a named source before any instrument code is written. remove `research/.gitkeep` once the real notes are in place.

**what happened**
wrote `research/windows-time.md` (`5162` chars), `research/ntp-sntp.md` (`4696` chars), and `research/the-chain.md` (`4145` chars) with verified Microsoft Learn, IETF RFC (4120, 4330, 5905), NIST, PTB, and BIPM SI Brochure sources. removed `research/.gitkeep`. ran voice/source checks on all three notes and `tools/tests/Rec.Tests.ps1` (`5 passed, 0 failed`) through `tools/rec.ps1`.

## commit 4 — shared tangoSHELL core (`shared/TangoShell.ps1`)

**plan**
write `shared/TangoShell.ps1` with only what `01-when/when.ps1` needs today: reading model (`M`/`C`/`S`, `±`, age/heat), width-aware dot-leader renderer, 24-bit ANSI / `-Plain` / `NO_COLOR` projection from JSON, and `Invoke-TangoMain` exit wrapper (`0/1/2/3/4`, documenting the exit-4 crash line as the one stated bend). leave out dither meters and corner frames, and remove `shared/.gitkeep`.

**what happened**
pushed commit 3 (`d6a16bb`) to `origin/main` through `tools/rec.ps1`. wrote `shared/TangoShell.ps1` (`28769` bytes, strictly 7-bit ASCII, PowerShell 5.1) with the reading/heat/precision model, JSON-first width-bounded projection renderer, and `Invoke-TangoMain` exit wrapper (including the documented exit-4 crash bend). removed `shared/.gitkeep`. verified ASCII, syntax parse, heat/precision/width `48`/`80` rendering, JSON output, exits `0`/`1`/`2`/`3`/`4`, and `Rec.Tests.ps1` (`5 passed, 0 failed`) through `tools/rec.ps1`.
