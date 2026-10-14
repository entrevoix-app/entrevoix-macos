# M06 — durable-cloud-edits

## Goal
F03: local edits survive slow fetches, failed/partial cloud writes, cancellation and restart; unrelated remote edits merge instead of disappearing.
Pending local edit/delete wins same-item conflict until its exact revision is confirmed saved.

## Scope
- In: Separate versioned sync journal, serialized per-library synchronization, merge/revision guards, preference mutation wiring, safe diagnostics and deterministic restart/race tests.
- Out: CloudKit schema changes, tombstone purge, conflict UI, generic sync framework, provider/secret persistence, polling service, real-account test gate.

## Owns
- `Sources/Entrevoix/Adapters/Persistence/CleanupLibraryCloudSync.swift`
- `Sources/Entrevoix/Adapters/Persistence/DictationDictionaryCloudSync.swift`
- `Sources/Entrevoix/Adapters/Persistence/CloudSyncJournal.swift`
- `Sources/Entrevoix/Presentation/Stores/CloudSyncLifecycleStore.swift`
- `Sources/Entrevoix/Presentation/Stores/PromptLibraryStore.swift`
- `Sources/Entrevoix/Presentation/Stores/AppStore.swift`
- `Sources/Entrevoix/Presentation/Stores/AppStoreFactory.swift`
- `Sources/Entrevoix/Presentation/Stores/AppStoreDependencies.swift`
- `Sources/Entrevoix/App/CompositionRoot.swift`
- `Sources/Entrevoix/Resources/Localizable.xcstrings`
- `Tests/EntrevoixTests/Adapters/CleanupLibraryCloudSyncTests.swift`
- `Tests/EntrevoixTests/Adapters/DictationDictionaryCloudSyncTests.swift`
- `Tests/EntrevoixTests/Adapters/CloudSyncJournalTests.swift`
- `Tests/EntrevoixTests/App/CloudSyncLifecycleStoreTests.swift`
- `Tests/EntrevoixTests/App/LocalizationTests.swift`

## Interfaces
- Provides: None externally; journal structs/storage/seams private or adapter-internal, all callers owned here.
- Consumes: I-CONFIRMED-CLOUD (M03), I-LOCAL-PREFERENCES (M02). Preserve existing AppStore feature references while editing app-wide mutations; do not change behavior/API of Store files owned by parallel M07. No use of new M07 behavior required.

## Tasks
Recovery protocol (D007; explicit user decision):
- Current `ms/M06` checkout reserved exclusively for program through reconstruction, FIX/re-review and remaining M06 gates. No unrelated agent/GUI writes, branch moves, resets or worktree creation. Only authorized sequential M06 contract workers write owned source/tests; conductor maintains execution state. Preserve existing work and saved report commit `49d2b55`; never restore its branch copy of `state.yaml` over live conductor state. H03 remains approved; attempts remain 1 when returned to pending.
- Tasks 1–2 source/tests disappeared; historical DONE/PASS invalid for current checkout. Read `.opencode/work/M06-durable-journal/contract.md` and `.opencode/work/M06-serialized-merge-workers/contract.md` as reconstruction references only. L2 records recovery in its contracts, repeats regression-before-implementation, reconstruction, fresh task gates and correctness/security/contract review for each recovered task. No task skipped on historical evidence. All frozen persisted fields/keys/version, schemas, shared interfaces, Owns and A1–A6 unchanged. No source/report restoration by architect.
- Task 2 mandatory F1 regression/FIX: confirmed `[1]`, local publish `[1,2]`, fetch `[1,4]`, visible merged callback `[4,1,2]`, suspended save; user deletes visible remote-added `4` by publishing `[1,2]`. Record deletion as newer pending intent; old save completion cannot acknowledge it or restore `4`; next fresh fetch/save and restart preserve deletion. Cover dictionary and cleanup prompt/workflow identities with controlled continuations.
- Task 2 mandatory F2 regression/FIX: legacy `[4]`, no V2 marker, pending local `[2]`; bootstrap migration fails before records written. Refresh retry must complete confirmed bootstrap/migration before publishing merged `[4,2]`; never create authoritative V2 `[2]` that hides legacy `4`. Retain pending work on repeated migration failure; no unconfirmed remote callback. Cover cleanup prompts and workflows; preserve existing dictionary legacy behavior.
- Preserve task-2 A5 fixture correction in both wrapper suites: subsequent edit extends currently visible merged snapshot, `case "edit": f.publish((f.callbacks.last ?? ["2"]) + ["3"])`; do not implicitly delete remote `4` while asserting retention. Protected assertions remain unchanged. Reproduce F1/F2 failures before FIX, then rerun recovered task-1/task-2 gates and post-FIX correctness/security/contract review; resolve every confirmed finding. Prior claimed fixes lack final review clearance. Only then begin tasks 3–4.
- Before task completion, compare discovered tests with contract acceptance/regression inventory and record fresh executed test counts; missing required suites/cases fail even when filtered command exits 0. Final gates require all five named suites present and executed, full root/shared tests, unchanged coverage and architecture checks. Historical 23-test/19-test summaries never substitute for current evidence. New unexplained checkout/artifact/state loss stops execution and escalates; no reconstruction loop against active external mutation.

