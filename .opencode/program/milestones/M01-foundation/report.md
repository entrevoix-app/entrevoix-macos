# M01 — foundation report

## Status
done

## Delivered
- ✅ A1 — Fresh `python3 Scripts/test-coverage.py`: 15 tests pass. Fixtures verify duplicate `(file,line)` union, nonempty groups, unchanged thresholds, uncovered/gap lines and missing/stale rejection.
- ✅ A2 — Fresh coverage gate exit 0 after root/shared suites: Core 1225/1359 (90.14%, required 85%); application 2248/2679 (83.91%, required 80%). Missing-application fixture remains nonzero.
- ✅ A3 — Fresh FoundationContractsTests: one test passes; c-scout verifies all ROADMAP signatures and compile/call-only scaffold checks. Production coordinator callers retain request-taking overloads. Root/shared suites pass through coverage gate.
- ✅ A4 — CI retains warnings-as-errors, architecture and bundle-verification stages; source/CI/manifests/lockfiles unchanged against cb92edd. Actual `git check-ignore .opencode/program/PROJECT.md` exit 1; work fixture exit 0.
- ✅ A5 — Fresh `python3 Scripts/test-coverage.py --gate-sequence` exit 0, `GATE_OK`: complete nine-command sequence twice; status unchanged. Final independent gate also leaves status unchanged. Root/nested build, bytecode, LLVM coverage, app/audio/signing products ignored; existing D006 planning amendments and conductor/recovery artifacts preserved, no generated products exposed.

## Gate
Final independent c-gate output:

| check | command | exit | result |
|---|---|---:|---|
| root resolve | `swift package resolve` | 0 | PASS |
| shared resolve | `swift package --package-path Vendor/entrevoix-shared resolve` | 0 | PASS |
| root build | `swift build -Xswiftc -warnings-as-errors` | 0 | PASS |
| shared build | `swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors` | 0 | PASS |
| Foundation contracts | `swift test -Xswiftc -warnings-as-errors --filter FoundationContractsTests` | 0 | PASS |
| coverage fixtures | `python3 Scripts/test-coverage.py` | 0 | PASS |
| coverage | `./Scripts/check-coverage.sh` | 0 | PASS |
| architecture | `./Scripts/check-architecture.sh` | 0 | PASS |
| release channel | `./Scripts/test-release-channel.sh` | 0 | PASS |

Failures: none. Fixture suite: 15 tests passed. FoundationContractsTests: 1 test passed. Coverage: Shared EntrevoixCore 1225/1359 (90.14%; required 85%); testable application logic 2248/2679 (83.91%; required 80%). Before/after status unchanged; no additional entries.

## Tasks
- `reliable-coverage` — DONE; reused `.opencode/work/M01-reliable-coverage/contract.md`. Current executable/profile collection, safe cleanup, LLVM exports and unique-line union delivered in cb92edd; fresh gates pass.
- `callable-contracts` — DONE; reused `.opencode/work/M01-callable-contracts/contract.md`. Cloud declarations relocated, coordinator overloads/read-error case present; fresh signature verification and tests pass.
- `clean-gate-environment` — DONE; reused `.opencode/work/M01-clean-gate-environment/contract.md`. Prerequisite diagnosis, ignores and CI wiring retained; ten fresh ledger rows PASS, including twice-run sequence.
- Review totals from completed contracts: one raised, one confirmed, zero refuted, one fixed; latest three-lens rounds zero findings. No new code diff, no redundant review/fix cycle.

## Deviations from spec
- Attempt 2 follows recovery notes: completed contracts/SPEC retained. D006 amends tracking-only ownership, not behavior, acceptance, gates or interfaces. Logged L1 planning edits verified; no L2/L3 planning edits, state restoration or source changes.
- Pre-existing untracked `state.yaml` and `report.attempt-1.md` preserved as conductor/recovery artifacts, not milestone-generated leaks. New report replaces recovery-deleted report only.
- Retained prior evident-intent checks: existing interfaces verified without forced red tests; combined scaffold suite originally red on missing signatures. Empty-library fixture uses `CleanupLibrary(prompts: [], workflows: [])`, because zero-argument initializer unavailable.
- Mutation/property hardening previously SKIPPED: declared tooling absent; no dependencies added. Deterministic gates freshly rerun.
- Gate-agent output repaired once for required ledger columns; no CHECK/EXPECT changes, task merges/splits, threshold reductions or commits.

## Escalations
None.

## Follow-ups
- H01: review fresh coverage/toolchain and scaffold evidence before next wave.
- M02/M04 implement deferred Keychain-read safety/frozen-stop behavior; placeholders remain unconsumed by production.
- Assembly/live integration/cross-device checks not run, per scope; bundle/live behavior remains unverified.
