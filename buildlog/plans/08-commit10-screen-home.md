# commit 10 plan: when v2, step 2 of 7 (screen engine, home, how we know)

full v2 plan: `01-when/PLAN-v2.md`.

## changes

1. `tools/rec.ps1`, `tools/tests/Rec.Tests.ps1`, and `buildlog/2026-12-11.jsonl`: scrub JSON-escaped angle-bracket email addresses (`\u003c...\u003e` -> `\u003cemail\u003e`) before bare emails, add a test for the escaped form, and clean existing leaked lines in `buildlog/2026-12-11.jsonl`.
2. `shared/TangoScreen.ps1`: fixed 100-column screen engine with paced line reveal (about 120 ms, skipped on any key), network-pending line resolution, colour roles (`ember` now/answer, `verdigris` checked against source, `plum-text` `±`/corrections, `ash`/`dim`/`bone` grey), key handling (`enter`, `b`, `q`, `?`, `f`), `-Plain` and `-Json` support, and ASCII-only `[char]` glyphs.
3. `01-when/VERSION`, `01-when/WhenScreens.ps1`, `01-when/when.ps1`, `shared/TangoShell.ps1`, `01-when/when.cmd`, `01-when/when.sh`, and `.agents/rules/01-when.md`: single-source semver `2.0.0-dev` in `01-when/VERSION` shown in screen headers (`t▸ when 2.0.0-dev`), `-Plain`, `-Json`, `-Detail`, `-Version` switch (exits 0), and launcher window titles; brief (~1 s) skippable `Show-WhenLogoDrop` (`t` -> `t▸` -> `t▸s` -> tick -> `tangoSHELL · when 2.0.0-dev`) overlapping background SNTP start and never shown in `-Plain`/`-Json`/`-Version`/redirected output; default v2 home screen (answer, ~51-cell ruler with `1-2-5` scaling, sync line, footer), how-we-know screen (hop-by-hop chain to `UTC(NIST)` and BIPM `UTC`, plus Kerberos and w32time checks), read-only `f` fix-it screen (`w32tm /resync` needs admin, asks before doing anything), v2 JSON schema, and `-Detail` preserving the v1 full readout.
4. `shared/tests/TangoScreen.Tests.ps1`, `01-when/tests/WhenV2.Tests.ps1`, and `01-when/tests/Launcher.Tests.ps1`: offline tests for fixed `-Plain` rendering, ruler maths, scripted keys, network-resolve lines, v2 `-Json` schema, `-Detail` compatibility, `VERSION` consistency across headers/`-Json`/`-Detail`/`-Version`/launchers, logo drop pacing/skip/`-Plain` exclusion, and `TangoLint` compliance.

## verification

run `run-tests.ps1` through `tools/rec.ps1` on both `winps-5.1` and `pwsh-7`, capture one live `01-when/when.ps1 -Plain` run through `tools/rec.ps1`, run `reviewer`, and commit locally without pushing.
