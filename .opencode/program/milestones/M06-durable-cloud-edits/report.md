# M06 — durable-cloud-edits — attempt 3

## Status
done

## Delivered
- A1 ✅ Pending local upsert/delete wins stale refresh and same-item conflict; unrelated remote retained. Fresh wrapper suites 19/17 PASS; R1 three identities PASS; protected F1 dictionary/prompts/workflows PASS.
- A2 ✅ Serialized workers, stale-save revision guard, partial/missing-record failure retention and fresh-read retry verified. R2 eighteen cases and R5 three same-item cases PASS; exact newest remote, two-save counts and pending clearance preserved.
- A3 ✅ Separate version-1 journal preserves add/edit/delete/order/rename across restart; unknown baseline/default adoption retained. Fresh journal inventory/execution 8/8 PASS; R3 four cases and protected F2 prompt/workflow migration retries PASS.
- A4 ✅ Journal-before-one-preference-commit wiring, remote origin, active-selection normalization and provider/secret preservation verified. Original six lifecycle tests freshly PASS; R5 stable original UUID, literal second edit and exact reconstructed pending state PASS.
- A5 ✅ Corrupt/future bytes preserved; unavailable journal disables cloud apply/write while retaining local edits; serialization-disabled flag survives restart. Generic diagnostics exclude private payloads. Journal keys/fields/version and preference/cloud schemas unchanged; no production changes in attempt3.
- A6 ✅ Failed subscription does not block read/retry; R4 three identities require independent fixed subscription and failure/pending diagnostics plus private-payload exclusion. Localization12 PASS; full root/shared tests, unchanged coverage and architecture freshly PASS. No new UI strings.

## Gate
Final independent `c-gate` session `ses_ec47b2fdeffeuGjbz6YW2jxCrS`; commands run sequentially from checkout root. No historical PASS substituted.

