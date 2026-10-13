# M08 — lean-internal-code

## Goal
F13 plus broader cleanup: delete unused engine-reuse API, merge equivalent hardware lookup, remove redundant AppStore command forwarding with all callers migrated.
No user-visible change; audited safety tests remain intact.

## Scope
- In: Explicit audio helper/dead-code cleanup, named pure provider/prompt/session command forwarding, corresponding view/test callers and parity checks.
- Out: Shared public API changes, new hardware layer, business-logic relocation, splitting by line count, removal of app-wide language/dictionary/permissions/login/cloud logic or shell convenience state getters.

## Owns
- `Sources/Entrevoix/Adapters/Audio/AudioRecorder.swift`
- `Sources/Entrevoix/Adapters/Audio/CoreAudioInputDeviceCatalog.swift`
- `Sources/Entrevoix/Presentation/Stores/AppStore.swift`
- `Sources/Entrevoix/Presentation/Features/**`
- `Tests/EntrevoixTests/**`

## Interfaces
- Provides: None new; root internal callers migrate, exported shared signatures unchanged.
- Consumes: I-FEATURE-ACCESS (M07), I-LOCAL-PREFERENCES (M02) through transitive dependency M06. Current ProviderStore/PromptLibraryStore commands remain exact existing implementations; no new forwarding façade.

## Tasks
1. `delete-engine-reuse-and-merge-lookup` — Before deletion grep whole repository including hidden/config/tests/fixtures/string references, excluding only generated/dependency artifacts. `AudioCaptureEngine.isReusable(for:)` has no caller; every start discards prepared engine. Delete protocol declaration, default extension, HAL implementation, configuredDeviceID state written only for method, and AudioCaptureEngineSpy option/property/method. Preserve prepared-engine discard lifecycle; no speculative engine reuse. Compare actual defaultInputDeviceID queries in HALInputCaptureEngine and CoreAudioInputDeviceCatalog: same selector/scope/element/status/unknown-ID rules. Keep one `nonisolated static func defaultInputDeviceID() -> AudioDeviceID?` in existing CoreAudioInputDeviceCatalog, call it from recorder/catalog, delete equivalent private query. Preserve hardware selection/no-fallback, Bluetooth input-only AUHAL configuration, writer pooling/failure handling; no hardware behavior change. If actual semantic differences discovered, preserve intentional branch or escalate, never merge unlike logic to meet LOC target.
2. `direct-feature-command-callers` — Remove only pure AppStore forwarding commands listed here, migrating every UI/test caller to existing feature reference. Provider forwarding to `providerStore` with unchanged same-name signatures: providerName, apiKey, setAPIKey, setSTTProvider, setTTTProvider, addAppleProvider, addCodexProvider, setCodexModel, connectCodex, disconnectCodex, removeCodexProvider, newRemoteProvider, saveRemoteProvider, removeProvider, loadModels, refreshAudioCaptureTrimmingResourceState, downloadAudioCaptureTrimmingResource. Prompt mapping: `setActiveCleanupPrompt(_:) -> promptLibrary.setActive(_:)`; `setActiveCleanupWorkflow(_:) -> promptLibrary.setActiveWorkflow(_:)`; `saveCleanupPrompt(_:) -> promptLibrary.save(_:)`; `deleteCleanupPrompt(id:) -> promptLibrary.delete(id:)`; `saveCleanupWorkflow(_:) -> promptLibrary.saveWorkflow(_:)`; `deleteCleanupWorkflow(id:) -> promptLibrary.deleteWorkflow(id:)`; `resetPromptLibrary()` and `resetCleanupPrompt()` → `promptLibrary.reset()`; `makeCleanupPromptExport() -> promptLibrary.makeExport()`; `importCleanupPrompts(from:) -> promptLibrary.importPrompts(from:)`. Dictation same-name commands → dictationSession: setMode, handleKeyDown, handleKeyUp, handleEscape, startRecording, stopRecording, cancelRecording, deleteLastCapture, copyTranscript, deliverTranscript. Connection mapping: `startSTTConnectionTest -> connectionTestStore.start`, `finishSTTConnectionTest -> finish`, `cancelSTTConnectionTest -> cancel`, `copyTestText -> copyTestText`, `pasteTestText -> pasteTestText`. Keep current return types, parameter labels and injected Store ownership, no shadow UI state. Keep AppStore reference properties/read-only convenience getters, language/audio-processing/favorite settings, dictionary+cloud journaling, launch-at-login, recording-folder, startup permission/permission repair methods; these include app-wide responsibilities or shell API and are not deletion targets. Before removing each wrapper, verify body still pure after M06/M07; if added business logic exists, leave it and report explicit retained reason. No public shared method removed.
3. `cleanup-parity-regressions` — Update affected tests to direct feature references, preserving all earlier assertions and cases, especially journal-before-write, safe delivery, provider-removal stop, log bounds and indicator/cancel behavior. Add StoreForwardingTests: named pure wrapper declarations absent; direct commands produce same preferences/keychain/cleanup/recording effects and feedback counts, Observation not duplicated. Root views retain @State drafts/navigation, @Bindable editable single-owner Stores and English/French locale injection. Whole root tests and feature rendering tests pass. Record actual deleted LOC and remaining justified wrappers in L2 report, never fabricate savings or delete tests to improve count.

## Acceptance
- A1. Whole-tree search before deletion documented; afterward no isReusable declaration/caller/test option remains. AudioRecorderTests pass input selection/no-fallback, AUHAL configuration, native-format copy, failure, pooling, cancel/stop/restart cases unchanged.
- A2. Exactly one default-input-device query implementation retained; both recorder/catalog invoke it with identical status/unknown-device semantics. No new type/layer/dependency or observed hardware behavior change.
- A3. StoreForwardingTests verifies named pure command wrappers absent; all root source/test callers compile against feature references. Any wrapper retained because no longer pure listed with concrete business rule and test, not arbitrary omission.
- A4. AppStoreTests, FrozenStopTests, cloud lifecycle, delivery, localization, menu/settings/indicator tests preserve behavior and counts; no validation/persistence/network logic moved into Views.
- A5. Full root/shared coverage + architecture remain passing; no public shared signature changed. Actual deleted lines recorded, not used as acceptance threshold. H04 interactive results recorded separately and never claimed from unit tests.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'AudioRecorderTests|StoreForwardingTests|AppStoreTests|FrozenStopTests|CloudSyncLifecycleStoreTests|TextDeliveryTests|ListeningIndicatorTests|LocalizationTests'
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: helper behavior differs, migrated caller outside Owns cannot keep shell API, wrapper now holds business logic requiring relocation, or tests demand public API removal. Keep non-equivalent helper/behavior; never split by size. H04 approval before live validation/assembly.
