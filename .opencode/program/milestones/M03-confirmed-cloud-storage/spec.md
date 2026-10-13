# M03 — confirmed-cloud-storage

## Goal
F08/F09/F11: CloudKit returns complete libraries, confirms every write, and preserves requested prompt/workflow order.
No partial page/save becomes authoritative snapshot.

## Scope
- In: Complete cursor traversal, per-record result validation, order-aware diffs, adapter-local test seam, safe batching for same query/save.
- Out: Sync orchestration/journal (M06), cloud schema/record-ID changes, tombstone deletion, live account tests, generic database framework.

## Owns
- `Sources/Entrevoix/Adapters/Persistence/CleanupLibraryCloudSync.swift`
- `Sources/Entrevoix/Adapters/Persistence/DictationDictionaryCloudSync.swift`
- `Sources/Entrevoix/Adapters/Persistence/CloudKitRecordAccess.swift`
- `Tests/EntrevoixTests/Adapters/CloudKitCleanupLibraryStoreTests.swift`
- `Tests/EntrevoixTests/Adapters/CloudKitDictationDictionaryStoreTests.swift`

## Interfaces
- Provides: I-CONFIRMED-CLOUD (ROADMAP), signatures unchanged; strengthened confirmation semantics.
- Consumes: M01 declarations/gates. Current orchestration intentionally remains old behavior until dependent M06, never widen changes to it except needed store call wiring.

## Tasks
1. `complete-query-pages` — Inject narrow adapter-local CloudKit operation access in CloudKitRecordAccess.swift; avoid application-layer port/new target. Retain normal CKDatabase initializer/production behavior. Follow `CKQueryOperation.Cursor` from first query through every page; collect marker/tombstones/order/payload before constructing result. Record failure, malformed live payload, or failed later page throws; no partial callback/default bootstrap. Nil means marker absent after complete read only. Both library and dictionary paths tested with marker last page, tombstone-only early pages, >one page of records, missing marker, late error, canceled page. Validate duplicate decoded UUIDs rather than trapping with unique-key dictionaries; corrupt input throws safe adapter error, not invented deletion.
2. `confirmed-record-writes` — For both stores inspect modifyRecords per-record Result dictionaries, including marker/item/tombstone; missing expected ID or any failure throws even if operation itself succeeded. Batch only if required by CloudKit limits, at most 200 records per operation; any failed batch aborts acknowledgment. Partial server writes are retryable/idempotent under unchanged IDs and `.allKeys`; do not promise atomicity. Preserve all existing record types/container/subscription identifiers and legacy bootstrap. Tests inject marker success + item/tombstone failure, omitted result, operation failure and success; ensure method throws on each incomplete save. Record safe counts/status only, no payload logging.
3. `ordered-library-diff` — Diff prompt/workflow content AND previous index. Cases `[A,B] -> [B,C]` (B UUID sorts after C), reorder-only and middle deletion update surviving shifted records. Preserve dictionary's order-aware behavior and UUID/term tie-break. Tests inspect generated CKRecord order fields and reconstruct same ordered snapshot; no real CloudKit. No duplicate-helper abstraction beyond operation seam actually needed by both stores.

## Acceptance
- A1. CloudKitCleanupLibraryStoreTests proves all pages scanned, final-page marker recognized, failed page/record/decode throws, no partial snapshot/accidental seeding after failure.
- A2. CloudKitDictationDictionaryStoreTests independently proves all-page marker/tombstone/term handling and failure propagation; normalized terms remain stable/deduplicated.
- A3. Both test suites fail a save for any failed or missing expected record result; successful complete save returns; >200-record fixture writes bounded batches and retry completes same IDs without duplicate items.
- A4. Prompt/workflow reorder/delete/add round-trip reproduces intended `[B,C]` regardless UUID lexicographic order; unchanged item at changed index emitted. Container, record types, IDs, payload/order/tombstone keys and legacy migration unchanged.
- A5. Existing cloud-sync wrapper tests continue passing; no production network/account required. Full root/shared coverage and architecture pass.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'CloudKitCleanupLibraryStoreTests|CloudKitDictationDictionaryStoreTests|CleanupLibraryCloudSyncTests|DictationDictionaryCloudSyncTests'
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: CloudKit operation seam cannot test required per-record/cursor failures, changing public/shared contract/schema needed, or any change needs remote production data. Never weaken all-pages/all-record acceptance. H02 before wave.
