# Roadmap

Frozen under D001. Audit numbering retained below; files/specs contain every execution requirement. Ownership includes only listed paths; dependencies also serialize later ownership of same files.

## Milestones

| ID  | Slug       | Depends on | Wave | Owns (paths)            | Tasks |
|-----|------------|------------|------|-------------------------|-------|
| M01 | foundation | — | 1 | `.gitignore`, `Package.swift`, `Scripts/check-coverage.sh`, `Scripts/coverage-report.py`, `Scripts/test-coverage.py`, `.github/workflows/ci.yml`, `Sources/Entrevoix/Adapters/Persistence/CloudSyncContracts.swift`, `Sources/Entrevoix/Adapters/Persistence/CleanupLibraryCloudSync.swift`, `Sources/Entrevoix/Adapters/Persistence/DictationDictionaryCloudSync.swift`, `Sources/Entrevoix/Presentation/Stores/PreferencesStore.swift`, `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/DictationCoordinator.swift`, `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/ConnectionTestCoordinator.swift`, `Tests/EntrevoixTests/FoundationContractsTests.swift`, `.opencode/program/PROJECT.md`, `.opencode/program/DECISIONS.md`, `.opencode/program/ROADMAP.md`, `.opencode/program/milestones/*/spec.md` (planning paths: initial tracking/logged L1 amendments only; no L2/L3 edits) | 3 |
| M02 | safe-local-persistence | M01 | 2 | `Sources/Entrevoix/Presentation/Stores/PreferencesStore.swift`, `Vendor/entrevoix-shared/Sources/EntrevoixAppleAdapters/UserDefaultsPreferencesStore.swift`, `Tests/EntrevoixTests/App/PreferencesModelTests.swift`, `Tests/EntrevoixTests/Infrastructure/PersistenceAndLoggingTests.swift`, `Vendor/entrevoix-shared/Tests/EntrevoixAdapterAPITests/PreferencesPersistenceTests.swift` | 3 |
| M03 | confirmed-cloud-storage | M01 | 2 | `Sources/Entrevoix/Adapters/Persistence/CleanupLibraryCloudSync.swift`, `Sources/Entrevoix/Adapters/Persistence/DictationDictionaryCloudSync.swift`, `Sources/Entrevoix/Adapters/Persistence/CloudKitRecordAccess.swift`, `Tests/EntrevoixTests/Adapters/CloudKitCleanupLibraryStoreTests.swift`, `Tests/EntrevoixTests/Adapters/CloudKitDictationDictionaryStoreTests.swift` | 3 |
| M04 | isolated-session-lifecycle | M01 | 2 | `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/DictationCoordinator.swift`, `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/ConnectionTestCoordinator.swift`, `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Application/DictationCoordinatorTests.swift`, `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Application/ConnectionTestCoordinatorTests.swift`, `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Support/TestSupport.swift`, `Tests/EntrevoixCoreTests/Application/DictationCoordinatorTests.swift`, `Tests/EntrevoixCoreTests/Support/TestSupport.swift`, `Tests/EntrevoixTests/Features/ConnectionTestCoordinatorTests.swift` | 3 |
| M05 | safe-delivery-oauth | M01 | 2 | `Sources/Entrevoix/Adapters/Delivery/TextDelivery.swift`, `Sources/Entrevoix/Adapters/Codex/CodexOAuth.swift`, `Tests/EntrevoixTests/Infrastructure/TextDeliveryTests.swift`, `Tests/EntrevoixTests/Infrastructure/CodexOAuthTests.swift` | 3 |
| M06 | durable-cloud-edits | M02, M03 | 3 | `Sources/Entrevoix/Adapters/Persistence/CleanupLibraryCloudSync.swift`, `Sources/Entrevoix/Adapters/Persistence/DictationDictionaryCloudSync.swift`, `Sources/Entrevoix/Adapters/Persistence/CloudSyncJournal.swift`, `Sources/Entrevoix/Presentation/Stores/CloudSyncLifecycleStore.swift`, `Sources/Entrevoix/Presentation/Stores/PromptLibraryStore.swift`, `Sources/Entrevoix/Presentation/Stores/AppStore.swift`, `Sources/Entrevoix/Presentation/Stores/AppStoreFactory.swift`, `Sources/Entrevoix/Presentation/Stores/AppStoreDependencies.swift`, `Sources/Entrevoix/App/CompositionRoot.swift`, `Sources/Entrevoix/Resources/Localizable.xcstrings`, `Tests/EntrevoixTests/Adapters/CleanupLibraryCloudSyncTests.swift`, `Tests/EntrevoixTests/Adapters/DictationDictionaryCloudSyncTests.swift`, `Tests/EntrevoixTests/Adapters/CloudSyncJournalTests.swift`, `Tests/EntrevoixTests/App/CloudSyncLifecycleStoreTests.swift`, `Tests/EntrevoixTests/App/LocalizationTests.swift`, `.opencode/program/DECISIONS.md`, `.opencode/program/ROADMAP.md`, `.opencode/program/milestones/M06-durable-cloud-edits/spec.md` (planning paths: tracking logged L1 D007–D009 amendments only; no L2/L3 edits) | 4 |
| M07 | frozen-stop-bounded-logs | M04 | 3 | `Sources/Entrevoix/Presentation/Stores/DictationStore.swift`, `Sources/Entrevoix/Presentation/Stores/ConnectionTestStore.swift`, `Sources/Entrevoix/Presentation/Features/Logs/AppLogStore.swift`, `Tests/EntrevoixTests/App/AppStoreTests.swift`, `Tests/EntrevoixTests/App/FrozenStopTests.swift`, `Tests/EntrevoixTests/Features/AppLogStoreTests.swift` | 3 |
| M08 | lean-internal-code | M05, M06, M07 | 4 | `Sources/Entrevoix/Adapters/Audio/AudioRecorder.swift`, `Sources/Entrevoix/Adapters/Audio/CoreAudioInputDeviceCatalog.swift`, `Sources/Entrevoix/Presentation/Stores/AppStore.swift`, `Sources/Entrevoix/Presentation/Features/**`, `Tests/EntrevoixTests/**` | 3 |
| M09 | canonical-tests-docs | M08 | 5 | `Package.swift`, `.github/workflows/ci.yml`, `.github/workflows/release.yml`, `Scripts/check-coverage.sh`, `Scripts/coverage-report.py`, `Scripts/test-coverage.py`, `Tests/EntrevoixCoreTests/**`, `Vendor/entrevoix-shared/Tests/**`, `Tests/EntrevoixTests/FoundationContractsTests.swift`, `Scripts/check-test-parity.py`, `README.md`, `AGENTS.md`, `TECHNICAL_PLAN.md`, `THIRD_PARTY_NOTICES.md`, `docs/**`, `Vendor/entrevoix-shared/README.md` | 4 |

