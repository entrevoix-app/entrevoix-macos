# M07 — frozen-stop-bounded-logs

## Goal
F07/F12: removing/changing provider while recording never prevents stop/watchdog; diagnostic memory bounded to newest 1,000 entries.
Feature Stores preserve direct-access behavior needed by M08 forwarding removal.

## Scope
- In: Store callers of frozen stop APIs, deterministic provider-removal/watchdog tests, bounded in-memory logs.
- Out: Provider UI redesign, core lifecycle changes beyond M04 interface, cloud integration, persisted logs, new ring-buffer library.

## Owns
- `Sources/Entrevoix/Presentation/Stores/DictationStore.swift`
- `Sources/Entrevoix/Presentation/Stores/ConnectionTestStore.swift`
- `Sources/Entrevoix/Presentation/Features/Logs/AppLogStore.swift`
- `Tests/EntrevoixTests/App/AppStoreTests.swift`
- `Tests/EntrevoixTests/App/FrozenStopTests.swift`
- `Tests/EntrevoixTests/Features/AppLogStoreTests.swift`

## Interfaces
- Provides: I-FEATURE-ACCESS behavior (ROADMAP); existing AppStore-owned feature references unchanged/read-only here.
- Consumes: I-FROZEN-STOP (M04). No dependency on M06 internals; tests use existing AppStore construction compatibility.

## Tasks
1. `stop-without-current-provider` — Replace DictationStore stop guard rebuilding makeRequest with active-state guard + coordinator.stopRecording(). Replace ConnectionTestStore finish request reconstruction with coordinator.finish(). Start still validates/builds request normally. Key-up/menu-stop/watchdog all converge on frozen stop; invalid/missing selected provider after start cannot block capture stop. Tests remove selected provider, select nil, invalidate endpoint/model or change cleanup/output during active recording; frozen provider/output remains original. Provider mutation should remain allowed, not hide bug by disabling settings. No shared support edits; local test fixtures in FrozenStopTests where needed.
2. `watchdog-and-permission-regressions` — Inject controllable clock/sleep through existing core test seam in own local fixtures. Test request frozen then provider removed → push-to-talk key-up stops; toggle/manual stop stops; timeout invokes same stop after 10-minute simulated duration; connection test finish stops with provider removed; permission/cancel behaviors unchanged. Assert state progresses, stop count once, original request delivered, capture removed, session end once. No actual ten-minute wait/global event/network. Existing feature-access properties/methods from ROADMAP remain callable and observed once.
3. `cap-log-history` — Add internal constant `maximumEntries = 1_000`; append then remove excess oldest entries using bounded Array, no new container/dependency. Preserve chronological order, IDs, timestamps, clear and Observation behavior. Tests exactly 0/999/1000/1001 and 10,000 appends, newest 1,000 retained in order, clear/reuse works. Safe log contents unchanged; no persistent files or performance claims.

## Acceptance
- A1. FrozenStopTests proves selected-provider removal/invalidity cannot block key-up/toggle/manual stop or simulated watchdog; current settings never replace frozen request.
- A2. Connection test finishes using original request after selection becomes nil; compatibility/core tests remain passing. No recorder continues active after failed request lookup.
- A3. Feature Store observation/permissions/feedback/cancel behavior unchanged in AppStoreTests; I-FEATURE-ACCESS signatures remain exact for M08.
- A4. AppLogStoreTests 10,000 appends leaves exactly newest 1,000 entries, chronological order and clear/reuse correct; logs memory-only.
- A5. Full root/shared tests, coverage and architecture pass; no live prompts or manual exports.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'FrozenStopTests|AppStoreTests|AppLogStoreTests|ConnectionTestCoordinatorTests'
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: frozen stop cannot be expressed through I-FROZEN-STOP, public signatures/constants need change, or provider/test-support changes outside Owns required. Never suppress watchdog test or disable provider editing as substitute fix.
