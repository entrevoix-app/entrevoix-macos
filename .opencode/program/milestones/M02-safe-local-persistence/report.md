# M02 — safe-local-persistence

## Status
done

## Delivered
- ✅ A1 — Failed reads block full-map saves; repeated retry preserves A/B, third-provider edit C, empty-key intent and pending edits after failed save. `Tests/EntrevoixTests/App/PreferencesModelTests.swift:8,35,62,98,163,179,205`; 16 PreferencesStoreTests PASS. Six task1 regressions initially RED; five task3 regressions baseline replay RED, restored source GREEN.
- ✅ A2 — Preferences persist despite secret read/save errors; failed removal returns false without partial-map save/catalogue authorization. Migration-copy and debounce retained. `Tests/EntrevoixTests/App/PreferencesModelTests.swift:129,229,251,275,308,333`; final root scoped command: `Executed 26 tests, with 0 failures (0 unexpected)`.
- ✅ A3 — Header-first guard rejects future schema with unknown trigger/output/provider enums or changed Boolean type; original preferences/recovery bytes unchanged. Root `Tests/EntrevoixTests/Infrastructure/PersistenceAndLoggingTests.swift:190`; shared `Vendor/entrevoix-shared/Tests/EntrevoixAdapterAPITests/PreferencesPersistenceTests.swift:103`; both future matrices initially RED, final scoped suites PASS.
- ✅ A4 — Current/missing/null/legacy schema, corrupt recovery, fresh defaults/save/reset retained; public APIs/schema/dependencies unchanged. Root persistence tests `:8,41,77`; shared persistence tests `:9,42,77`. Full root/shared test ledger G7/G8 exit 0; final coverage 90.14% core / 83.98% selected application, thresholds unchanged 85%/80%.

## Gate
Final independent c-gate MILESTONE GATE:

| command | exit | result |
|---------|------|--------|
| `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| `swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors` | 0 | PASS |
| `swift test -Xswiftc -warnings-as-errors --filter 'PreferencesStoreTests\|PersistenceAndLoggingTests'` | 0 | PASS |
| `swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors --filter PreferencesPersistenceTests` | 0 | PASS |
| `./Scripts/check-coverage.sh` | 0 | PASS |
| `./Scripts/check-architecture.sh` | 0 | PASS |

Filter pipe escaped for Markdown only; actual CHECK `--filter 'PreferencesStoreTests|PersistenceAndLoggingTests'`.

Verbatim final evidence:
- `Executed 26 tests, with 0 failures (0 unexpected)`
- `✔ Suite PreferencesPersistenceTests passed after 0.017 seconds.`
- `Shared EntrevoixCore: 1225/1359 lines (90.14%, required: 85%)`
- `Testable application logic: 2270/2703 lines (83.98%, required: 80%)`
- `Architecture boundaries verified.`

Additional full-suite ledger evidence: `.opencode/work/M02-retry-and-independence-tests/contract.md` G7/G8 PASS, exit 0, both root/shared full test commands. All nine final task3 rows PASS.

## Tasks
- `guard-secret-map` — DONE; full harness. Explicit successful-load guard, pending-edit merge, catalogue/migration reread, confirmed deletion; two ledger rows PASS.
- `header-first-settings` — DONE; full harness. Private schema header before full decode; root/shared future and compatibility matrices; three ledger rows PASS.
- `retry-and-independence-tests` — DONE; full harness. Five extra matrix regressions, third-provider fixture, full root/shared verification and milestone commands; nine ledger rows PASS.
- Nine lens reviews total: findings raised 0, confirmed 0, refuted 0; REFUTE/FIX unnecessary. Final source paths all inside Owns. Pre-existing L1 `.opencode/program/state.yaml` change preserved untouched.

## Deviations from spec
- Task2 creates shared future-header suite originally also listed task3; task3 reuses it instead of duplicating tests. Three tasks retained, sequential.
- c-testwright wrote RED task2 future regressions; c-impl added unchanged-behavior compatibility checks A2–A5 because testwright red-only instruction prevented baseline-PASS compatibility additions. Regression oracle unchanged.
- Task3 follows task1 implementation per spec order. To prove added tests non-hollow, c-impl backed up fixed owned source, replayed exact pre-M02 HEAD source, c-gate confirmed all five new tests RED (`Executed 5 tests, with 36 failures (0 unexpected) in 0.026 (0.027) seconds`), then c-impl restored exact fixed snapshot before GREEN gates. SHA-256 `bb6fd9b1454432d226c409e0d4783d57e132ee6f0278d49d85001d2599312ef6` verified. No final production changes from replay.
- Interpret “edit C” as third configured provider UUID; stronger coverage preserves unedited A/B. Empty-key deletion checks safe complete-map empty payload; existing Keychain adapter retains physical deletion behavior.
- Mutation/property hardening SKIPPED: existing Swift tooling absent; no dependency added. Baseline replay recorded separately, not claimed as mutation testing.

## Escalations
- None.

## Follow-ups
- L1 independently reruns milestone commands before acceptance.
- Live Keychain/login/cloud/macOS integration and app assembly not run, per approval boundaries. Automated isolated fakes/UserDefaults fixtures only; real-service behavior not freshly verified.
- No commits, schema/dependency changes, or planning-document edits. Mutation/property tooling remains unavailable.
