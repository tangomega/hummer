---
name: "commit-step"
description: "Use when planning, building, reviewing, or committing a step in the hummer repository so every change follows AGENTS.md, tools/rec.ps1, dual-shell testing, reviewer sign-off, and buildlog tracking."
---

# commit-step

follow this sequence for every working commit in `hummer`.

## 1. orient and plan

1. read [AGENTS.md](../../../AGENTS.md) and check the newest file in `buildlog/plans/`.
2. draft the step plan and save it as `buildlog/plans/<nn>-<name>.md` (plain lowercase prose, files to change, offline verification plan).
3. stop and ask for approval before writing code.

## 2. log and build only this step

1. before editing code, append a `**plan**` note (2-3 plain lines on what and why) to [steps.md](../../../buildlog/steps.md). mark entries as notes, not instrument readings.
2. implement only the approved step. keep `.ps1` sources strictly 7-bit ASCII, compatible with both Windows PowerShell 5.1 and `pwsh` 7 on Linux, using nested `Join-Path` calls and `Test-TangoIsWindows` around Windows-only probes.
3. run every command (git, tests, instruments, inspections) through `tools/rec.ps1`.

## 3. test and review before committing

1. run `run-tests.ps1` through `tools/rec.ps1` so all test suites pass under every available PowerShell engine and `repo source lint` passes.
2. invoke the read-only `reviewer` subagent (`invoke_subagent` with `TypeName: "reviewer"`) on the working-tree/staged diff against `AGENTS.md` and `.agents/skills/tangoshell/SKILL.md`.
3. fix every item flagged by `reviewer` and re-run `run-tests.ps1` through `tools/rec.ps1`.

## 4. commit, push, and report

1. append the `**what happened**` note in `buildlog/steps.md` stating what was built and observed.
2. stage and commit through `tools/rec.ps1` with one clear message per working step.
3. push to `origin main` through `tools/rec.ps1` only when the user approved pushing (confirm first if not already approved).
4. stop and report to the user in both formats:
   - simple ASD-STE100 + ADHD summary (`what it is`, `what was built`, `what it does`, `how it fits`), and
   - technical report (commit hash, changed files, exact test results per shell engine, `buildlog/` status).
