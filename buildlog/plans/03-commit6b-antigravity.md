# Commit 6b Plan: Antigravity Setup, Dual-Shell Test Runner, `pwsh 7` Fixes, and Email Scrubbing

> **Status:** Approved with additions (1)-(3).

---

## 1. Install `pwsh 7` & Dual-Shell `run-tests.ps1`

- Install `Microsoft.PowerShell` (PowerShell 7) via `winget` through `tools/rec.ps1`.
- Update `run-tests.ps1` to detect all available PowerShell engines:
  - Windows: `winps-5.1` (`powershell.exe`) AND `pwsh-7` (`Get-Command pwsh` or `C:\Program Files\PowerShell\7\pwsh.exe`).
  - Unix/Linux: `pwsh-7` (`pwsh`).
- Run every discovered `*.Tests.ps1` suite under every available engine, reporting per-engine results (`<suite> [<engine>] ..... [ OK ]`) and aggregate totals (`all suites ..... <N> runs across <E> engine(s), <F> failed`).

## 2. `pwsh 7` Compatibility Fixes & `rec.ps1` Email Scrubbing

- **`tools/tests/Rec.Tests.ps1`**:
  - Check raw JSONL lines against `'"t"\s*:\s*"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z"'` rather than `$r.t` on `ConvertFrom-Json` objects (because `pwsh 7` automatically parses ISO timestamps into `DateTime`).
  - Use `[System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName` for `$psExe` so running `Rec.Tests.ps1` under `pwsh 7` exercises `rec.ps1` under `pwsh 7`.
  - Add a test verifying email addresses are scrubbed to `<email>` in JSONL logs while stdout/stderr passthrough remains byte-identical.
- **`tools/rec.ps1`**:
  - Add `Protect-RecText` replacing email addresses with `<email>` on `line` and `cmd` fields written to `buildlog/<yyyy-mm-dd>.jsonl` only (never changing live stdout/stderr passthrough).
  - Resolve current PowerShell host executable cleanly when launching `.ps1` targets.
- **`01-when/HostClock.ps1` & `01-when/tests/Collectors.Tests.ps1`**:
  - Mark `monotonic counter` (`Stopwatch.Frequency`) as provenance `S` (stated by OS/runtime), not `M`.

## 3. Antigravity Lifecycle Hooks (`.agents/hooks.json` + `tools/hooks/*.ps1`)

- **`.agents/hooks.json`** (cross-platform command invoking `pwsh` with `powershell.exe` fallback; `cwd = .agents/`):
  - `ps1-lint` (`PostToolUse`, `"matcher": "edit_file|write_file"`, `"timeout": 15`) -> `tools/hooks/post-edit-lint.ps1`: runs `Test-TangoSourceAscii` on any edited `.ps1` file; emits `{"overwriteResult": ...}` when violations exist, else `{}`.
  - `stop-tests` (`Stop`, flat handler array, `"timeout": 60`) -> `tools/hooks/stop-tests.ps1`: runs `run-tests.ps1` when `terminationReason == "NO_TOOL_CALL"` and `fullyIdle == true` (with `continuationActive` + `executionNum >= 2` loop-breaker); emits `{"decision": "continue", "reason": ...}` on test failure, else `{"decision": "stop"}`.
  - `guard-git-push` (`PreToolUse`, `"matcher": "run_command"`, `"timeout": 10`) -> `tools/hooks/guard-git-push.ps1`: returns `{"decision": "force_ask", "reason": ...}` for any `git ... push` command (including via `tools/rec.ps1`), else `{"decision": "allow"}`.
- **`tools/tests/Hooks.Tests.ps1`**: offline stdin/stdout contract tests for all three hooks + `.agents/hooks.json` schema validation.

## 4. Commit Workflow Skill & Read-Only Reviewer Subagent

- **`.agents/skills/commit-step/SKILL.md`**: codifies the step workflow (read `AGENTS.md` + latest `buildlog/plans/`, save plan `buildlog/plans/<nn>-<name>.md` and stop for approval, pre-step note in `buildlog/steps.md`, build only that step, run all commands through `tools/rec.ps1`, run `run-tests.ps1`, invoke `reviewer` before committing, post-step note in `steps.md`, commit, push with confirmation, report in ASD-STE100 + ADHD + technical formats).
- **`.agents/agents/reviewer.md`**: read-only subagent (`read_file`, `run_command`, `send_message`, `subagent: true`, `mainAgent: false`, `skills: [skills/tangoshell]`) returning `PASS` or a concise fix list.

## 5. Modular Scoped Rules (`.agents/rules/*.md`) & Concise `AGENTS.md`

- `.agents/rules/shared.md` (`trigger: glob`, `globs: "shared/**"`)
- `.agents/rules/tools.md` (`trigger: glob`, `globs: "tools/**"`)
- `.agents/rules/01-when.md` (`trigger: glob`, `globs: "01-when/**"`)
- Trim `AGENTS.md` to core project identity, tangoSHELL laws/voice, cross-platform rule, and workflow.
