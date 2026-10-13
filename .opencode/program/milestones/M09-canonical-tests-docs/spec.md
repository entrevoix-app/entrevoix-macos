# M09 — canonical-tests-docs

## Goal
Maintain one canonical copy of equivalent shared core tests; root CI still executes every unique case and required coverage.
Documentation describes actual local package, build environment, safe sync behavior, fixed defects and live-validation limits.

## Scope
- In: Core test inventory/union/consolidation, test-target/CI/coverage compatibility, stale current docs, final regression and packaging evidence after checkpoint approval.
- Out: Removing unique adapter/app tests, deleting historical ADRs, remote-package migration, dependency upgrades, release publishing, unsupported claims that live integration passed.

## Owns
- `Package.swift`
- `.github/workflows/ci.yml`
- `.github/workflows/release.yml`
- `Scripts/check-coverage.sh`
- `Scripts/coverage-report.py`
- `Scripts/test-coverage.py`
- `Tests/EntrevoixCoreTests/**`
- `Vendor/entrevoix-shared/Tests/**`
- `Tests/EntrevoixTests/FoundationContractsTests.swift`
- `Scripts/check-test-parity.py`
- `README.md`
- `AGENTS.md`
- `TECHNICAL_PLAN.md`
- `THIRD_PARTY_NOTICES.md`
- `docs/**`
- `Vendor/entrevoix-shared/README.md`

## Interfaces
- Provides: None new; preserve all exported shared-package APIs and M01 contract scaffolds.
- Consumes: I-COVERAGE-REPORT (M01); preserve established regression behavior. Later ownership serialization only; no new runtime interface or registration.

## Tasks
1. `inventory-and-union` — Inventory root `Tests/EntrevoixCoreTests/**` and vendored shared Core suites: test declaration, normalized body hash, helpers/fixtures, covered scenario, target and unique/different assertions. Byte-identical duplicate may delete only after shared gate executes canonical copy. Same-name/different-body tests union unique assertions/cases first; no inference from name or total count. M04 root/vendor regressions must converge with all session isolation/compatibility cases preserved. Inspect adapter API overlaps to explain why root system/adapter tests remain distinct; do not delete them because same class name. Write human-readable parity manifest `docs/testing/core-test-parity.json` (fields: version=1, entries array with `sourcePath`, `testIdentifier`, `bodySHA256`, `canonicalPath`, `canonicalTestIdentifier`, `disposition` = identical/merged/unique, `preservedCases` array); archive original normalized bodies/evidence in manifest before root removal where required for merged cases. `Scripts/check-test-parity.py` verifies every inventory entry has canonical declaration/recorded case, no omitted entry, identical hash matches where promised, and no duplicated root core target/path remains after consolidation. Include `--self-test` fixtures for identical/different-name-body parsing, missing canonical declaration, changed hash, dropped unique case, parameterized test inventory and unsupported syntax rejection. Use Python stdlib; fail closed on unrecognized test syntax requiring explicit inventory addition, never silently skip parameterized Swift Testing cases. Record pre-removal inventory/evidence in committed manifest so checker cannot bless an empty inventory.
2. `canonical-target-and-gates` — Move/merge unique root Core tests/support into vendored canonical Core directories. Remove now-redundant root EntrevoixCoreTests test target and copied directory only after inventory proof. Root executable and root EntrevoixTests stay unchanged; shared package retains its existing targets. CI and release run both root + shared suites via repaired coverage script and explicit parity fixture check. M01 coverage command already collects both active-package reports; verify union continues correct without root core target, no stale `.build` test executable counted, same 85%/80% thresholds. Keep named FoundationContractsTests callability only; no stub behavior assertion. No lockfile/dependency changes. All preconsolidation unique cases must execute postconsolidation; compare discovered test IDs, not total count (total intentionally drops duplicates).
3. `current-docs-only` — Correct README/AGENTS/TECHNICAL_PLAN active instructions: local `Vendor/entrevoix-shared` products not nonexistent Sources/EntrevoixCore or exact remote tag; root/shared test and coverage/parity commands; actual Development/Production provisioning-profile choices from run-app.sh; explicit full-Xcode/Python3/jq prerequisites. Keep historical ADR facts, add dated supersession note/link rather than rewrite history. Document 1,000-entry in-memory logs, secure/unknown-focus fallback, frozen stopping after provider removal, separate journal/local-wins conflicts/initial adoption, failed-sync retry triggers and safe diagnostics; API keys still Keychain-only, optional audio archive means deletion claims must say temporary captures and opt-in retention. Update dependency notices only if current local package statement stale, no license change. `docs/AUDIT_REMEDIATION.md` maps all F01–F13 to implementation/test identifiers and broader cleanup; `docs/RELEASE_CHECKLIST.md` records approved/manual unverified scenarios, test-account-only CloudKit and assembly termination warning. Add `check-test-parity.py --check-docs` validating all 13 mapped test declarations/files exist, every active command's referenced script exists, current package layout matches README/AGENTS, and both root/shared test/coverage prerequisites are stated; self-tests reject missing mapping or stale source path. Do not describe execution evidence until actually collected.
4. `final-regression-and-bundle` — Run parity, full root/shared build/tests, coverage fixtures/coverage, architecture and release-channel checks. Before CI-only assembly request H05 permission (assembly terminates running app); then run PROJECT assembly and verify commands without release credentials. Real Developer ID/TCC/OAuth/cross-device checks only if separately approved at H04/H05; use test account, no production data changes, document observed results or not-checked. Review diff for unchanged public shared APIs, dependency pins, container/bundle identity, entitlements, provider UUID/persistence compatibility and no tracked generated/audio/signing artifacts. Final report includes parity counts (unique preserved vs duplicates removed), source/tests deleted LOC, all gates, all 13 fixes, live validation limits.

