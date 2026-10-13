# M01 — foundation report

## Status
done

## Delivered
- ✅ A1 — `python3 Scripts/test-coverage.py`: 15 tests pass; duplicate `(file,line)` union, path aliases/all data entries, uncovered/gap lines, missing/stale inventory, nonempty groups, exact 85%/80% boundaries verified.
- ✅ A2 — final `./Scripts/check-coverage.sh` exit 0 after root/shared suites; `Shared EntrevoixCore: 1225/1359 lines (90.14%, required: 85%)`; `Testable application logic: 2248/2679 lines (83.91%, required: 80%)`. Core-only fixture rejects missing application group.
- ✅ A3 — FoundationContractsTests: one fake-backed compile/call test passes; every scaffold referenced without placeholder state/error/return assertions. Existing root/shared suites pass. Production callers retain request-taking overloads; new no-argument overloads unconsumed.
- ✅ A4 — CI retains warnings-as-errors, architecture, assembly/bundle-verification stages; adds prerequisites/fixture check. Manifest/lockfile diff exit 0. Actual `git check-ignore .opencode/program/PROJECT.md` exit 1; `.opencode/work/fixture/contract.md` exit 0.
- ✅ A5 — `python3 Scripts/test-coverage.py --gate-sequence` runs complete nine-command gate twice; exit 0, `GATE_OK`, status unchanged each pass. Final `git status --short --untracked-files=all` shows owned intentional edits/program documents only. Root/nested SwiftPM, bytecode, coverage, app/audio/signing products ignored; source fixtures remain trackable.

## Gate
Final independent c-gate output:

| check | command | exit | result |
|---|---|---:|---|
| resolve-root | `swift package resolve` | 0 | PASS |
| resolve-shared | `swift package --package-path Vendor/entrevoix-shared resolve` | 0 | PASS |
| build-root | `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| build-shared | `swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors` | 0 | PASS |
| foundation-contracts | `swift test -Xswiftc -warnings-as-errors --filter FoundationContractsTests` | 0 | PASS |
| coverage-fixtures | `python3 Scripts/test-coverage.py` | 0 | PASS |
| coverage | `./Scripts/check-coverage.sh` | 0 | PASS |
| architecture | `./Scripts/check-architecture.sh` | 0 | PASS |
| release-channel | `./Scripts/test-release-channel.sh` | 0 | PASS |
| artifact-leak status | `git status --short --untracked-files=all` | 0 | PASS |

Failures: none. Real coverage denominators 1359 Core / 2679 application; thresholds unchanged. No assembly/live-service command executed.

## Tasks
- `reliable-coverage` — DONE; `.opencode/work/M01-reliable-coverage/contract.md`. Active root/shared executable/profile collection, safe coverage cleanup, LLVM merge/export, canonical executable-line unions. Red regression confirmed before implementation. F1 gap-only denominator defect confirmed, fixed with regression; post-fix gates and scoped three-lens review clean.
- `callable-contracts` — DONE; `.opencode/work/M01-callable-contracts/contract.md`. Cloud declarations moved verbatim; public no-argument placeholders and read-error enum case added; existing behavior retained. Missing signatures confirmed red; root/shared gates green; three lenses clean.
- `clean-gate-environment` — DONE; `.opencode/work/M01-clean-gate-environment/contract.md`. Eight prerequisite probes, program-only tracking, generated-product ignores, retained CI stages, fixture wiring and twice-run verification. Three environment tests confirmed red before implementation; ten ledger rows green; three lenses clean.
- Review totals: one finding raised, one confirmed, zero refuted, one fixed; latest review rounds zero findings.

## Deviations from spec
- Existing-interface checks cannot fail before implementation because interfaces already exist; preserved compile/signature checks instead. Combined scaffold suite remained red on missing overloads/error case. No placeholder behavior assertions added.
- Task-contract A1 proposed `CleanupLibrary()` unavailable; equivalent empty `CleanupLibrary(prompts: [], workflows: [])` fixture verifies evident intent without API change.
- Mutation/property hardening SKIPPED: declared tooling absent. Deterministic fixture/build/test gates all executed; no dependency added.
- No task merge/split, ownership expansion, threshold reduction, planning/state edits, commits or stash operations.

## Escalations
None.

## Follow-ups
- H01 checkpoint: review repaired coverage/toolchain evidence and callable scaffolds before next wave.
- M02/M04 implement deferred Keychain-read safety/frozen-stop semantics; foundation placeholders intentionally uncalled by production.
- App assembly, live integration and cross-device checks not run, per scope; bundle/live behavior unverified.
