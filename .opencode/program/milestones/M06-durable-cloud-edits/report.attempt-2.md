# M06 — durable-cloud-edits — attempt 2

## Status
blocked

## Delivered
- A1 ✅ Reconstructed serialized merge workers; current pending upserts/deletes override stale remote, unrelated items retained. Fresh task2 35 tests PASS; final R1 cases PASS across dictionary/prompts/workflows. F1 callback-added deletion reproduced before FIX; five F1/F2 regressions PASS after FIX/re-review.
- A2 ⚠ Wrapper old-save/newer-revision, serialization, partial/missing-record write/retry assertions PASS. Additional lifecycle R5 remains unaccepted: fixture selects different prompt after callback reorder; no production defect established.
- A3 ✅ Separate version-1 durable journal reconstructed; rename/delete/order/restart and unknown-baseline/default adoption assertions PASS. Final CloudSyncJournalTests 8/8 PASS; R3 wrapper cases PASS.
- A4 ✅ Atomic journal→one immediate preference snapshot→worker wiring and explicit remote origin implemented; original six lifecycle tests PASS before task4. Selection/provider/secret preservation assertions PASS. Additional R5 fixture blocked, not claimed green.
- A5 ✅ Future/corrupt bytes preserved, serialization disabled flag durable, cloud replacement/write inert while local editing retained; generic diagnostics tested. Frozen journal keys/fields/version, preference/cloud schemas unchanged.
- A6 ❌ Subscription-read independence covered by existing tests; added combined failure/retry R4 has invalid literal diagnostic oracle. LocalizationTests 12/12 PASS, shared tests PASS; root/scoped tests FAIL, coverage aborts before threshold results.

## Gate
Fresh final c-gate, amended commands run in order; no historical PASS reused.