1. `durable-journal` — Add @MainActor CloudSyncJournal injected once from CompositionRoot into both wrappers; no concrete construction in Presentation. Store known Codable payload in separate UserDefaults key `entrevoix.cloud-sync-journal.v1`, version integer 1. Never embed in AppPreferences or bump preference schema. Internal cleanup journal fields: `confirmed: CleanupLibrary?`, `desired: CleanupLibrary`, `revision: UInt64`, `pendingPromptUpserts: [CleanupPrompt]`, `pendingPromptDeletes: [UUID]`, `pendingWorkflowUpserts: [CleanupWorkflow]`, `pendingWorkflowDeletes: [UUID]`, `promptOrder: [UUID]?`, `workflowOrder: [UUID]?`. Internal dictionary fields: `confirmed: [String]?`, `desired: [String]`, `revision: UInt64`, `pendingUpserts: [String]`, `pendingDeletes: [String]`, `order: [String]?`. Root payload has `version`, optional `cleanup`, optional `dictionary`. Arrays encode deterministic order; upserts deduplicate by identity, last explicit local operation wins, upsert removes pending delete and delete removes pending upsert. Persist pending intent before preference commit/publish; acknowledgments persist baseline only for same captured revision. Existing wrappers' `init(store:)` remains usable with isolated in-memory journal/no-op safe logger for existing tests, while production always receives persistent shared journal/logStore explicitly. Never default tests to standard UserDefaults. Future/corrupt journal bytes preserved: disable remote apply/write for affected journal, retain local preference editing and safe diagnostic, no reset/seeding. Persist disabled-sync flag under `entrevoix.cloud-sync-journal.disabled.v1` if journal serialization fails, so restart cannot silently replace unsaved local preferences; recovery requires human decision, not automatic destructive repair. Journal contains prompts/dictionary only, no credentials/audio/transcripts.
2. `serialized-merge-workers` — Both wrappers independently replace cancel-and-replace publish/fetch tasks with one serialized worker plus monotonic local revision/queued-work state. Local edit records delta versus previous desired state, not versus stale cloud snapshot. Refresh/start/save completion capture revision; late results merge through current pending edits, never clear newer intent. Fetch fresh confirmed remote before each pending publication; merge remote + explicit pending upserts/deletes and pending order; pass merged desired plus fresh remote to I-CONFIRMED-CLOUD save. Remote-only items retained; local pending delete beats remote same-ID update; local pending upsert beats remote same-ID delete/update; unchanged remote content/order retained. Pending ordering: unaffected remote items keep remote relative order first; remaining pending-order IDs follow local order; invalid/deleted order IDs filtered; stable UUID/term tie-break only for truly unordered items. Dictionary identity is exact normalized term; rename journals delete old + upsert new. A successful old save may update confirmed evidence but never acknowledge newer revision; next queued run fetches and publishes newer pending work. Failed/partial write retains full pending revision, fresh read before retry, safe error; retries on startup, explicit refresh or subsequent local edit (no unrequested timer/polling). Subscription failure logged separately and cannot prevent safe read/retry. Start with unknown baseline: customized existing local items become pending upserts, no inferred remote deletes; untouched fresh defaults do not overwrite cloud. Keep legacy bootstrap path; apply imported legacy cloud only after complete confirmed read/migration, merged with pending local work.
3. `mutation-and-origin-wiring` — PromptLibraryStore builds coherent next preference snapshot for save/import/delete/workflow/reset, journals old→new library before one immediate preference commit, then requests worker. AppStore dictionary add/remove/rename follows same order. CloudSyncLifecycleStore applies already-merged remote snapshots through I-LOCAL-PREFERENCES with explicit remote origin; never republishes them as local edits. Normalize active cleanup references, preserve valid active selection; missing referenced prompt keeps workflow invalid rather than inventing/deleting instructions. Compose journal/logStore through owned app wiring; app-level methods/feature reference signatures unchanged. Generic safe diagnostic reports fetch/save/journal/subscription failure and pending state, never payload names/instructions/terms. If adding user-visible diagnostics, both en/fr strings and LocalizationTests mandatory; no conflict UI. Journal-unavailable mode retains local preferences and prevents cloud replacement; tests assert this behavior. One snapshot commit avoids intermediate multi-field cloud publication.
4. `race-restart-regressions` — Controlled continuations/fake stores; no clock sleeps/live CloudKit. Each wrapper tests refresh-old→local-edit→publish-success→old-refresh-return, old-save-completion after newer local edit, overlapping local changes serialized, save partial/operation failure, retry, restart with pending delta, delete/rename survives restart, initial unknown baseline with unrelated remote items, fresh default import, same-item conflict and unrelated cross-device changes. Reconstruct persistent journal with isolated UserDefaults suite to prove durable pending state; corrupt/future bytes preserved and sync inert. Integration tests prove mutation journals before prefs write/publish, remote applies do not create new pending changes, publication ack cannot clear newer intent. Existing baseline-only wrapper tests may change expected merged result per approved policy, never weaken protected-edit cases.

