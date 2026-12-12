# commit 13 plan: fraction clock v2, step 5 of 7 (deep pages)

full v2 plan: `01-fraction-clock/PLAN-v2.md`.

## changes

1. `01-fraction-clock/data/rungs/`: check out the 26 rung JSON files and `FORMAT.md` from `origin/claude/project-thread-y5niyc` without merging the branch, and change the three `BCE` labels in `geologic-age.json` to `BC`.
2. `research/anno-domini.md`: primary-source notes for Dionysius Exiguus (*Liber de Paschate*, AD 525), the Nativity dating (~6-4 BC, Herod's death in 4 BC, Josephus *Antiquities* 17), and the Crucifixion/Resurrection under Pontius Pilate (AD 30 or AD 33, Tacitus *Annals* 15.44 and Passover Friday dates).
3. `shared/Ladder.ps1`: expose live `utcNow`, `localWallDateTime`, `localUtcOffsetMinutes`, and `uncertaintyReason` on the ladder model, and add the `AD <year> . anno Domini, "in the year of the Lord" . years counted from the Incarnation (Dionysius Exiguus, AD 525)` keeper note on the `year` rung.
4. `shared/TangoScreen.ps1`: add ladder rung selection (`up`/`down` inside shorter/longer views), `enter` to open the deep page for the selected rung (or `second` from ladder home), `left`/`right` to step between rungs in ladder order, and `b` back to the ladder.
5. `01-fraction-clock/DeepPages.ps1`, `01-fraction-clock/FractionClockScreens.ps1`, and `01-fraction-clock/fraction-clock.ps1`: build the offline 100-column deep-page renderer (`what you are looking at`, orange `headline` + `headline_accent`, `subline`, ruler with numbered ticks and key, optional zoom ruler including `universe-zoom.json` and `start . --` left edge on `universe`, `off_line`, `for_scale`, `you_here`, 3 facts, `why`), live recomputation of all `now` values from `Ladder.ps1`/`V2Data`, `now, written out` on `second` (24 decimal places masked with `--` past live `+/-`, `ms us ns ps fs as zs ys` unit row, `AD (anno Domini)` date line), the `year` keeper line and `century`/`millennium` `AD 1` (`C`) + `AD 30 or 33` (`S`) lines, plus `-Rung` and `-Screen deep`.
6. `shared/tests/TangoScreen.Tests.ps1` and `01-fraction-clock/tests/DeepPages.Tests.ps1`: offline tests for all 25 deep pages, live recomputation across instants/uncertainties, `now, written out`, `universe` left edge and zoom, anno Domini lines, zero `BCE`/`CE` check across all screens and JSONs, navigation, CLI flags, and `TangoLint`.

## verification

run `run-tests.ps1` via `tools/rec.ps1` across `winps-5.1` and `pwsh-7`, run offline `-Plain` CLI checks (`-Rung second`, `year`, `century`, `universe`, `-Screen ladder`) via `tools/rec.ps1`, invoke `reviewer`, and commit locally without pushing.
