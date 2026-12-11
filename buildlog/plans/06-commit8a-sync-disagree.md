# commit 8a plan: do not pick a sync source silently

problem: in `buildlog/snapshots/when-48.txt` the ANSWER says `last synced 2026-12-11T15:46:14Z (4 h ago, diary)` while w32tm says last sync `unspecified`, leap indicator 3, source Local CMOS Clock. the diary event at that time is id 37, which is only "provider NtpClient is receiving valid time data", not a clock sync.

## changes

1. `research/windows-time.md`: state plainly that id 35 is the service synchronizing the clock with a source (counts as a sync), and id 37 is only valid time data received from a provider (not a sync; the clock may stay unsynchronized).
2. `01-when/SyncDiary.ps1`: `last sync event` and `longest sync gap` use id 35 only, note `event id 35`; result gets `lastSyncEventId`. id 37 moves to a new reading `last time-data event` (note `event id 37`, not a sync).
3. `01-when/when.ps1`: when w32tm has no last sync but the diary has one, the ANSWER shows `last sync -- (w32tm: unspecified; diary: event 35 at <time>)`. other cases unchanged.
4. tests: new case in `When.Tests.ps1` with the two disagreeing fixtures (`w32tm-status-cmos.txt` and `sync-diary-90d.json`); update the old diary-fallback assertion and collector assertions that assumed id 37 counts as a sync.
5. offline verification: `run-tests.ps1` through `tools/rec.ps1` on both engines, reviewer, then one live run to regenerate `buildlog/snapshots/when-48.txt`. commit locally, no push.