Planning-path ownership exception (D006): M01 may carry approved L1-written documents into initial tracking and include logged L1 architect amendments. Conductor verifies planning-file content changes against approved planning or logged L1 amendments; unexplained changes still escalate. L1 remains sole content writer; L2/L3 must not edit these files. This allowance excludes `state.yaml` and `milestones/*/report.md`. `state.yaml` remains conductor-owned on-disk execution truth; saved branch copies must not overwrite it. Reports retain their existing L2 writer rule. `.opencode/work/**` stays ignored. No later milestone gains planning-file edit permission.

M06 tracking-only exception (D009): its three listed planning paths may carry logged L1 D007/D008 recovery amendments and D009 reconciliation on `ms/M06`, analogous to D006, only after conductor verifies provenance/content against those decisions. No L2/L3 content-edit permission; no allowance for other planning files, execution state or reports. Reconcile tracking and independently verify completed attempt 3 without implementation redispatch or attempt increment: pending is verification-only here, not a request for a fourth run. Report remains done; conductor checks ownership/provenance, reruns all eleven unchanged gates on reconciled candidate before gated, then merges and reruns gates on main with artifact-leak checks. Attempts=3/max_attempts=3, branch/start metadata, exclusive checkout and H03 retained. Any unexplained change or failed check still blocks.

