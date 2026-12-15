# Entrevoix audit remediation

Frozen program plan under D001. Amendments require new DECISIONS.md entry; execution not started.

## Vision
A user can dictate, cancel, stop, and restart without stale work changing another session or bypassing secure-field checks.
A user can edit providers, prompts, workflows, and dictionary terms without silent credential/settings loss or stale cloud overwrite.
Cloud libraries remain complete and correctly ordered; every cloud write failure remains visible and retryable.
Maintainers can run reliable gates, follow current setup instructions, and maintain one copy of equivalent tests/helpers/feature APIs.
Deliver all 13 audit fixes plus explicitly selected documentation, duplicate-test/helper, and Store-forwarding cleanup; no application code is written during planning.

## Stack
- Language / runtime: Swift tools 6.2, full Xcode 26 with Swift 6.3 and macOS 26 SDK. Shell scripts Bash/zsh; new coverage fixture checks use Python 3 standard library. Existing coverage script requires `jq`; LLVM tools from `xcrun`. Python 3, jq, Xcode must be available before execution; M01 diagnoses missing prerequisites, never silently switches SDK.
- Framework(s): SwiftUI, Observation, AppKit, Core Audio/AVFoundation, Speech, Foundation Models, Security, CloudKit, Foundation networking. KeyboardShortcuts 1.10.0 and Sparkle 2.9.5 remain exact-pinned.
- Data / storage: UserDefaults versioned preferences; macOS Keychain API/OAuth secrets; temporary WAVs; optional private recording archive; private CloudKit per-record libraries with existing marker/tombstone schema.
- Package manager: SwiftPM. Install/resolve: `swift package resolve` and `swift package --package-path Vendor/entrevoix-shared resolve`. No dependency/version upgrades.
- Test runner: XCTest and Swift Testing. Root tests: `swift test -Xswiftc -warnings-as-errors`; shared-package tests: `swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors`; scoped suites use `swift test -Xswiftc -warnings-as-errors --filter '<SuitePattern>'` or shared-package equivalent. Root and shared package tests must both run from M01 onward. Canonical parity commands created by M09: `python3 Scripts/check-test-parity.py --self-test`, `python3 Scripts/check-test-parity.py`, `python3 Scripts/check-test-parity.py --check-docs`. Inventory command when needed: `swift test list` and `swift test --package-path Vendor/entrevoix-shared list`.
- Lint / format / typecheck: Typecheck/build: `swift build -Xswiftc -warnings-as-errors`; shared build: `swift build --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors`. Architecture lint: `./Scripts/check-architecture.sh`; release-script regression check: `./Scripts/test-release-channel.sh`. Coverage: `./Scripts/check-coverage.sh`, with unchanged 85% core and 80% selected application thresholds; M01 repairs this currently failing gate. Coverage fixture check created by M01: `python3 Scripts/test-coverage.py`. Repository audits use Git/grep (`git ls-files`, `git grep -qE`) and leak check `git status --short --untracked-files=all`; secret scans report only success/failure, never matching values. No existing Swift formatter; no new style-only formatting gate. Development: `./Scripts/run-app.sh`. CI-only assembly: `ENTREVOIX_ALLOW_ADHOC_SIGNING=1 ENTREVOIX_SKIP_OPEN=1 ./Scripts/run-app.sh`; bundle verification: `./Scripts/verify-app-bundle.sh "$(swift build --show-bin-path)/Entrevoix.app"`. Never use `swift run Entrevoix` for behavior validation.
- Forbidden: New dependencies, targets, HTTP/recording layers, generic sync frameworks, live-service test requirements, reduced coverage thresholds, remote shared-package migration, manual shell exports needed by gates.

## Constraints
- Target remains macOS 26; shared package retains iOS 26 compatibility and all exported public APIs. New overloads permitted; existing request-taking coordinator methods remain compatible.
- One user per Mac; simultaneous devices share same private iCloud container. No server, application roles, money flows, or new account system. Preserve OAuth state/PKCE, Keychain-only secrets, TCC permissions, stable bundle identifier, signing/entitlements, launch/login, Sparkle.
- Preserve provider UUIDs, API keys, custom prompts/workflows/dictionary terms, preference schema compatibility, cleanup policies, audio/output settings, current CloudKit record types/IDs/markers/tombstones. No destructive reset or remote schema migration.
- Failed Keychain reads never authorize complete-map secret writes; future preference schema checked before full decode; no raw secret/provider text logged. Any new error UI uses existing generic localized patterns, English and French catalogs.
- Missing/unknown focus means clipboard fallback; recognized secure fields never receive automatic paste. Preserve native replacement, known web-editor paste, pasteboard-change-count restoration, caret behavior, Accessibility support and keyboard access.
- Cancellation/stale tasks may delete only their own capture and release only their own lease. Watchdog remains 10 minutes; minimum capture 250 ms; shortcut debounce 150 ms. Stop/finish use frozen request even if provider selection becomes invalid.
- Cloud policy: preserve durable pending local edits, merge unrelated remote edits, pending local edit wins same-item conflict until confirmed saved. Pending deletion beats remote update of same item. Unrelated remote items never inferred deleted from stale snapshots. Late fetches/saves cannot clear newer pending edits. No new conflict UI or sync framework.
- Initial journal adoption: unknown baseline is not permission to delete remote items. Existing customized local content becomes pending upserts merged with remote; untouched fresh defaults do not overwrite existing cloud items. Record ordering uses remote unchanged order followed by pending local order, with stable ID/term tie-breaks. Detailed merge algorithm belongs to M06.
- Logs retain last 1,000 entries in chronological order; no new persistence. Automated stress check: 10,000 appends leaves exactly newest 1,000; no timing benchmark requirement.
- Automated gates require no microphone, Accessibility, browser, network provider, Keychain prompt, or real CloudKit account. Use deterministic continuations, injected clocks and adapter-local fakes. Root dependencies may need network only for SwiftPM resolution.
- Full Xcode, Python 3, jq, Git and uv available locally; gates run from worktree root without manual exports. No service containers or `.env` secrets file needed: app uses Keychain and Apple services, tests use isolated fixtures. Never create real credentials. Generated reports/coverage/tests stay under ignored `.build/` or temporary directories with cleanup.
- Live app assembly stops every running Entrevoix instance. Explicit human approval before assembly, OAuth login, real test-account CloudKit edits or cross-device validation. Never operate on production iCloud data during tests; no release deployment.
- No performance/LOC targets invented for unrelated areas. Smallest complete corrections; private helpers only where proven duplicate behavior. Stable public package boundaries; no additional production target or abstraction solely for test convenience.

