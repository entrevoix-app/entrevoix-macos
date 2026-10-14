# M07 — frozen-stop-bounded-logs

## Status
done

## Delivered
- ✅ A1 — DictationStore consumes no-argument frozen stop; provider removal/nil/invalid endpoint/model cannot block manual/key-up/toggle/watchdog. Original request, cleanup/output, once-only stop/deletion/session end verified. `Tests/EntrevoixTests/App/FrozenStopTests.swift:10,28,46,186`; simulated watchdog 599+1 seconds, no real wait.
- ✅ A2 — ConnectionTestStore consumes no-argument frozen finish; nil selection and four provider mutations preserve original request, delete capture, finish once. `Tests/EntrevoixTests/App/FrozenStopTests.swift:75,214`; compatibility/core suites PASS.
- ✅ A3 — Direct feature observation, permission/cancel/Accessibility/feedback controls PASS; existing AppStoreTests 60 tests and FoundationContractsTests exact feature signatures PASS. `Tests/EntrevoixTests/App/FrozenStopTests.swift:96,136,172`; AppStore references/APIs unchanged.
- ✅ A4 — Internal `maximumEntries = 1_000`, bounded Array retains newest entries; 0/999/1000/1001 boundaries, 10,000 appends → newest 1,000 exact order/IDs/timestamps, clear/reuse and Observation PASS. `Sources/Entrevoix/Presentation/Features/Logs/AppLogStore.swift:8-20`; `Tests/EntrevoixTests/Features/AppLogStoreTests.swift:8,27,55`. Logs remain memory-only.
- ✅ A5 — Full root 359 tests/shared 82 tests PASS; warnings-as-errors build, filtered 82 tests, coverage and architecture PASS. No live prompts/services, manual exports or app assembly.

## Gate
Final independent c-gate MILESTONE GATE execution, commands in spec order:

| command | exit | result |
|---|---:|---|
| `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| `swift test -Xswiftc -warnings-as-errors --filter 'FrozenStopTests\|AppStoreTests\|AppLogStoreTests\|ConnectionTestCoordinatorTests'` | 0 | PASS |
| `./Scripts/check-coverage.sh` | 0 | PASS |
| `./Scripts/check-architecture.sh` | 0 | PASS |

Escaped pipes represent Markdown only; executed shell regex uses unescaped alternation.

- Filtered tests: 82 passed, 0 failures.
- Shared EntrevoixCore: 1282/1394 lines (91.97%, required 85%).
- Testable application logic: 2356/2749 lines (85.70%, required 80%).
- Architecture output: `Architecture boundaries verified.`
- Final task full-suite evidence: root 359 tests/shared 82 tests, 0 failures; `.opencode/work/M07-cap-log-history/contract.md` G6/G7.

## Tasks
- `stop-without-current-provider` — DONE. Two Store callsites corrected. Red: four provider mutations block manual stop/finish; green: all six ledger rows. `.opencode/work/M07-stop-without-current-provider/contract.md`.
- `watchdog-and-permission-regressions` — DONE. Four deterministic regressions; approved original-callsite baseline yielded 50 assertion failures, restored frozen stops yielded four PASS. Observation/permission controls and 61 compatibility tests PASS. `.opencode/work/M07-watchdog-and-permission-regressions/contract.md`.
- `cap-log-history` — DONE. Three cap tests red with 10 missing-cap assertion failures, green after bounded Array change. All seven gates PASS. `.opencode/work/M07-cap-log-history/contract.md`.
- Nine sequential review lenses: zero findings raised, confirmed or refuted. No FIX needed.
- Owns audits clean after each implementation; final delta three production files/two new test files. Pre-existing `.opencode/program/state.yaml` preserved, excluded from milestone work.

## Deviations from spec
- Task 1 preservation controls bundled into failing regression method instead of standalone proposed methods; ledger G2/G4/G5 updated to same executable test. Same acceptance assertions retained; no zero-discovery gates accepted.
- Task 2 production already fixed by task 1. c-impl temporarily source-patched only two owned callsites to original request reconstruction, c-gate confirmed all four new regressions red, c-impl restored frozen stop. No checkout reset/move; no permanent extra production change.
- Candidate gate formatting normalized: literal success markers, no ambiguous escaped shell alternation, compatibility suite checks separated where needed. Acceptance unchanged.
- Mutation/property testing SKIPPED: declared Swift stack lacks installed tooling; no dependency added. Deterministic boundary/stress/clock regressions executed.

## Escalations
- None.

## Follow-ups
- `Sources/Entrevoix/Presentation/Features/Logs/LogsView.swift:27-28` observes entry count for auto-scroll. At 1,000 cap count stays fixed; automatic newest-row scrolling not adjusted, view outside Owns/scope. L1 may scope separate follow-up; Store Observation verified.
- Live microphone/Accessibility/global-hotkey integration and app assembly intentionally not checked, per dispatch. Automated behavior verified only.