Coverage of approved work:
- F01 Keychain read/write safety → M02; F02 future-schema protection → M02.
- F03 stale cloud/unsaved edits → M06; F04 unknown-focus paste → M05; F05 duplicate OAuth callback → M05.
- F06 stale session cleanup → M04; F07 provider-removal stop/watchdog → M07.
- F08 all-page cloud reads → M03; F09 per-record write confirmation → M03; F10 coverage gate → M01, compatibility re-gate M09.
- F11 cloud order → M03; F12 bounded logs → M07; F13 unused engine reuse → M08.
- Broader cleanup: duplicated redirect policy → M05 using existing SafeNetworkSession; duplicate Core Audio lookup and AppStore forwarding → M08; equivalent tests and current docs → M09.

## Shared interfaces

Existing production contracts remain implemented during foundation; M01 relocates cloud declarations and adds compile-only/test-fixture scaffolds for existing interfaces. It never replaces working production behavior with a stub. New no-argument stop overloads are uncalled placeholders until M04; M01 tests only callability at idle, never placeholder behavior. No consumer of new stop overloads before M04 merges.

### I-CONFIRMED-CLOUD
- Location: `Sources/Entrevoix/Adapters/Persistence/CloudSyncContracts.swift`; concrete implementations remain in `CleanupLibraryCloudSync.swift` and `DictationDictionaryCloudSync.swift`.
- Stubbed by: M01 · Implemented by: M03 · Consumed by: M06
- Signature:
  ```swift
  @MainActor protocol CleanupLibraryCloudStoring {
      func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary
      func fetchLibrary() async throws -> CleanupLibrary?
      func saveLibrary(_ library: CleanupLibrary, replacing previousLibrary: CleanupLibrary?) async throws
      func ensureSubscription(id: String) async throws
  }
  @MainActor protocol DictationDictionaryCloudStoring {
      func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String]
      func fetchTerms() async throws -> [String]?
      func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws
      func ensureSubscription(id: String) async throws
  }
  ```
- Semantics: fetch returns nil only after complete read establishes no marker; any record/page/decode failure throws, never returns partial snapshot. Save returns only after every expected record confirmed successful; missing result is failure. Replacing argument is fresh confirmed remote snapshot after M06 merge, not stale local desired state; deletion affects only IDs absent from merged desired state. Subscription failure is separate from authoritative fetch/save; M06 retains pending edits when unavailable.

### I-FROZEN-STOP
- Location: `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/DictationCoordinator.swift`, `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/ConnectionTestCoordinator.swift`.
- Stubbed by: M01 · Implemented by: M04 · Consumed by: M07
- Signature:
  ```swift
  // Members of existing @MainActor public final classes.
  // DictationCoordinator:
  public func stopRecording()
  public func stopRecording(request: DictationRequest)
  // ConnectionTestCoordinator:
  public func finish()
  public func finish(request: TranscriptionRequest)
  ```
- Semantics: no-argument overload uses request frozen at start; idle call no-op. Request-taking overload preserved and delegates to same implementation, frozen request wins over supplied request. If legacy caller started without request, supplied stop/finish request remains fallback. No-argument call after requestless legacy start stops/cancels audio safely and reports existing typed unavailable/invalid-configuration failure; cannot leave capture running. Session completion scoped to captured session ID and lease. M07 never reconstructs request on stop.

### I-LOCAL-PREFERENCES
- Location: `Sources/Entrevoix/Presentation/Stores/PreferencesStore.swift`.
- Stubbed by: M01 · Implemented by: M02 · Consumed by: M06
- Signature:
  ```swift
  enum PreferencesPersistencePolicy: Sendable { case immediate, debounced }
  enum PreferencesPersistenceError: Error, Equatable {
      case keychainReadFailed
      case keychainSaveFailed
  }
  // Members of existing @MainActor @Observable final class PreferencesStore:
  private(set) var preferences: AppPreferences
  private(set) var providerSecrets: [UUID: String]
  private(set) var persistenceError: PreferencesPersistenceError?
  func update(_ newPreferences: AppPreferences, to policy: PreferencesPersistencePolicy = .debounced)
  func apiKey(for identifier: ProviderIdentifier?) -> String
  func setAPIKey(_ value: String, for identifier: ProviderIdentifier?, to policy: PreferencesPersistencePolicy = .debounced)
  func removeProviderSecret(_ id: UUID) -> Bool
  func flushPendingWrites()
  func savePreferencesImmediately()
  func saveSecretsImmediately()
  ```