## Acceptance
- A1. Both cloud-sync suites reproduce late refresh overwrite and prove current local edit remains after old result; remote unrelated item remains; same-item pending upsert/delete wins as D003.
- A2. Newer local revision remains pending after older save completes; worker never performs two simultaneous saves for same library; failure/missing-record result retains pending changes and retry confirms exact newest state.
- A3. CloudSyncJournalTests reconstruct storage and preserve pending add/edit/delete/order/rename across restart; initial unknown baseline never deletes unrelated remote record; default-only fresh install imports cloud without overwriting it.
- A4. CloudSyncLifecycleStoreTests prove one coherent local snapshot is journaled before persistence/publish, remote origin never republishes, active cleanup selection normalized without corrupting provider/secret settings.
- A5. Future/corrupt journal preserved byte-for-byte, cloud writes/applies disabled, local preference edits retained, safe diagnostic emitted; serialization failure persists disabled flag. No credential/prompt/term values in diagnostics, no AppPreferences/cloud schema change.
- A6. Subscription failure does not silently block fetch/retry; generic diagnostic + retained pending work tested. Optional new UI strings have en/fr values and localization regression. Full root/shared tests and unchanged coverage pass.

## Gate
```sh
swift build -Xswiftc -warnings-as-errors
swift test list | grep -Fq 'CleanupLibraryCloudSyncTests'
swift test list | grep -Fq 'DictationDictionaryCloudSyncTests'
swift test list | grep -Fq 'CloudSyncJournalTests'
swift test list | grep -Fq 'CloudSyncLifecycleStoreTests'
swift test list | grep -Fq 'LocalizationTests'
swift test -Xswiftc -warnings-as-errors --filter 'CleanupLibraryCloudSyncTests|DictationDictionaryCloudSyncTests|CloudSyncJournalTests|CloudSyncLifecycleStoreTests|LocalizationTests'
swift test -Xswiftc -warnings-as-errors
swift test --package-path Vendor/entrevoix-shared -Xswiftc -warnings-as-errors
./Scripts/check-coverage.sh
./Scripts/check-architecture.sh
```

## Budget
- Max attempts: 3
- Escalate when: local-wins merge needs changed cloud schema/shared interface, journal recovery policy requires new product UI, or integration requires edits outside Owns. No generic engine or weakening protected pending edits. H03 before journal work; live cross-device validation H04 approved test account only.
