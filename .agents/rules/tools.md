---
trigger: glob
globs: "tools/**"
description: "Rules for tools/ build recorder, git hooks, Antigravity lifecycle hooks, and hook tests."
---

# `tools/` Rules

- all `.ps1` scripts under `tools/` stay strictly 7-bit ASCII, avoid reserved PowerShell 7 automatic variable names (`IsWindows`, `IsLinux`, `IsMacOS`, `IsCoreCLR`), use nested `Join-Path`, and run cleanly in both Windows PowerShell 5.1 and `pwsh` 7 (Windows and Linux).
- `tools/rec.ps1` must pass stdout, stderr, and exit code through unchanged; only the JSONL log written to `buildlog/<yyyy-mm-dd>.jsonl` scrubs email addresses to `<email>`.
- each JSONL line in `buildlog/<yyyy-mm-dd>.jsonl` has `t` (UTC ISO 8601 with ms), `kind` (`start`, `out`, `err`, `exit`, `commit`, `note`), `cmd`, `line`, and `exit` (only on `kind == "exit"`).
- `tools/install-hooks.ps1` generates a `#!/bin/sh` `.git/hooks/post-commit` shim that prefers `pwsh` and falls back to `powershell.exe`, and sets `+x` on Unix.
- Antigravity hook scripts in `tools/hooks/` read camelCase JSON from `stdin`, write strict camelCase JSON to `stdout` (suppressing noisy child stdout/stderr), and always exit `0`.