- Semantics: preferences writes independent of failed secret read; never save complete secret map until read succeeded. M06 edits only library/dictionary preference fields and never reads/writes provider secrets. M01 adds read-error enum case but leaves behavior implementation to M02; fixture checks no behavior assumptions.

### I-FEATURE-ACCESS
- Location: `Sources/Entrevoix/Presentation/Stores/AppStore.swift`, `DictationStore.swift`, `ConnectionTestStore.swift`; existing ProviderStore/PromptLibraryStore retain their exact APIs.
- Stubbed by: M01 · Implemented by: M07 · Consumed by: M08
- Signature:
  ```swift
  // Existing @MainActor @Observable AppStore owns references once:
  let dictationSession: DictationStore
  let connectionTestStore: ConnectionTestStore
  let providerStore: ProviderStore
  let promptLibrary: PromptLibraryStore
  let preferencesModel: PreferencesStore
  // Existing @MainActor @Observable DictationStore:
  var state: DictationState { get }
  var mode: TriggerMode { get }
  var lastAudioURL: URL? { get }
  var lastTranscript: String? { get }
  func setMode(_ newMode: TriggerMode)
  func handleKeyDown()
  func handleKeyUp()
  func handleEscape()
  func startRecording()
  func stopRecording()
  func cancelRecording()
  func deleteLastCapture()
  func copyTranscript()
  func deliverTranscript()
  // Existing @MainActor @Observable ConnectionTestStore:
  var state: ConnectionTestState { get }
  func start()
  func finish()
  func cancel()
  func copyTestText()
  func pasteTestText()
  ```
- Semantics: feature Stores preserve same single-owner observation, validation, hotkey/permission/feedback behavior; M08 migrates view/test callers from pure AppStore forwarding to these references. ProviderStore and PromptLibraryStore pass-through removals use exact existing counterpart names enumerated in M08 spec; methods with app-wide business logic remain AppStore-owned. M01 compile-only fixture references existing Store properties, no new façade or registration.

### I-COVERAGE-REPORT
- Location: `Scripts/coverage-report.py`, `Scripts/test-coverage.py`, `Scripts/check-coverage.sh`.
- Stubbed by: M01 · Implemented by: M01 · Consumed by: M09
- Signature:
  ```text
  python3 Scripts/coverage-report.py --report <LLVM-export.json> [--report <LLVM-export.json> ...] --repository-root <absolute-repository-root>
  python3 Scripts/test-coverage.py
  ./Scripts/check-coverage.sh
  ```
- Input: LLVM `llvm-cov export` JSON files from current root/shared build executions; each report contains `data[].files[]` source coverage mappings/segments. All data objects processed, not only data[0]. Reject malformed/missing reports and active build artifacts outside approved root/vendor `.build/` coverage context in shell collector. Standalone fixture collector may receive temporary reports outside build directory; repository-root controls source selection, not fixture report path.
- Output: exit 0 only for nonempty core/application groups and >=85%/>=80% unique executable-line coverage; safe summary lines start `Shared EntrevoixCore:` and `Testable application logic:`. Exit nonzero on invalid input, empty group or failed threshold. Source identities canonical repository paths; union covered/executable line sets across duplicate reports, no duplicate-summary summing. M01 first creates callable CLI scaffold then implements it in same foundation task; behavior tests apply only to completed tooling, never placeholder.
- Preservation: M09 may change active test-target collection for consolidation but not collector CLI, line-union semantics, groups or thresholds. M09 depends transitively on M01; public tool interface change escalates.

No new interface for journal internals: journal implementation and callers all owned by M06. No interface for adapter-local CloudKit read/write test seam: implementation and tests all owned by M03. No new generic sync or hardware layer.

## Human checkpoints

