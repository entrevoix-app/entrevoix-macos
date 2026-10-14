# M03 — confirmed-cloud-storage

## Status
done

## Delivered
- ✅ A1 — Complete cleanup-library pages, final marker, tombstones, malformed/failed records, late-page errors, duplicate UUIDs and cancellation; no partial seeding. `Tests/EntrevoixTests/Adapters/CloudKitCleanupLibraryStoreTests.swift:10-161`; final scoped gate PASS.
- ✅ A2 — Independent complete dictionary reads, marker/tombstone handling, normalized deduplicated terms, failure/cancellation propagation. `Tests/EntrevoixTests/Adapters/CloudKitDictationDictionaryStoreTests.swift:11-88`; final scoped gate PASS.
- ✅ A3 — Both stores reject failed/missing expected marker/live/tombstone results; complete saves return. 401-record fixtures confirm `[200,200,1]` batches, second-batch abort and same-ID retry without duplicates. Cleanup tests `:164-215`; dictionary tests `:91-129`; final scoped gate PASS.
- ✅ A4 — Prompt/workflow content OR index diff; adversarial UUID `[A,B]→[B,C]`, pure reorder, middle deletion, content/noop roundtrips. Exact schema fields/IDs retained; dictionary order behavior unchanged. Cleanup tests `:218-283`, dictionary roundtrip helper `Tests/EntrevoixTests/Adapters/CloudKitDictationDictionaryStoreTests.swift:172-199`; final scoped gate PASS.
- ✅ A5 — Existing wrappers included in 29 passing scoped tests; root/shared builds/tests passed task ledgers. Final coverage core 90.14% ≥85%, selected application 83.98% ≥80%; architecture PASS. Fake operations only; frozen I-CONFIRMED-CLOUD signatures unchanged.

## Gate
Final independent c-gate dispatch, commands run in order; all exit 0:

| command | exit | result |
|---|---:|---|
| `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| `swift test -Xswiftc -warnings-as-errors --filter 'CloudKitCleanupLibraryStoreTests\|CloudKitDictationDictionaryStoreTests\|CleanupLibraryCloudSyncTests\|DictationDictionaryCloudSyncTests'` | 0 | PASS |
| `./Scripts/check-coverage.sh` | 0 | PASS |
| `./Scripts/check-architecture.sh` | 0 | PASS |

Scoped tests: 29 executed, 0 failures.
Coverage summaries: `Shared EntrevoixCore: 1225/1359 lines (90.14%, required: 85%)`; `Testable application logic: 2270/2703 lines (83.98%, required: 80%)`.
Architecture evidence: `Architecture boundaries verified.`
Table pipes escaped only for Markdown; executable scoped command:
```sh
swift test -Xswiftc -warnings-as-errors --filter 'CloudKitCleanupLibraryStoreTests|CloudKitDictationDictionaryStoreTests|CleanupLibraryCloudSyncTests|DictationDictionaryCloudSyncTests'
```

## Tasks
- `complete-query-pages` — DONE; `.opencode/work/M03-complete-query-pages/contract.md`. Actual cursor-backed continuation seam, strict complete decoding, cancellation checks. F1 correctness confirmed by fake legacy lookup cancellation, fixed with regression; scoped three-lens re-review clear.
- `confirmed-record-writes` — DONE; `.opencode/work/M03-confirmed-record-writes/contract.md`. Shared operation-local batching/confirmation helper; every expected ID checked; no automatic retry/atomicity promise. Three lenses clear.
- `ordered-library-diff` — DONE; `.opencode/work/M03-ordered-library-diff/contract.md`. Index-aware prompt/workflow writes, exact fake-server reconstruction. Contract F1 test-repair chronology claim refuted: unchanged oracle rejects altered payload, array order, record order, IDs and invalid JSON.
- Findings total: 2 raised, 1 confirmed/fixed, 1 refuted; no unresolved findings.

## Deviations from spec
- No task merges/splits, production scope expansion, interface/schema/dependency changes. All code/tests within five Owns paths. Pre-existing L1 `.opencode/program/state.yaml` modification preserved untouched.
- Task1 red-first missing-seam tests used temporary compile flag fallback assertions; active fake-operation behavior subsequently verified independently. Actor-isolated continuation fixture repaired without changing assertions.
- Task2 cleanup live-result check used separate `replacing: nil` fixture before task3 index fix; original replacement fixture emitted no live records. Task3 subsequently tightened shifted-survivor requirement; intent unchanged.
- Task3 intermittent JSON-byte equality fixture repaired through semantic JSON comparison; complete field/record/order/payload assertions retained. c-gate validated original missing-record/reconstructed-order red evidence; refuter independently verified corruption still rejected.
- Gate ledger normalization: escaped regex selected zero tests once; corrected task1 filter to `CloudKit`, rerun 14 tests PASS. Final exact milestone regex executed raw, 29 tests PASS. Coverage EXPECT corrected to actual script output. Raw build log capture bypassed summarized tool output.
- Mutation/property tooling absent; HARDEN rows SKIPPED each task, no dependencies installed. Functional ledger rows all PASS.

## Escalations
None.

## Follow-ups
- M06 owns durable pending journal/merge orchestration; existing wrapper catches intentionally unchanged.
- No real CloudKit account, cross-device validation, login or app assembly performed, per approved scope. Partial server writes remain possible; unchanged IDs and confirmed retry tests provide idempotent recovery, not atomicity.
