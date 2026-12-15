# M04 — isolated-session-lifecycle

## Goal
F06: canceled/late dictation or connection-test task cannot release newer session lease, hide its indicator, or clear its request/capture.
Implement frozen no-argument stop/finish overloads for M07 without breaking existing public callers.

## Scope
- In: Per-session completion ownership, frozen-stop overload implementation, deterministic cancellation/reentrancy regressions.
- Out: Feature Stores (M07), audio hardware code, new state-machine states/public protocol changes, unrelated shared API changes.

## Owns
- `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/DictationCoordinator.swift`
- `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/ConnectionTestCoordinator.swift`
- `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Application/DictationCoordinatorTests.swift`
- `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Application/ConnectionTestCoordinatorTests.swift`
- `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Support/TestSupport.swift`
- `Tests/EntrevoixCoreTests/Application/DictationCoordinatorTests.swift`
- `Tests/EntrevoixCoreTests/Support/TestSupport.swift`
- `Tests/EntrevoixTests/Features/ConnectionTestCoordinatorTests.swift`

## Interfaces
- Provides: I-FROZEN-STOP (ROADMAP), exact overloads and request-taking compatibility.
- Consumes: None; existing SessionArbitrating/AudioRecording ports unchanged. Depends M01 placeholders/gates.

## Tasks
1. `session-owned-completion` — Regression: transcriber ignores cancellation via controlled continuation; cancel A, start recording B, then resolve A. Assert B still owns lease, no new end event/indicator hide, B frozen request/audio fields unchanged. Capture A session ID/lease/configuration in task; deferred capture deletion unconditional for A URL, every shared-state clear/release/event scoped to A ownership. Release captured lease, not whatever current property holds; clear current lease only if equal. Guard success/error/cancel/trimmer-return paths and synchronous completion callbacks that may reenter/start another session. End event once per originating session, never global flag belonging to new session. Keep old recording's original/trimmed capture cleanup and existing typed errors/policies.
2. `connection-test-isolation` — Independent connection-test regression with ignored cancellation: cancel A, start B, resume old testing task, assert B activeRequest/session lease unaffected and another core lease unavailable. Deferred release/activeRequest clearing scoped to captured A; success/failure callbacks reentrancy cannot mutate B. Tests for old trim completion and late failure as well as late success; no sleeps/live services. Add shared-package ConnectionTestCoordinatorTests as canonical destination; root connection suite remains until parity review M09.
3. `frozen-stop-overloads` — Replace M01 placeholders with I-FROZEN-STOP behavior. Share one internal implementation per coordinator; existing request-taking methods retain original fallback for legacy requestless start, frozen request always wins. No-argument stop/finish handles missing frozen request by terminating/canceling capture and existing typed error, not silent continued recording. Stop before permission resolved retains established no-op/cancel semantics at Store layer; tests no-argument stop, request-taking compatibility, changed caller request ignored, no request safe stop, 250-ms short capture, watchdog callback, stale ownership and capture cleanup. Keep duplicated root/core copies synchronized only for touched regressions until M09 consolidation.

## Acceptance
- A1. DictationCoordinatorTests proves A-late-success/error/trim cannot release B lease, mutate B snapshot or emit B sessionEnded; `SessionArbiter.acquire(.connectionTest)` returns nil while B recording. B later completes exactly once.
- A2. ConnectionTestCoordinatorTests proves A completion cannot clear B activeRequest or lease; request supplied at B finish remains its frozen request even after A resolves. Old capture alone deleted.
- A3. Both coordinators pass reentrant callback-start tests; all success/failure/cancel/no-speech branches delete their own capture and emit applicable terminal event at most once.
- A4. New no-argument overloads and old request-taking overloads pass frozen/fallback tests; missing request cannot leave recorder active. All old exported signatures and constants preserved; existing root/shared suites pass.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'DictationCoordinatorTests|ConnectionTestCoordinatorTests|SessionArbiterTests'
swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors --filter 'DictationCoordinatorTests|ConnectionTestCoordinatorTests'
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: shared public protocol/state shape must change, audio backend outside Owns required, or an old exported method cannot stay compatible. No sleep-based race tests; old-task ownership failure cannot be waived.
