# commit 17 plan: fraction clock v2, step 9 (phone page)

full v2 plan: `01-fraction-clock/PLAN-v2.md`. squash-merge the already-written phone page (`fraction-clock -Serve`) from `origin/claude/project-thread-y5niyc` (`db56ea6`, tested on Linux `pwsh 7`, 15 runs, 0 failed) onto `main` (`ab15462`, commit 16), verify the exact 5 touched files, check verbose-coding, CRLF on `fraction-clock-phone.cmd`, and 7-bit ASCII source, run `run-tests.ps1` in both `winps-5.1` and `pwsh-7`, get `reviewer` PASS, add a short `-Serve` note to `01-fraction-clock/PLAN-v2.md` and `.agents/rules/01-fraction-clock.md` if they list CLI flags, commit, and push `origin main`.

approval: the step was specified in full by the user in the request (squash merge, 5 exact files, verification, commit message, push), which is taken as the approval for this plan.

## changes (5 files + docs if applicable)

1. `01-fraction-clock/PhonePage.ps1`: `TcpListener` HTTP server on `0.0.0.0:8642` (no admin `urlacl`), `GET /` serves the self-contained tangoSHELL phone page, `GET /now` stamps the laptop clock as the request line arrives and returns laptop SNTP status as JSON; the page times 9 round trips, keeps the shortest, and computes `+/-` = half round trip + 1 ms + laptop SNTP `+/-`.
2. `01-fraction-clock/fraction-clock-phone.cmd`: CRLF double-click launcher calling `fraction-clock.cmd -Serve %*`.
3. `01-fraction-clock/fraction-clock.ps1`: adds `-Serve` and `-Port` parameters, dot-sources `PhonePage.ps1`, and checks usage.
4. `01-fraction-clock/tests/PhonePage.Tests.ps1`: offline unit tests plus a loopback-only (`127.0.0.1`) request test.
5. `research/phone-page.md`: primary sources for Cristian's round-trip bound, RFC 5905, ECMA-262 `Date.now()` 1 ms resolution, port choice, and `TcpListener` vs `HttpListener`.

## verification

check verbose-coding, CRLF on `fraction-clock-phone.cmd`, and 7-bit ASCII rules on all touched `.ps1` files; run `run-tests.ps1` through `tools/rec.ps1` on both `winps-5.1` and `pwsh-7` (without running `-Serve` on `0.0.0.0` so no Windows Firewall prompt is raised); obtain `reviewer` PASS; commit on `main` as `Commit 17: fraction clock v2 step 9 - phone page`; and push `origin main`.
