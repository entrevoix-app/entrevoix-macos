# M05 — safe-delivery-oauth

## Status
done

## Delivered
- ✅ A1 — Both delivery entry points guard unknown focus, missing trust and secure fields; native/web insertion, failure retention and guarded clipboard restoration preserved. `Tests/EntrevoixTests/Infrastructure/TextDeliveryTests.swift:12,62,92,125,154,220`; final selected run: 22 TextDelivery tests PASS. Task-1 Store routing: 2 root tests PASS; shared coordinator delivery log: 1 test PASS.
- ✅ A2 — Duplicate/malformed requests rejected without trap or terminating pending login; every header split and 65,536-byte limit checked; valid callback/provider error completes safely once. `Tests/EntrevoixTests/Infrastructure/CodexOAuthTests.swift:135,195,230,353`; six callback tests PASS. Confirmed CRLF Character-trimming defect fixed with byte-level terminator removal; headerless/control regressions red then green.
- ✅ A3 — Fake listener checks explicit loopback, ready-before-browser, failure/cancel/timeout cleanup and close-after-send ordering. `Tests/EntrevoixTests/Infrastructure/CodexOAuthTests.swift:275,309,353`; six callback tests PASS; no live listener/browser/account used.
- ✅ A4 — Injected transport exchange/refresh/form/JWT/error tests PASS; default uses unchanged installed `SafeNetworkSession` through `HTTPTransporting`. `Tests/EntrevoixTests/Infrastructure/CodexOAuthTests.swift:8,32,53,76,96,121`; three root `NetworkSafetyTests` PASS. Whole production/test Swift-tree duplicate-policy scan G6 PASS, zero matches. Only four owned code/test files changed; shared APIs/dependencies and credential-vault behavior unchanged; safe status-only errors asserted.

## Gate
Final independent `c-gate` run; raw outputs `.build/m05-gate/`.

| command | exit | result | evidence |
|---|---:|---|---|
| `swift build -Xswiftc -warnings-as-errors` | 0 | PASS | `Build complete! (3,80 s)` |
| `swift test -Xswiftc -warnings-as-errors --filter 'CodexOAuthTests\|TextDeliveryTests\|NetworkSafetyTests\|CodexCleanupServiceTests\|KeychainStoreTests'` | 0 | PASS | `Test Suite 'Selected tests' passed at 2026-10-14 13:09:07.448.`; `Test run with 22 tests in 1 suite passed after 0.141 seconds.` |
| `./Scripts/check-coverage.sh` | 0 | PASS | `Shared EntrevoixCore: 1282/1394 lines (91.97%, required: 85%)`; `Testable application logic: 2275/2704 lines (84.13%, required: 80%)` |
| `./Scripts/check-architecture.sh` | 0 | PASS | `Architecture boundaries verified.` |

Selected XCTest: 24 passed, 0 failures; Swift Testing: 22 passed. Coverage gate executes root and shared-package full suites; separate shared full-suite task gate also PASS. Markdown `\|` renders regex pipe; executed commands contain plain `|`.

## Tasks
| task | state | contract | review |
|---|---|---|---|
| known-destination-only | DONE | `.opencode/work/M05-known-destination-only/contract.md` | Three lenses: none |
| robust-loopback-callback | DONE | `.opencode/work/M05-robust-loopback-callback/contract.md` | F1 raised, confirmed, regression-tested, fixed; scoped three-lens re-review: none |
| one-redirect-policy | DONE | `.opencode/work/M05-one-redirect-policy/contract.md` | Three lenses: none |

Findings: 1 raised, 1 confirmed, 1 fixed, 0 refuted, 0 open. No ENV rounds. Prepared `.opencode/program/state.yaml` baseline modification preserved untouched; no planning/state edits or commits.

## Deviations from spec
- Task-2 C5 literal canceled already-expired timer unobservable after injected sleep returns. Intent verified through expiry completion, pending timer cancellation on other exits and idempotent cleanup; no acceptance removed or weakened.
- Task-2 proposed shared `NetworkSafetyTests` filter selected zero: suite actually root `Tests/EntrevoixTests/Infrastructure/NetworkSafetyTests.swift:6`. `c-spec` corrected task G2 to root suite and added meaningful shared constructor-compatibility G3. Milestone Gate unchanged. Task-1 first G2 execution mistakenly retained Markdown pipe escape; rerun correct command executed two tests. No hollow selection counted as evidence.
- Regression-first adapter-internal seams/transport initializer intentionally compile-red until implementation; independent `c-gate` confirmed missing symbols/initializer, not fixture/import defects. F1 additional behavioral regressions independently red then green.
- Mutation/property tooling absent: hardening rows SKIPPED under harness policy; no dependencies installed. Exhaustive deterministic header-split properties PASS.
- Security post-FIX lens shell diff denied; orchestrator supplied verified scoped fix diff. Final transport security lens inspected visible scoped hunks; untruncated retry denied. No findings.

## Escalations
- None.

## Follow-ups
- Live OAuth, browser/account, real Network-framework integration and app assembly not checked; automated fakes only as instructed. Live validation remains separate approved human gate.
- Mutation testing not run: tooling unavailable. No remaining automated gate failures.
