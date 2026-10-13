# M01 — foundation

## Goal
Repair F10 coverage gate on current SwiftPM build engine; establish callable contracts without changing working app behavior.
Fresh-shell build/test/coverage/architecture commands pass and leave no untracked generated artifacts.

## Scope
- In: Coverage export/aggregation, prerequisite diagnosis, program-document tracking, shared-contract scaffolds, existing CI gate wiring.
- Out: Product fixes, dependency upgrades, weakened thresholds, live app assembly/login/CloudKit, root core test deletion (M09).

## Owns
- `.gitignore`
- `Package.swift`
- `Scripts/check-coverage.sh`
- `Scripts/coverage-report.py`
- `Scripts/test-coverage.py`
- `.github/workflows/ci.yml`
- `Sources/Entrevoix/Adapters/Persistence/CloudSyncContracts.swift`
- `Sources/Entrevoix/Adapters/Persistence/CleanupLibraryCloudSync.swift`
- `Sources/Entrevoix/Adapters/Persistence/DictationDictionaryCloudSync.swift`
- `Sources/Entrevoix/Presentation/Stores/PreferencesStore.swift`
- `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/DictationCoordinator.swift`
- `Vendor/entrevoix-shared/Sources/EntrevoixCore/Application/ConnectionTestCoordinator.swift`
- `Tests/EntrevoixTests/FoundationContractsTests.swift`
- `.opencode/program/PROJECT.md`
- `.opencode/program/DECISIONS.md`
- `.opencode/program/ROADMAP.md`
- `.opencode/program/milestones/*/spec.md`

Planning paths above are a tracking-only ownership exception (D006): permit initial tracking of approved L1-written documents and inclusion of logged L1 architect amendments. L1 remains sole content writer; L2/L3 must not edit planning files. Conductor verifies planning changes against approved planning or logged L1 amendments; unexplained changes still escalate. No blanket `.opencode/program/**` ownership: `state.yaml` and reports are excluded. `state.yaml` remains conductor-owned on-disk execution truth and must not be overwritten from saved branch state; reports retain their existing L2 writer rule. Keep `.opencode/work/**` ignored. Gates, acceptance and checkpoints remain unchanged.

## Interfaces
- Provides: Scaffolds for I-CONFIRMED-CLOUD, I-FROZEN-STOP, I-LOCAL-PREFERENCES, I-FEATURE-ACCESS; completed I-COVERAGE-REPORT tooling (ROADMAP).
- Consumes: None. Existing SwiftPM products retained, no new dependency.

## Tasks
1. `reliable-coverage` — Reproduce prior failure: root `swift test --show-codecov-path` selected `.build/out/Products/Debug/codecov/Entrevoix.json` containing only core sources, while tests passed. Replace dependence on single automatic export: run root and vendored suites with coverage/warnings-as-errors, collect all current test executables from each package's active `swift build --show-bin-path` (root and `--package-path Vendor/entrevoix-shared`), merge current profiles and export using `xcrun llvm-profdata`/`xcrun llvm-cov` with every relevant test executable as object. Never read stale alternative `.build/arm64-*` report. Clean only each current package's verified-under-`.build/` coverage directory before run; output exports/merged reports under root `.build/audit-coverage/`. Fail on missing executables/profiles or empty core/application group. Add Python stdlib `coverage-report.py --report <file> [--report <file> ...] --repository-root <path>`; canonicalize repo paths, union executable/covered source lines by `(file,line)` across exports, never sum duplicate summary counts or average percentages. Retain original selected-source pattern and 85%/80% thresholds. Include root app files plus shared Core/selected Apple/OpenAI source coverage from all executions. `test-coverage.py` creates isolated temporary fixtures, imports collector without bytecode leakage, tests single-core export rejection, root+shared union, duplicate-file overlap, uncovered lines, threshold boundaries and stale-path exclusion.
2. `callable-contracts` — Move existing cloud protocols verbatim into CloudSyncContracts.swift; existing live implementations stay functional. Add public no-argument `stopRecording()` and `finish()` placeholders, not called by production yet; M04 implements them. Add `keychainReadFailed` enum case only, existing secret behavior unchanged until M02. FoundationContractsTests defines test-only cloud/preference fake conformers and compile-only feature-reference checks; asserts existence/callability, never stub return value/state/error. Existing implementations of local preferences/feature references are scaffold baseline, not replaced by placeholders.
3. `clean-gate-environment` — Diagnose full Xcode/LLVM/Python3/jq requirements before tests; no manual exports or package upgrades. Ignore Python bytecode and coverage products, nested SwiftPM artifacts, app/audio/signing outputs where absent; do not ignore source fixtures. Replace blanket `.opencode/` ignore with rules allowing only `.opencode/program/**` tracked and leaving work/session artifacts ignored. CI runs Python fixture check and repaired coverage command. Root manifests unchanged except minimum justified tooling wiring; no target deletion or new production target. Document any missing prerequisite as escalation, not skipped gate.

## Acceptance
- A1. `python3 Scripts/test-coverage.py` passes fixtures proving union of duplicate `(file,line)` coverage, nonempty core/application groups, unchanged thresholds and rejection of missing/stale data.
- A2. `./Scripts/check-coverage.sh` exits 0 after root and shared tests; reports nonzero denominator for both groups, core >=85%, selected application >=80%; failure remains nonzero when fixture has no app files.
- A3. FoundationContractsTests compile/call every ROADMAP scaffold without asserting placeholder behavior. Existing root/shared tests remain passing; no production caller references new stop overload until M07.
- A4. CI keeps warnings-as-errors, architecture and bundle verification stages; no dependency pin/lockfile changes. `git check-ignore .opencode/program/PROJECT.md` exits 1 while `.opencode/work/fixture/contract.md` remains ignored; check these within task verification, not main gate pipeline.
- A5. Re-run gates twice, then `git status --short --untracked-files=all` contains only owned intentional edits/program documents, no generated products. Verify `.build/`, nested shared `.build/`, bytecode, audio/signing archives stay ignored.

## Gate
```sh
swift package resolve
swift package --package-path Vendor/entrevoix-shared resolve
swift build -Xswiftc -warnings-as-errors
swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors --filter FoundationContractsTests
python3 Scripts/test-coverage.py
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
./Scripts/test-release-channel.sh
```

## Budget
- Max attempts: 3
- Escalate when: coverage requires unsupported LLVM/toolchain behavior, source-group thresholds cannot pass without real missing tests outside Owns, public API/target/dependency changes needed, interface signature differs, or new artifacts escape ignored directories. Never lower threshold or use old report. Human H01 after merge/gate.
