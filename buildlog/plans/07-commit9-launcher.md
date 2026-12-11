# commit 9 plan: double-click launcher (when v2, step 1 of 7)

full v2 plan: `01-when/PLAN-v2.md`.

## changes

1. `01-when/PLAN-v2.md` and an "app v2" section in `.agents/rules/01-when.md`.
2. `01-when/when.cmd`: opens its own console window titled "when" (100x34) when double-clicked or when run from a terminal, runs `when.ps1` with `C:\Program Files\PowerShell\7\pwsh.exe` if present, else Windows PowerShell 5.1, flags `-NoProfile -ExecutionPolicy Bypass`, then "press any key to close", exit code passed through.
3. `tools/install-shortcut.ps1`: desktop shortcut "when" to `when.cmd`, icon from `timedate.cpl` (built into Windows, no binary in the repo). only runs when the user runs it. `-Desktop <dir>` overrides the folder (used by tests).
4. `01-when/when.sh` and `01-when/when.desktop` for the Raspberry Pi: pwsh in a terminal window, same press-any-key.
5. `01-when/tests/Launcher.Tests.ps1`: files exist, ASCII, point at `when.ps1`, `when.cmd` contents, shortcut creation into a temp folder (Windows only), `when.ps1` untouched.

## verification

`run-tests.ps1` through `tools/rec.ps1` on both engines, reviewer subagent, commit locally, no push.