- H01 after wave 1: approve repaired coverage evidence, full toolchain/prerequisite checks, no artifact leaks, and callable contract scaffolds. No live services.
- H02 before wave 2: approve local-persistence safeguards and OAuth/focus cases. This wave touches credential/auth handling and preference downgrade behavior. Automated tests only; no real Keychain writes or login.
- H03 before wave 3: approve first-adoption and local-wins cloud policy plus separate journal format; wave touches durable sync metadata. Use fixtures only until explicit test-account permission.
- H04 before wave 4: approve first interactive validation of completed fixes. App assembly terminates running Entrevoix; request approval before command. Check provider removal/stop/watchdog, cancel/restart indicator, unknown/secure/native/web fields, OAuth callbacks. Cross-device CloudKit only on approved test account. No production edits.
- H05 during wave 5 after M09 automated gates, before final packaging gate and wave completion: approve canonical-test parity/coverage, corrected docs, final CI-only app assembly and bundle verification. Assembly approval cannot wait until milestone is already gated. No release publishing. Signed/live validation not completed remains explicit residual risk, never claimed passed.

Phase 7 consistency review (2026-10-13; plan checks only, not implementation verification):
1. ✅ Dependency graph acyclic; all Depends on IDs exist. Deterministic lint passed.
2. ✅ Waves follow dependency maximum: M01=1; M02–M05=2; M06–M07=3; M08=4; M09=5.
3. ✅ Same-wave Owns disjoint, including M06/M07 test/source files. Later overlapping ownership serialized transitively; root configs/tooling M01 then M09.
4. ✅ Five named interfaces have one implementer, named consumers, M01 scaffolds; existing working implementations preserved instead of replaced. Completed M01 tooling tested as behavior, never as placeholder.
5. ✅ Every named consumer depends transitively on implementer; M06 changes only existing app reference wiring, no parallel M07 behavior dependency. M08 local-preferences consumption ordered through M06.
6. ✅ Every milestone has 3–4 tasks (within 1–5), state max_attempts matches spec budget 3.
7. ✅ Acceptance maps to scoped suites, fixture/parity/docs checks, coverage/architecture/build gates, explicit Git checks or approved bundle verification. Manual live results cannot be inferred from unit gates.
8. ✅ Every gate uses PROJECT Stack tooling; M01 creates coverage commands, M09 creates parity/docs checks before its own gates. No manual exports, real account, release credential or new dependency required by automated gates.
9. ✅ Frozen request, session lease, confirmed snapshot, pending edit, journal, tombstone and canonical test used consistently; conflict policy explicit for upsert/delete/order/initial baseline.
10. ✅ Specs honor scope/platform/privacy/API/coverage constraints. No cloud schema/public shared removal, unique-test deletion, release publication or live account gate. Auth/persistence/packaging checkpoints precede sensitive actions.

No unanswered-question assumptions. Remaining execution limits: current toolchain/gates reverified by M01; live signed/TCC/OAuth/cross-device checks require later checkpoint approval. Explicit user review approval recorded in D001; plan frozen, all milestones pending, execution not started.

D006 affected-part consistency review (2026-10-14; plan checks only):
1. ✅ Dependencies unchanged; all IDs exist, graph acyclic.
2. ✅ Waves unchanged; M01 remains wave 1.
3. ✅ ROADMAP/M01 Owns match; added planning paths have no same-wave competitor. State/reports excluded; L1-only content writer preserved.
4. ✅ Five shared interfaces unchanged; implementers, consumers and scaffolds retained.
5. ✅ Interface-consumer dependencies unchanged.
6. ✅ M01 retains three tasks; all milestone task counts unchanged.
7. ✅ A1–A5 unchanged; ownership clarification removes false leak classification without exempting generated artifacts or unauthorized edits.
8. ✅ Gates and declared Stack tooling unchanged.
9. ✅ Glossary and product terminology unchanged.
10. ✅ Vision, Out of scope, Constraints and H01–H05 unchanged; no source/report edits or product behavior change.