## Conventions
- Layout: SwiftPM executable in `Sources/Entrevoix/`; local shared package in `Vendor/entrevoix-shared/`, not remote tagged dependency despite older documentation. App composition, Presentation Stores/views, system adapters remain separate.
- Naming: Preserve existing symbols and repository branch convention `d9beuD/<type>/<description>`.
- Errors: Typed errors at technical boundaries; propagate per-record failures, preserve local pending work, log generic safe summaries only. Never suppress a failed gate or bless changed defective behavior. Unknown public API or data schema change escalates.
- Tests: Regression before implementation. Core behavior canonical under `Vendor/entrevoix-shared/Tests/EntrevoixCoreTests/`; adapter/system integration under root `Tests/EntrevoixTests/`. M09 consolidates equivalent root core copies after inventory and parity proof; union all unique cases first. Prior audit ran 340 root tests successfully; architecture and release-channel checks passed. Coverage command failed because selected report omitted executable-target sources. Evidence is prior-session evidence, not a fresh planning run.
- Execution: L2 reads PROJECT, ROADMAP, own spec; one contract run per numbered task. Track task state; do not widen Owns, change interfaces, or weaken acceptance without escalation. L1 writes only program documents. Program documents currently gitignored by `.opencode/`; M01 makes only `.opencode/program/` trackable, leaves contract/work artifacts ignored. No implicit commits or release publication requested.

Existing-code map:
- Swift tools 6.2, Xcode 26 / Swift 6.3, macOS 26; SwiftUI/AppKit menu-bar app.
- Root executable consumes local vendored Core, Apple, OpenAI products; KeyboardShortcuts 1.10.0 and Sparkle 2.9.5 exact-pinned.
- Main flow: hotkey → frozen request → microphone/WAV → optional trim → STT → optional cleanup → delivery → temporary-file deletion.
- Persistence: versioned UserDefaults JSON, Keychain secrets, opt-in recording archive, CloudKit per-record libraries; one user per Mac, multiple devices per iCloud account.
- Tooling: SwiftPM build/test, coverage/architecture/release-channel scripts, GitHub CI/release, signed-app assembly; no application code changed by audit or planning.

## Out of scope
- No UI redesign, new dictation/provider features, new platform support, dependency upgrades, new architectural layers, or additional production targets.
- No release publishing, notarization submission, changes to real iCloud data during automated gates, or live credentials required for tests.
- No wholesale shared-package API removal, remote-package migration, data resets, removal of non-equivalent tests, or arbitrary refactors discovered during execution.
- Broader cleanup limited to stale setup/architecture documentation, equivalent duplicated tests/helpers, and redundant AppStore forwarding APIs with migrated callers and tests. New defects outside approved scope require escalation.

## Glossary
| Term | Definition |
|------|------------|
| Audit finding | One of 13 numbered findings in prior repository audit; full cases will be embedded in milestone specs, never rely on chat history. |
| Frozen request | Provider, cleanup, output and audio-processing configuration captured when recording starts; never replaced by later settings. |
| Session lease | Token identifying one owner of exclusive recording/testing access; old work cannot release newer token. |
| Confirmed cloud snapshot | Complete all-page read or all-record successful save; partial results never count as confirmed. |
| Pending edit | Journaled local upsert/delete/order change not yet confirmed saved; remains authoritative for its item until acknowledged. |
| Journal | Separate versioned local sync metadata in UserDefaults; acknowledged baselines and pending desired state, no credentials/audio/transcripts. |
| Tombstone | Existing cloud record marking deletion; must be read across all pages and must not be purged in this program. |
| Canonical test | Sole maintained copy of a behavior test after union/parity proof; root CI must continue executing it. |
