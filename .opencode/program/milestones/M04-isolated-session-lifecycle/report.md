# M04 — isolated-session-lifecycle

## Status
done

## Delivered
- ✅ A1 — Dictation late success/error/trim preserves replacement snapshot, frozen configuration, capture and exclusive lease; replacement completes once. Evidence: `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Application/DictationCoordinatorTests.swift:712,719`; mirrored root suite; final scoped gates PASS.
- ✅ A2 — Connection late success/error/trim cannot clear replacement request/lease; replacement finish uses frozen configuration; originating captures deleted. Evidence: `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/Application/ConnectionTestCoordinatorTests.swift:179,186`; final shared scoped gate PASS.
- ✅ A3 — Reentrant terminal/snapshot callbacks preserve replacement ownership; success/failure/cancel/no-speech cleanup scoped to originating captures/events. Evidence: shared dictation tests `:819,830`; shared connection tests `:229,351`; final scoped gates PASS.
- ✅ A4 — Exact I-FROZEN-STOP overload pairs share private implementation; frozen request wins, supplied request remains legacy fallback; missing request cancels capture with existing typed error. Idle/pending permission, 250-ms boundary, 600-second watchdog, stale completion and cleanup regressions PASS. Evidence: shared dictation tests `:7,51,88,140,166,207,212,217,224`; shared connection tests `:7,42,67,109,127,132,137`; root mirrors, both builds and full suites PASS.

## Gate
Final independent c-gate run, repository root; commands executed verbatim in order:

```sh
swift build -Xswiftc -warnings-as-errors
swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter 'DictationCoordinatorTests|ConnectionTestCoordinatorTests|SessionArbiterTests'
swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors --filter 'DictationCoordinatorTests|ConnectionTestCoordinatorTests'
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

| command | exit | result | evidence |
|---------|------|--------|----------|
| root build | 0 | PASS | c-gate: root build PASS |
| shared build | 0 | PASS | c-gate: shared build PASS |
| scoped root tests | 0 | PASS | XCTest 50 tests, 0 failures; Swift Testing 0 tests |
| scoped shared tests | 0 | PASS | XCTest 47 tests, 0 failures; Swift Testing 0 tests |
| coverage | 0 | PASS | shared `1282/1394 lines (91.97%, required: 85%)`; testable application logic `2270/2703 lines (83.98%, required: 80%)` |
| architecture | 0 | PASS | c-gate: architecture PASS |

Additional Task 3 c-gate ledger: `swift test -Xswiftc -warnings-as-errors` and `swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors` both exit 0/PASS. Coverage run also emitted passing XCTest and Swift Testing summaries.

## Tasks
- `session-owned-completion` — DONE; red-first mirrored regressions, captured dictation ownership/configuration, original/trimmed cleanup. Contract: `.opencode/work/M04-session-owned-completion/contract.md`.
- `connection-test-isolation` — DONE; red-first canonical shared suite, captured connection ownership/configuration, callback guards. Existing root suite retained. Contract: `.opencode/work/M04-connection-test-isolation/contract.md`.
- `frozen-stop-overloads` — DONE; red-first mirrored overload regressions, shared private implementations, safe typed requestless failure. Contract: `.opencode/work/M04-frozen-stop-overloads/contract.md`.
- Nine completed lens reviews; findings raised 0, confirmed 0, refuted 0. One initially incomplete contract-lens response redispatched successfully.
- Final changed source/test paths within Owns. Existing L1 `.opencode/program/state.yaml` modification preserved; no planning/state edits by milestone agents.

## Deviations from spec
- Existing trimmed-capture test expected one deletion. c-testwright repaired root/shared oracle to require both original and trimmed files absent, same cleanup acceptance. Original ownership regressions independently confirmed red before implementation; revised cleanup assertion green after implementation, preimplementation execution not obtained.
- HARDEN mutation/property checks SKIPPED: no declared support in existing stack; no dependency added. Deterministic continuation/outcome matrices executed instead; no mutation score claimed.
- No task merge/split or scope/interface changes.

## Escalations
None.

## Follow-ups
- M07 consumes implemented no-argument overloads; Store migration intentionally untouched.
- M09 retains responsibility for root/shared parity consolidation; touched dictation/support mirrors preserved, canonical shared connection suite added, root connection suite retained.
- Live services, app assembly and hardware integration intentionally unchecked per dispatch. Mutation/property testing unavailable; deterministic coverage only.