D007 affected-part consistency review (2026-10-14; plan checks only, no implementation verification):
1. ✅ Dependencies unchanged; deterministic lint confirms acyclic graph and existing IDs.
2. ✅ Waves unchanged; M06 remains wave 3 after merged M02/M03.
3. ✅ M06 Owns unchanged and disjoint from same-wave M07; checkout reservation grants no additional path ownership.
4. ✅ Five shared interfaces unchanged; implementers/consumers/M01 scaffolds retained. Recovery uses journal internals, no new shared contract.
5. ✅ M06 still consumes only implemented I-CONFIRMED-CLOUD/M03 and I-LOCAL-PREFERENCES/M02; dependencies unchanged.
6. ✅ M06 retains four tasks; reconstruction/FIX/re-review repeats tasks 1–2, does not add tasks. Attempts=1 and max_attempts=3 retained; state coverage passes lint.
7. ✅ A1–A6 unchanged. Fresh regression/FIX/re-review includes F1/F2; suite discovery gates reject missing suites, full root/shared gates explicitly verify existing A6. Historical DONE/PASS rejected.
8. ✅ Added discovery/full-suite commands use PROJECT Stack SwiftPM/grep tooling; no dependency, service, secret or manual export added.
9. ✅ Confirmed snapshot, pending edit, journal, revision and remote origin retain existing meanings; historical report/contracts serve reconstruction only.
10. ✅ Vision, Out of scope, Constraints, schemas and H01–H05 unchanged; H03 approved retained. Explicit user reservation applied; amendment edits program documents/state only, not source/reports/worktrees. Live cloud/assembly still unauthorized.

D008 affected-part consistency review (2026-10-14; plan checks only, no implementation verification):
1. ✅ Dependencies unchanged; M06 follows existing M02/M03. Graph/ID checks rerun through plan lint.
2. ✅ Waves unchanged; M06 remains wave 3.
3. ✅ Milestone Owns unchanged/disjoint from M07; task-4 repair writer further limited to two already-owned test files.
4. ✅ Five shared interfaces and M01 scaffolds unchanged; no external journal interface introduced.
5. ✅ Implementer/consumer dependencies unchanged; no consumer re-gate from interface change needed.
6. ✅ Four M06 tasks retained; replacement task-4 contract not extra task. Attempts=2/max_attempts=3, branch/start metadata and H03 approval preserved.
7. ✅ A1–A6 and original R1–R5 criteria unchanged. Stable-ID fixture and generic-safe-diagnostic oracle repairs independently reviewed/gated; genuine regression RED preserved, malformed fixture failures not behavioral RED. Ten methods/31 cases and full milestone evidence mandatory.
8. ✅ Gates/Stack unchanged; existing build writer replaces incompatible c-testwright/c-impl dispatch only for bounded test-artifact FIX. No profile/config/dependency changes or instruction overrides. Independent c-gate and existing review lenses retained.
9. ✅ Same-item identity, revision, pending edit, confirmed snapshot and remote origin unchanged; exact payload/order/restart assertions retained.
10. ✅ Vision, Out of scope, Constraints, schemas and checkpoints unchanged. Exclusive checkout/H03 persist; source/report edits by architect and live services/assembly excluded. Automated implementation/live behavior still unverified by this amendment.

D009 affected-part consistency review (2026-10-14; plan checks only, implementation gates not run by architect):
1. ✅ Dependencies unchanged; M06 still follows M02/M03, graph acyclic and all IDs exist. Deterministic plan lint rerun.
2. ✅ Waves unchanged; M06/M07 remain wave 3.
3. ✅ ROADMAP/M06 Owns agree on three L1-only tracking paths; no overlap with same-wave M07. State/reports excluded; no L2/L3 edit permission.
4. ✅ Five shared interfaces, implementers, consumers and M01 scaffolds unchanged.
5. ✅ Interface-consumer dependencies unchanged; no interface change or consumer re-gate triggered.
6. ✅ M06 retains four tasks and attempts=3/max_attempts=3. Same completed attempt reverified without new implementation dispatch or extra attempt.
7. ✅ A1–A6, test inventory/review requirements and all eleven gates unchanged. Tracking provenance checked independently; candidate/main gates and artifact-leak checks remain mandatory, unexplained changes fail.
8. ✅ Gates and PROJECT Stack unchanged; no dependency, service, secret or new gate command.
9. ✅ Glossary/product terminology unchanged; tracking authorization distinct from content ownership and implementation execution.
10. ✅ Vision, Out of scope, Constraints, schemas and H01–H05 unchanged. Exclusive checkout/H03 retained; architect edits no source/tests/reports. Live behavior still unverified.