| check | command | exit | result |
|---|---|---:|---|
| build | `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| suite discovery | `swift test list \| grep -Fq 'CleanupLibraryCloudSyncTests'` | 0 | PASS |
| suite discovery | `swift test list \| grep -Fq 'DictationDictionaryCloudSyncTests'` | 0 | PASS |
| suite discovery | `swift test list \| grep -Fq 'CloudSyncJournalTests'` | 0 | PASS |
| suite discovery | `swift test list \| grep -Fq 'CloudSyncLifecycleStoreTests'` | 0 | PASS |
| suite discovery | `swift test list \| grep -Fq 'LocalizationTests'` | 0 | PASS |
| five suites | `swift test -Xswiftc -warnings-as-errors --filter 'CleanupLibraryCloudSyncTests\|DictationDictionaryCloudSyncTests\|CloudSyncJournalTests\|CloudSyncLifecycleStoreTests\|LocalizationTests'` | 0 | PASS |
| root tests | `swift test -Xswiftc -warnings-as-errors` | 0 | PASS |
| shared tests | `swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors` | 0 | PASS |
| coverage | `./Scripts/check-coverage.sh` | 0 | PASS |
| architecture | `./Scripts/check-architecture.sh` | 0 | PASS |

- Five suites: 63 executed, zero failures; cleanup19, dictionary17, journal8, lifecycle7, localization12. Ten `testM06R*` methods discovered/executed PASS; loop inventory31: R1=3, R2=18, R3=4, R4=3, R5=3. No inventory shrink.
- Root final log: `Executed 350 tests, with 0 failures (0 unexpected) in 0.895 (0.909) seconds`; core `Executed 69 tests, with 0 failures (0 unexpected) in 0.034 (0.036) seconds`; Swift Testing32/8 runs PASS.
- Shared final log: `Executed 82 tests, with 0 failures (0 unexpected) in 0.059 (0.062) seconds`; Swift Testing runs PASS. No combined Swift Testing total inferred; gate clarification did not consistently enumerate every component.
- Coverage: `Shared EntrevoixCore: 1282/1394 lines (91.97%, required: 85%)`; `Testable application logic: 2349/2750 lines (85.42%, required: 80%)`.
- Architecture: `Architecture boundaries verified.`
- Task4 G1–G14 freshly PASS before final milestone gate. Recovered task1 G1: `GATE_OK discovered=8 executed=8`; task2 G1: `GATE_OK executed=51`, G2/G3 PASS; task3 G1/G2 PASS, original six behaviors executed. F1/F2 five protected methods discovered/executed PASS; corrected A5 edit fixtures intact.

## Tasks
- `durable-journal` DONE — `.opencode/work/M06-durable-journal-r1/contract.md`. Saved genuine seven-case RED/reconstruction/review evidence retained under D008; exact saved artifacts inventoried; fresh eight-case gate PASS.
- `serialized-merge-workers` DONE — `.opencode/work/M06-serialized-merge-workers-r1/contract.md`. Saved behavioral RED and F1/F2 reproduction/FIX/three-lens clearance retained; fresh required28 plus all discovered51 CloudSync tests PASS; five F1/F2 regressions PASS.
- `mutation-and-origin-wiring` DONE — `.opencode/work/M06-mutation-and-origin-wiring/contract.md`. Saved four behavioral RED/two characterizations and review clearance retained; fresh original six tests PASS; added R5 separately included in full lifecycle/scoped gates.
- `race-restart-regressions` DONE — `.opencode/work/M06-race-restart-regressions-r1/contract.md`. Original contract read-only. Independent baseline seven methods PASS/three malformed-fixture methods FAIL/eight assertions; authorized bounded repair, independent G1–G14 and correctness/security/contract review clear. Ten methods/31 cases PASS.

## Deviations from spec
- D008 applied; same attempt3, exclusive `ms/M06` checkout/H03 retained. Tasks1–3 saved87fea0c artifacts matched before repair; no unnecessary reconstruction or replacement of valid regression/review evidence. Architect/conductor amendments and state preserved; no planning edits, commits, moves or resets.
- Existing task4 contract remains read-only; replacement carries original R1–R5/G1–G14. General-purpose `build` writer session `ses_ec48471c7ffeSfAr3oTrLBw04i` completed after verifying fixture-repair permission. Only `WorkerScenarios.r4` and `testM06R5` changed; final ownership diff26 insertions/8 deletions, no production/unrelated-test changes.
- R4 old oracle invented literal `save`; fixed exact messages `Cloud sync subscription failed.` and `Cloud sync failed; pending changes retained.` independently required. R5 old `[0]` fixture could select different prompt after callback reorder; original UUID now captured, both mutations/expected singleton resolve same identity. Literal second instructions/name, unrelated content, exact durable pending/revision/order/preferences/newest remote/two-save/clearance assertions retained. Expectations not derived from journal output.
- Characterization fixture failures not counted as behavioral RED. Earlier tasks' genuine RED and protected F1/F2 evidence unchanged. Serialized R1 schedule retained: blocked old fetch prevents publication; release then verify merge and single operation, rather than manufacture impossible publish-before-fetch-return schedule.
- Task3 G2 original whole-suite EXPECT six became literally impossible after authorized seventh R5 method. c-spec supplied filter for same original six names; EXPECT unchanged. Full seven-method lifecycle suite still executes in task4/milestone gates. No acceptance/test removed.
- Inherited task2 gate verifies XCTest discovery/stdout rather than unavailable Swift Testing xUnit artifact; frozen28 required methods and all discovered cases still mandatory. No acceptance weakening.
- Mutation/property tooling absent: informational HARDEN SKIPPED for `swift-mutants`/`hypothesis`; no dependencies installed. Deterministic controlled-continuation race tests executed.
- Repair reviews sequential: correctness `ses_ec47e0514ffeZnnfyeivZ0WeTh`, security `ses_ec47d3615ffe2SHidHFQd2nEWY`, contract `ses_ec47ca0eeffeb88vKAU5kh44BY`. All `FINDINGS: none`; correctness/security supplied detailed stable-ID/non-tautological-oracle/privacy clearance. Contract lens returned findings-only format on evidence follow-up; no extra claims inferred. Task4 raised0/confirmed0/refuted0; retained task2 F1/F2 fixed2.
- Async repair completion received/read from existing session; no duplicate repair dispatched. Malformed gate outputs corrected before ledger copy; final suite counts use fresh logs, not earlier summaries.

## Escalations
- None.

## Follow-ups
- Conductor alone advances execution state; L1 independently reruns milestone gates before acceptance.
- Live cross-device CloudKit validation and app assembly not authorized/run. No live services or real credentials used. UserDefaults crash-flush durability remains platform limitation.