| check | command | exit | result |
|---|---|---:|---|
| build | `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| inventory: CleanupLibraryCloudSyncTests | `swift test list \| grep -Fq 'CleanupLibraryCloudSyncTests'` | 0 | PASS |
| inventory: DictationDictionaryCloudSyncTests | `swift test list \| grep -Fq 'DictationDictionaryCloudSyncTests'` | 0 | PASS |
| inventory: CloudSyncJournalTests | `swift test list \| grep -Fq 'CloudSyncJournalTests'` | 0 | PASS |
| inventory: CloudSyncLifecycleStoreTests | `swift test list \| grep -Fq 'CloudSyncLifecycleStoreTests'` | 0 | PASS |
| inventory: LocalizationTests | `swift test list \| grep -Fq 'LocalizationTests'` | 0 | PASS |
| five scoped suites | `swift test -Xswiftc -warnings-as-errors --filter 'CleanupLibraryCloudSyncTests\|DictationDictionaryCloudSyncTests\|CloudSyncJournalTests\|CloudSyncLifecycleStoreTests\|LocalizationTests'` | 1 | FAIL |
| root full suite | `swift test -Xswiftc -warnings-as-errors` | 1 | FAIL |
| shared full suite | `swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors` | 0 | PASS |
| coverage | `./Scripts/check-coverage.sh` | 1 | FAIL |
| architecture | `./Scripts/check-architecture.sh` | 0 | PASS |

- Scoped suites: 63 executed, 8 failures. Suite counts: CleanupLibraryCloudSyncTests 19/2 failures; DictationDictionaryCloudSyncTests 17/1; CloudSyncJournalTests 8/0; CloudSyncLifecycleStoreTests 7/5; LocalizationTests 12/0.
- Root full: 350 XCTest tests, 8 failures; shared-package tests also completed: 69 XCTest, 32 Swift Testing, 8 Swift Testing, all passed.
- Coverage: command reran full root suite; 8 failures. Coverage threshold/results not emitted; no coverage report or thresholds available in output. Threshold configuration unchanged; passing coverage not claimed.
- `testM06R4`: `Tests/EntrevoixTests/Adapters/CleanupLibraryCloudSyncTests.swift:507: error: -[EntrevoixTests.CleanupLibraryCloudSyncTests testM06R4] : XCTAssertTrue failed`
- Lifecycle failures: `Tests/EntrevoixTests/App/CloudSyncLifecycleStoreTests.swift:69: error: -[EntrevoixTests.CloudSyncLifecycleStoreTests testM06R5] : XCTAssertEqual failed`
- Inventory commands returned exit 0, but grep filters emitted no matching output. Actual five-suite execution above confirms suites present.

## Tasks
- `durable-journal` DONE — `.opencode/work/M06-durable-journal-r1/contract.md`; seven reconstructed regressions red before implementation, fresh 7/7 PASS, three lenses clear.
- `serialized-merge-workers` DONE — `.opencode/work/M06-serialized-merge-workers-r1/contract.md`; 21 new wrapper tests behavioral red, historical workers reconstructed; F1/F2 five cases reproduced with 82 assertion failures, FIX then fresh 35/35 PASS and scoped three-lens review clear. Both findings fixed, none refuted/new.
- `mutation-and-origin-wiring` DONE — `.opencode/work/M06-mutation-and-origin-wiring/contract.md`; four new behaviors red, two unchanged-behavior characterizations retained; six cases PASS and three lenses clear.
- `race-restart-regressions` BLOCKED — `.opencode/work/M06-race-restart-regressions/contract.md`; ten named methods/31 loop cases added. R1=3, R2=18, R3=4, R4=3, R5=3. Seven methods PASS; three methods FAIL with eight assertion failures from wrong fixture/oracle. No final task4 review clearance.

## Deviations from spec
- D007 applied first: absent tasks1–2 rebuilt regression-first; historical contracts reference only. New `-r1` contracts preserve frozen persisted format and interfaces. No historical DONE skipped.
- Task2 G1 originally requested Swift Testing xUnit artifact absent for XCTest even on successful execution. c-spec supplied discovery/stdout inventory check covering same 28 required names plus every discovered CloudSync case; fresh 35 executed PASS. No acceptance weakened.
- Task3 A3/A6 mandatory-red impossible for already-existing callbacks/validation guards. Strengthened actual persisted/pending-state characterizations retained; four new behaviors independently red before implementation. Earlier inconsistent adoption PASS report discarded; controlled-gate fresh RED/PASS evidence used.
- Literal task4 publish-success-before-blocked-old-fetch-return impossible with serialized worker. R1 verifies intended stale merge/unrelated retention and no publication while fetch blocked; three identity cases PASS.
- Task4 characterizations rejected by c-testwright mandatory-red profile. c-impl added test artifacts only; no task4 production edits. Both writing profiles subsequently forbade fixture correction, despite unchanged acceptance intent; unresolved [plan] below.
- Mutation/property tooling absent (`swift-mutants`, `hypothesis`); informational HARDEN SKIPPED, no dependencies installed. Existing deterministic race tests still executed.
- Review agents lacked shell for some task2 diff/history checks; actual source/tests inspected. Independent c-gate provided fresh execution; orchestrator checked ownership after IMPL/FIX. No unexplained new artifact loss observed; architect/conductor amendments preserved.

## Escalations
- [plan] What: R4/R5 fixture repairs blocked by active L3 profile hard rules. Why: c-testwright forbids already-green characterization/fixture repair; c-impl forbids changing failing test inputs/assertions. R5 edits `[0]` after callback reorder, targeting different prompt instead of same ID; R4 invents literal `save` rather than generic safe failure/pending diagnostic. Option: authorize fixture-repair-capable L3 profile, preserve stable same-item/pending assertions and exact generic diagnostic criterion, rerun gates/review (Recommended), or revise harness dispatch/profile policy without changing product acceptance.

## Follow-ups
- Repair R5 fixture using captured stable prompt/workflow identity; preserve newer-revision/durable pending assertions. Repair R4 oracle to fixed generic failure/pending plus subscription diagnostic and no private payload.
- Rerun task4 ten methods/31 cases and all task gates; then correctness/security/contract review/refutation/FIX as needed. Reverify recovered tasks1–2 inventories and final five-suite/root/shared/coverage/architecture commands.
- No worktree/branch moves, resets, commits, program state/planning edits, live services or app assembly. Live cross-device validation unchecked. UserDefaults crash-flush durability remains platform limitation.
