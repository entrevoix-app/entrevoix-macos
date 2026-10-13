# M02 — safe-local-persistence

## Goal
F01/F02: temporary Keychain failure never erases credentials; older app never overwrites settings carrying newer schema.
Preference saving remains available even when secrets cannot be read.

## Scope
- In: Secret-read/write guards and retry with pending edits, version-header-first decode, targeted regressions.
- Out: Public SecretStoring API changes, Keychain backend redesign, provider UI refactor, preference schema bump, destructive reset, cloud journal implementation.

## Owns
- `Sources/Entrevoix/Presentation/Stores/PreferencesStore.swift`
- `Vendor/entrevoix-shared/Sources/EntrevoixAppleAdapters/UserDefaultsPreferencesStore.swift`
- `Tests/EntrevoixTests/App/PreferencesModelTests.swift`
- `Tests/EntrevoixTests/Infrastructure/PersistenceAndLoggingTests.swift`
- `Vendor/entrevoix-shared/Tests/EntrevoixAdapterAPITests/PreferencesPersistenceTests.swift`

## Interfaces
- Provides: I-LOCAL-PREFERENCES (ROADMAP), exact existing methods plus read-failure enum case from M01.
- Consumes: None; SecretStoring/PreferencesStoring exported contracts unchanged. Depends M01 gates/scaffolds.

## Tasks
1. `guard-secret-map` — Add regression before fix: configured IDs A/B exist, read throws, later flush succeeds at backend; assert no save/delete occurs until successful read. Replace `try? ... ?? [:]` with explicit read success/failure state and `.keychainReadFailed`. Preference writes never trigger destructive secret save under failed-read state. Track only explicit pending secret edits separately; full-map write requires successful load. On later persistence attempt, retry read for complete current catalogue and migration IDs, merge loaded secrets + remembered user edits (including deliberate empty key), then save. Failed retry retains pending edits and safe error. Provider deletion returns false without loaded map/confirmed save; no catalogue deletion authorized. Preserve UUID migration-copy behavior and unselected configured keys. Do not expose secret values in test output/logs.
2. `header-first-settings` — Before full AppPreferences decode, decode small schema-version header. If valid version > current, return `.incompatible` without recovery-copy/default rewrite, even when remainder contains unknown enums/changed field types. Older/missing version continues existing migration/decoding path. Malformed current schema keeps existing best-effort recovery behavior; do not redesign recovery here. Regression input: future version plus unknown triggerMode, outputMode/provider kind and changed field type; persisted bytes identical afterward. Test current/legacy/default/corrupt settings continue established behavior.
3. `retry-and-independence-tests` — Deterministic local fakes, isolated UserDefaults suites/temp recovery paths. Cover initial failure → repeated failure → successful reread/write preserving A/B; edit C while read unavailable then recover; empty key deletion only after complete read; failed removal leaves catalogue decision false; preferences-only edits/flush save preferences despite secret error. Add shared adapter API tests for future header protection so canonical consolidation retains them. No shared test-support changes; fixtures local to owned test files.

## Acceptance
- A1. PreferencesStoreTests reproduces failed-read+flush case with zero secret saves; retry success preserves configured unedited secrets and explicit pending edits, retry failure preserves pending state/error.
- A2. Preference writes pass independently of secret read/save failures; removeProviderSecret failure returns false and never saves partial map. Existing migration-copy and debounced-write tests pass.
- A3. PreferencesPersistenceTests and root persistence regressions reject future settings containing unknown/changed fields; original UserDefaults bytes unchanged and no recovery-default overwrite.
- A4. Current corrupt settings recovery, schema/default migration and public preference APIs unchanged. Full root/shared tests plus repaired coverage pass; no new schema/dependency.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'PreferencesStoreTests|PersistenceAndLoggingTests'
swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors --filter PreferencesPersistenceTests
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: complete-map safety requires exported SecretStoring signature change, data/schema migration, secret UI outside Owns, or unsupported UserDefaults failure semantics. Never replace failed read with empty success. H02 approval required before execution.