## Acceptance
- A1. `python3 Scripts/check-test-parity.py --self-test` and `python3 Scripts/check-test-parity.py` exit 0; every preconsolidation test inventoried maps to executed canonical declaration/preserved cases. Identical duplicates gone; unique session/persistence/domain assertions retained.
- A2. `Package.swift` contains executable Entrevoix and existing root EntrevoixTests target; no root EntrevoixCoreTests target/directory. Shared exported APIs/targets unchanged, root+shared tests both execute through CI/release coverage command.
- A3. M01 coverage fixtures plus full coverage pass without redundant root target or stale executables; nonempty groups, 85%/80% thresholds unchanged. FoundationContractsTests still asserts only existence/callability.
- A4. `python3 Scripts/check-test-parity.py --check-docs` passes mapping/path/command validation; full test gates execute mapped regression suites. Current README/AGENTS commands match PROJECT Stack and scripts/package. Historical notes clearly marked historical; dated notes remain source facts, not rewritten execution evidence.
- A5. After H05 approval, CI-only assembly and bundle verification exit 0; signing/resources/Sparkle/localizations retained. If approval unavailable, checkpoint stays waiting, not green. Live checks only recorded as passed when observed on approved account/hardware.
- A6. Final artifact/privacy audit and git status show no audio/cert/key/bytecode/build/report leaks; intentional parity/docs/source changes only. Dependencies exact-pinned; no public shared removals or release publication.

## Gate
```sh
swift package resolve
swift package --package-path Vendor/entrevoix-shared resolve
swift build -Xswiftc -warnings-as-errors
swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors
python3 Scripts/check-test-parity.py --self-test
python3 Scripts/check-test-parity.py
python3 Scripts/check-test-parity.py --check-docs
python3 Scripts/test-coverage.py
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
./Scripts/test-release-channel.sh
ENTREVOIX_ALLOW_ADHOC_SIGNING=1 ENTREVOIX_SKIP_OPEN=1 ./Scripts/run-app.sh
./Scripts/verify-app-bundle.sh "$(swift build --show-bin-path)/Entrevoix.app"
! git ls-files | grep -Eq '\.(wav|aiff|aif|caf|m4a|mp3|p12|mobileprovision|provisionprofile|p8)$'
! git grep -qE 'sk-[A-Za-z0-9]{20,}'
```

## Budget
- Max attempts: 3
- Escalate when: parity cannot prove unique cases preserved, no active-coverage export after target deletion, new manifest/public dependency required, stale docs imply unknown real deployment policy, or H05 approval unavailable. Never delete unique tests, reduce thresholds or mark unrun live checks passed. Packaging requires H05 approval before gate starts assembly.
