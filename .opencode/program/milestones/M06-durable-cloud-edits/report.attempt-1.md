# M06 — durable-cloud-edits

## Status
blocked

## Delivered
- A1 ❌ Current checkout lacks M06 workers/regressions. Task-2 historical gate executed 23 tests, zero failures; later checkout mutation removed changes.
- A2 ❌ Current checkout lacks serialized workers/revision protection. F1/F2 fixes tested before disappearance; final scoped review never completed.
- A3 ❌ CloudSyncJournal.swift and CloudSyncJournalTests.swift missing. Task-1 seven gates previously passed; three review lenses found none. Historical evidence no longer describes checkout.
- A4 ❌ Task 3 not started; CloudSyncLifecycleStoreTests missing.
- A5 ❌ Task-1 byte-preservation/disabled-flag tests previously passed; implementation/tests subsequently disappeared.
- A6 ❌ Subscription/retry tests previously passed; current focused gate runs existing suites only. Current coverage passes; M06 required suites absent.

## Gate
Final c-gate ran milestone commands from repository root:
| Command | Exit | Result |
|---------|------|--------|
| `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| `swift test -Xswiftc -warnings-as-errors --filter 'CleanupLibraryCloudSyncTests\|DictationDictionaryCloudSyncTests\|CloudSyncJournalTests\|CloudSyncLifecycleStoreTests\|LocalizationTests'` | 0 | PASS |
| `./Scripts/check-coverage.sh` | 0 | PASS |
| `./Scripts/check-architecture.sh` | 0 | PASS |

Focused tests executed 19 tests, 0 failures. `CloudSyncJournalTests` and `CloudSyncLifecycleStoreTests` missing; neither suite ran. Existing passing suites do not establish M06 acceptance. Table pipes escaped for Markdown only; executed regex used unescaped alternation. No command failures.

## Tasks
- `durable-journal`: historical DONE, now BLOCKED. Journal/API/injection implemented; seven gates PASS, three lenses clean. Source/tests absent in current checkout; contract records recovery restriction.
- `serialized-merge-workers`: BLOCKED. Sixteen new behavioral tests confirmed red; implementation gates passed 23 tests. Two correctness findings raised, independently confirmed; fixes added three passing regressions. A5 fixture repaired to add local term to visible merged snapshot, assertions unchanged. Final re-gate detected lost changes; no post-FIX review clearance.
- `mutation-and-origin-wiring`: not started.
- `race-restart-regressions`: not started.

## Deviations from spec
- No task merge/split, ownership widening, schema/interface changes, dependency additions or planning edits.
- Mutation/property tools absent; informational hardening rows SKIPPED.
- A5 retry fixture repaired: `case "edit": f.publish((f.callbacks.last ?? ["2"]) + ["3"])`. Previous fixture implicitly deleted remote item while asserting retention; same acceptance retained.
- c-gate Markdown-escape execution error corrected; original alternation rerun with 23 tests before disappearance. Later wrong-count gate evidence rejected.
- Unexplained checkout mutation interrupted execution. Earlier orchestrator git status showed owned wrapper/composition/test changes plus conductor state.yaml; later git status empty, journal files missing, HEAD `f433269`, branch `ms/M06`. state.yaml returned to M06 pending/H03 absent. L2 never changed state.yaml or removed implementation. Contracts survive; historical DONE cannot authorize task skip.

## Escalations
- [plan] What: Recover M06 checkout/artifacts and establish exclusive checkout coordination. Why: Previously verified code/tests disappeared during final task-2 gates; journal files missing, git status clean, conductor state reverted; cause outside authorized L2/L3 work. Option: L1 restore checkpoint or reconstruct tasks 1–2, re-gate and post-FIX review, then resume tasks 3–4 (Recommended), or restart milestone in isolated checkout with recovery notes.

## Follow-ups
- Resume from `.opencode/work/M06-durable-journal/contract.md` and `.opencode/work/M06-serialized-merge-workers/contract.md`; restore artifacts before trusting recorded gates.
- F1 confirmed: deleting callback-added remote item during suspended save lost deletion. F2 confirmed: failed legacy migration retry bypassed bootstrap, hiding legacy content. Reproduce/re-gate fixes after recovery.
- No real cloud accounts, credentials, browser/login, app assembly or cross-device validation used. Full M06 root/shared acceptance and live validation remain unchecked; no pending-edit safety claim for current checkout.
