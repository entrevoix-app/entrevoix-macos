import Foundation
import XCTest
@testable import Entrevoix
@testable import EntrevoixKit

final class CloudSyncLifecycleStoreTests: XCTestCase {
    @MainActor
    func testM06R5() async throws {
        for identity in ["prompt", "workflow", "dictionary"] {
            let f = try LifecycleFixture()
            defer { f.cleanUp() }
            let app = f.makeApp()
            await workerDrain()
            f.preferences.saved.removeAll()
            let original = app.preferences
            let originalPrompt = try XCTUnwrap(original.cleanupPrompts.first)
            let originalWorkflow = try XCTUnwrap(original.cleanupWorkflows.first)
            let promptID = originalPrompt.id
            let workflowID = originalWorkflow.id
            let oldSave = WorkerGate()
            f.cloud.saveGate = oldSave
            switch identity {
            case "prompt":
                var prompt = try XCTUnwrap(app.preferences.cleanupPrompts.first { $0.id == promptID })
                prompt.instructions = "First instructions"
                XCTAssertNil(app.saveCleanupPrompt(prompt))
            case "workflow":
                var workflow = try XCTUnwrap(app.preferences.cleanupWorkflows.first { $0.id == workflowID })
                workflow.name = "First workflow"
                XCTAssertNil(app.promptLibrary.saveWorkflow(workflow))
            case "dictionary": XCTAssertTrue(app.updateDictationDictionaryTerm("one", to: "first"))
            default: XCTFail("Unexpected identity fixture")
            }
            await oldSave.waitForEntry()
            let dictionary = identity == "dictionary"
            let firstRevision = dictionary ? try XCTUnwrap(f.journal.dictionary).revision : try XCTUnwrap(f.journal.cleanup).revision
            let nextFetch = WorkerGate()
            f.cloud.fetchGate = nextFetch
            switch identity {
            case "prompt":
                var prompt = try XCTUnwrap(app.preferences.cleanupPrompts.first { $0.id == promptID })
                prompt.instructions = "Second instructions"
                XCTAssertNil(app.saveCleanupPrompt(prompt))
            case "workflow":
                var workflow = try XCTUnwrap(app.preferences.cleanupWorkflows.first { $0.id == workflowID })
                workflow.name = "Second workflow"
                XCTAssertNil(app.promptLibrary.saveWorkflow(workflow))
            case "dictionary": XCTAssertTrue(app.updateDictationDictionaryTerm("first", to: "second"))
            default: XCTFail("Unexpected identity fixture")
            }
            let newest = app.preferences
            let expectedCleanup = try XCTUnwrap(f.journal.cleanup)
            let expectedDictionary = try XCTUnwrap(f.journal.dictionary)
            let revision = dictionary ? expectedDictionary.revision : expectedCleanup.revision
            XCTAssertEqual(revision, firstRevision + 1, identity)
            oldSave.release()
            await nextFetch.waitForEntry()

            XCTAssertEqual(app.preferences, newest, identity)
            XCTAssertEqual(f.preferences.value, newest, identity)
            let restarted = CloudSyncJournal(defaults: f.defaults, logger: f.logs)
            if dictionary {
                for state in [try XCTUnwrap(f.journal.dictionary), try XCTUnwrap(restarted.dictionary)] {
                    XCTAssertEqual(state.desired, newest.dictationDictionary)
                    XCTAssertEqual(state.revision, revision)
                    XCTAssertEqual(state.pendingUpserts, ["second"])
                    XCTAssertEqual(state.pendingDeletes, ["one", "first"])
                    XCTAssertEqual(state.order, newest.dictationDictionary)
                }
            } else {
                var editedPrompt = try XCTUnwrap(original.cleanupPrompts.first { $0.id == promptID })
                editedPrompt.instructions = "Second instructions"
                var editedWorkflow = try XCTUnwrap(original.cleanupWorkflows.first { $0.id == workflowID })
                editedWorkflow.name = "Second workflow"
                if identity == "prompt" {
                    XCTAssertEqual(try XCTUnwrap(newest.cleanupPrompts.first { $0.id == promptID }), editedPrompt)
                    XCTAssertEqual(newest.cleanupPrompts.filter { $0.id != promptID }, original.cleanupPrompts.filter { $0.id != promptID })
                    XCTAssertEqual(newest.cleanupWorkflows, original.cleanupWorkflows)
                } else {
                    XCTAssertEqual(try XCTUnwrap(newest.cleanupWorkflows.first { $0.id == workflowID }), editedWorkflow)
                    XCTAssertEqual(newest.cleanupWorkflows.filter { $0.id != workflowID }, original.cleanupWorkflows.filter { $0.id != workflowID })
                    XCTAssertEqual(newest.cleanupPrompts, original.cleanupPrompts)
                }
                for state in [try XCTUnwrap(f.journal.cleanup), try XCTUnwrap(restarted.cleanup)] {
                    XCTAssertEqual(state.desired, newest.library)
                    XCTAssertEqual(state.revision, revision)
                    XCTAssertEqual(state.pendingPromptUpserts, identity == "prompt" ? [editedPrompt] : [])
                    XCTAssertEqual(state.pendingWorkflowUpserts, identity == "workflow" ? [editedWorkflow] : [])
                    XCTAssertEqual(state.pendingPromptDeletes, [])
                    XCTAssertEqual(state.pendingWorkflowDeletes, [])
                    XCTAssertEqual(state.promptOrder, expectedCleanup.promptOrder)
                    XCTAssertEqual(state.workflowOrder, expectedCleanup.workflowOrder)
                }
            }
            nextFetch.release()
            await workerDrain()
            XCTAssertEqual(app.preferences, newest, identity)
            XCTAssertEqual(f.preferences.value, newest, identity)
            if dictionary {
                XCTAssertEqual(f.cloud.remoteTerms, newest.dictationDictionary)
                XCTAssertEqual(f.cloud.dictionarySaves.count, 2)
                XCTAssertEqual(f.journal.dictionary?.pendingUpserts, [])
                XCTAssertEqual(f.journal.dictionary?.pendingDeletes, [])
                XCTAssertNil(f.journal.dictionary?.order)
            } else {
                XCTAssertEqual(f.cloud.remoteLibrary, newest.library)
                XCTAssertEqual(f.cloud.cleanupSaves.count, 2)
                XCTAssertEqual(f.journal.cleanup?.pendingPromptUpserts, [])
                XCTAssertEqual(f.journal.cleanup?.pendingPromptDeletes, [])
                XCTAssertEqual(f.journal.cleanup?.pendingWorkflowUpserts, [])
                XCTAssertEqual(f.journal.cleanup?.pendingWorkflowDeletes, [])
                XCTAssertNil(f.journal.cleanup?.promptOrder)
                XCTAssertNil(f.journal.cleanup?.workflowOrder)
            }
        }
    }

    @MainActor
    func testLocalOrdering() async throws {
        for operation in LifecycleMutation.allCases {
            let f = try LifecycleFixture()
            defer { f.cleanUp() }
            let app = f.makeApp()
            await workerDrain()
            f.preferences.saved.removeAll()
            let old = app.preferences
            let revision = operation.isDictionary ? f.journal.dictionary!.revision : f.journal.cleanup!.revision
            let expected = operation.expected(from: old, imported: f.imported)
            let gate = WorkerGate()
            f.cloud.fetchGate = gate
            var fetchObserved = false
            f.cloud.onFetch = {
                fetchObserved = true
                XCTAssertEqual(f.preferences.value, expected, operation.rawValue)
                XCTAssertEqual(f.preferences.saved.count, 1, operation.rawValue)
                if operation.isDictionary {
                    XCTAssertEqual(f.journal.dictionary?.desired, expected.dictationDictionary)
                    XCTAssertEqual(f.journal.dictionary?.revision, revision + 1)
                } else {
                    XCTAssertEqual(f.journal.cleanup?.desired, expected.library)
                    XCTAssertEqual(f.journal.cleanup?.revision, revision + 1)
                }
            }

            operation.apply(to: app, imported: f.imported)

            XCTAssertEqual(app.preferences, expected, operation.rawValue)
            XCTAssertEqual(f.preferences.saved.map(\.value), [expected], operation.rawValue)
            if operation.isDictionary {
                XCTAssertEqual(f.journal.dictionary?.pendingUpserts, expected.dictationDictionary.filter { !old.dictationDictionary.contains($0) })
                XCTAssertEqual(f.journal.dictionary?.pendingDeletes, old.dictationDictionary.filter { !expected.dictationDictionary.contains($0) })
            } else {
                XCTAssertEqual(f.journal.cleanup?.pendingPromptUpserts, expected.cleanupPrompts.filter { value in old.cleanupPrompts.first { $0.id == value.id } != value })
                XCTAssertEqual(f.journal.cleanup?.pendingPromptDeletes, old.cleanupPrompts.filter { value in !expected.cleanupPrompts.contains { $0.id == value.id } }.map(\.id))
                XCTAssertEqual(f.journal.cleanup?.pendingWorkflowUpserts, expected.cleanupWorkflows.filter { value in old.cleanupWorkflows.first { $0.id == value.id } != value })
                XCTAssertEqual(f.journal.cleanup?.pendingWorkflowDeletes, old.cleanupWorkflows.filter { value in !expected.cleanupWorkflows.contains { $0.id == value.id } }.map(\.id))
            }
            for commit in f.preferences.saved {
                let bytes = try XCTUnwrap(commit.journalBytes)
                let durable = try JSONDecoder().decode(CloudSyncJournal.Payload.self, from: bytes)
                if operation.isDictionary {
                    XCTAssertEqual(durable.dictionary?.desired, expected.dictationDictionary, operation.rawValue)
                    XCTAssertEqual(durable.dictionary?.revision, revision + 1, operation.rawValue)
                } else {
                    XCTAssertEqual(durable.cleanup?.desired, expected.library, operation.rawValue)
                    XCTAssertEqual(durable.cleanup?.revision, revision + 1, operation.rawValue)
                }
            }
            if operation == .rename {
                XCTAssertEqual(f.journal.dictionary?.pendingDeletes, ["one"])
                XCTAssertEqual(f.journal.dictionary?.pendingUpserts, ["renamed"])
            }
            if operation == .deletePrompt {
                XCTAssertEqual(f.journal.cleanup?.pendingPromptDeletes, [old.cleanupPrompts[0].id])
                XCTAssertEqual(f.journal.cleanup?.pendingWorkflowUpserts, expected.cleanupWorkflows)
            }
            await workerDrain()
            XCTAssertTrue(fetchObserved, operation.rawValue)
            XCTAssertTrue(gate.entered, operation.rawValue)
            f.cloud.onFetch = nil
            gate.release()
            await workerDrain()
        }
    }

    @MainActor
    func testUnavailable() async throws {
        for failure in ["corrupt", "future", "encoding"] {
            let f = try LifecycleFixture(failure: failure)
            defer { f.cleanUp() }
            let app = f.makeApp()
            await workerDrain()
            f.preferences.saved.removeAll()
            f.encoding.fail = failure == "encoding"
            let invalidBytes = f.defaults.data(forKey: LifecycleFixture.journalKey)
            let prompt = CleanupPrompt(name: "Private edit", systemImageName: "quote.bubble", instructions: "fixture-private-instructions")
            XCTAssertNil(app.saveCleanupPrompt(prompt))
            XCTAssertTrue(app.addDictationDictionaryTerm("fixture-private-term"))
            let local = app.preferences
            XCTAssertEqual(f.preferences.value, local)
            XCTAssertTrue(local.cleanupPrompts.contains(prompt))
            XCTAssertTrue(local.dictationDictionary.contains("fixture-private-term"))
            let commits = f.preferences.saved.count

            f.cleanup.onRemoteLibrary?(CleanupLibrary(prompts: [f.imported], workflows: []))
            f.dictionary.onRemoteTerms?(["remote-replacement"])
            f.cleanup.refresh()
            f.dictionary.refresh()
            await workerDrain()

            XCTAssertEqual(app.preferences, local, failure)
            XCTAssertEqual(f.preferences.value, local, failure)
            XCTAssertEqual(f.preferences.saved.count, commits, failure)
            XCTAssertTrue(f.cloud.cleanupSaves.isEmpty)
            XCTAssertTrue(f.cloud.dictionarySaves.isEmpty)
            XCTAssertFalse(f.journal.isAvailable)
            if failure == "encoding" {
                XCTAssertTrue(f.defaults.bool(forKey: "entrevoix.cloud-sync-journal.disabled.v1"))
                XCTAssertFalse(CloudSyncJournal(defaults: f.defaults, logger: f.logs).isAvailable)
            } else {
                XCTAssertEqual(f.defaults.data(forKey: LifecycleFixture.journalKey), invalidBytes)
            }
            XCTAssertFalse(f.logs.entries.isEmpty)
            for entry in f.logs.entries {
                XCTAssertFalse(entry.message.contains("fixture-private-instructions"))
                XCTAssertFalse(entry.message.contains("fixture-private-term"))
            }
        }
    }

    @MainActor
    func testRemoteOrigin() async throws {
        let f = try LifecycleFixture()
        defer { f.cleanUp() }
        let app = f.makeApp()
        await workerDrain()
        let original = app.preferences
        var local = original
        local.cleanupPrompts[0].instructions = "Pending instructions"
        local.cleanupPrompts.removeLast()
        local.cleanupWorkflows[0].name = "Pending workflow"
        local.dictationDictionary = ["renamed", "two"]
        XCTAssertTrue(f.journal.recordCleanup(previous: original.library, desired: local.library))
        XCTAssertTrue(f.journal.recordDictionary(previous: original.dictationDictionary, desired: local.dictationDictionary))
        let cleanupRevision = try XCTUnwrap(f.journal.cleanup).revision
        let dictionaryRevision = try XCTUnwrap(f.journal.dictionary).revision
        let remote = CleanupLibrary(prompts: [f.imported] + local.cleanupPrompts, workflows: local.cleanupWorkflows)
        let remoteTerms = ["remote-term"] + local.dictationDictionary
        XCTAssertTrue(f.journal.updateCleanupDesired(remote, revision: cleanupRevision))
        XCTAssertTrue(f.journal.updateDictionaryDesired(remoteTerms, revision: dictionaryRevision))
        f.preferences.saved.removeAll()
        let before = try XCTUnwrap(f.defaults.data(forKey: LifecycleFixture.journalKey))
        let cleanupBefore = try XCTUnwrap(f.journal.cleanup)
        let dictionaryBefore = try XCTUnwrap(f.journal.dictionary)
        XCTAssertEqual(cleanupBefore.pendingPromptUpserts, [local.cleanupPrompts[0]])
        XCTAssertEqual(cleanupBefore.pendingPromptDeletes, [original.cleanupPrompts[1].id])
        XCTAssertEqual(cleanupBefore.pendingWorkflowUpserts, local.cleanupWorkflows)
        XCTAssertEqual(dictionaryBefore.pendingUpserts, ["renamed"])
        XCTAssertEqual(dictionaryBefore.pendingDeletes, ["one"])
        let saves = f.cloud.cleanupSaves.count + f.cloud.dictionarySaves.count

        f.cleanup.onRemoteLibrary?(remote)
        XCTAssertEqual(f.preferences.saved.count, 1)
        XCTAssertEqual(f.preferences.value.library, remote)
        XCTAssertEqual(app.preferences.library, remote)
        XCTAssertEqual(f.preferences.value.dictationDictionary, original.dictationDictionary)
        XCTAssertEqual(f.defaults.data(forKey: LifecycleFixture.journalKey), before)
        f.dictionary.onRemoteTerms?(remoteTerms)
        XCTAssertEqual(f.preferences.saved.count, 2)
        XCTAssertEqual(f.preferences.value.dictationDictionary, remoteTerms)
        XCTAssertEqual(f.preferences.value.library, remote)
        XCTAssertEqual(app.preferences, f.preferences.value)
        XCTAssertTrue(f.preferences.saved.allSatisfy { $0.journalBytes == before })
        await workerDrain()
        XCTAssertEqual(f.preferences.saved.count, 2)
        XCTAssertEqual(f.defaults.data(forKey: LifecycleFixture.journalKey), before)
        XCTAssertEqual(f.cloud.cleanupSaves.count + f.cloud.dictionarySaves.count, saves)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        XCTAssertEqual(try encoder.encode(f.journal.cleanup), try encoder.encode(cleanupBefore))
        XCTAssertEqual(try encoder.encode(f.journal.dictionary), try encoder.encode(dictionaryBefore))
        let restarted = CloudSyncJournal(defaults: f.defaults, logger: f.logs)
        XCTAssertEqual(try encoder.encode(restarted.cleanup), try encoder.encode(cleanupBefore))
        XCTAssertEqual(try encoder.encode(restarted.dictionary), try encoder.encode(dictionaryBefore))
    }

    @MainActor
    func testSelection() async throws {
        let p = LifecycleFixture.prompt
        let q = UUID()
        let valid = CleanupWorkflow(name: "Valid", promptIDs: [p.id])
        let missing = CleanupWorkflow(name: "Missing", promptIDs: [q])
        let deleted = UUID()
        for selection in [CleanupTransformationSelection.prompt(p.id), .workflow(valid.id), .workflow(missing.id), .prompt(deleted)] {
            let f = try LifecycleFixture()
            defer { f.cleanUp() }
            let app = f.makeApp()
            await workerDrain()
            var initial = app.preferences
            initial.activeCleanupSelection = selection
            initial.cleanupEnabled = true
            app.preferencesModel.update(initial, to: .immediate)
            let secrets = app.preferencesModel.providerSecrets
            f.preferences.saved.removeAll()

            f.cleanup.onRemoteLibrary?(CleanupLibrary(prompts: [p], workflows: [valid, missing]))

            let expected: CleanupTransformationSelection = selection == .workflow(valid.id) ? selection : .prompt(p.id)
            XCTAssertEqual(app.preferences.activeCleanupSelection, expected)
            XCTAssertEqual(f.preferences.value.activeCleanupSelection, expected)
            XCTAssertEqual(app.preferences.cleanupWorkflows, [valid, missing])
            XCTAssertEqual(app.preferences.cleanupWorkflows.last?.promptIDs, [q])
            XCTAssertEqual(f.preferences.saved.count, 1)
            XCTAssertEqual(app.preferences.providerCatalog, initial.providerCatalog)
            XCTAssertEqual(app.preferences.selectedSTTProviderID, initial.selectedSTTProviderID)
            XCTAssertEqual(app.preferences.selectedTTTProviderID, initial.selectedTTTProviderID)
            XCTAssertEqual(app.preferencesModel.providerSecrets, secrets)
            XCTAssertTrue(f.keychain.saves.isEmpty)

            f.cleanup.onRemoteLibrary?(CleanupLibrary(prompts: [], workflows: [missing]))
            XCTAssertNil(app.preferences.activeCleanupSelection)
            XCTAssertFalse(app.preferences.cleanupEnabled)
            XCTAssertEqual(app.preferences.cleanupWorkflows, [missing])
            XCTAssertEqual(f.preferences.value, app.preferences)
            XCTAssertTrue(f.keychain.saves.isEmpty)
        }
    }

    @MainActor
    func testAdoption() async throws {
        for language in [InterfaceLanguage.english, .french] {
            for hasWorkflow in [false, true] {
                let f = try LifecycleFixture(unknown: true)
                defer { f.cleanUp() }
                let prompt = CleanupPrompt(id: AppPreferences.defaultCleanupPromptID, name: "Standard", systemImageName: "wand.and.stars", instructions: EntrevoixLocalization.defaultCleanupPrompt(locale: EntrevoixLocalization.locale(for: language)))
                let workflow = CleanupWorkflow(name: "Local workflow", promptIDs: [prompt.id])
                var initial = f.preferences.value
                initial.interfaceLanguage = language
                initial.cleanupPrompts = [prompt]
                initial.cleanupWorkflows = hasWorkflow ? [workflow] : []
                initial.activeCleanupSelection = .prompt(prompt.id)
                initial.cleanupPrompt = prompt.instructions
                initial.cleanupPromptMode = .localizedDefault
                initial.dictationDictionary = []
                f.preferences.value = initial
                f.cloud.remoteLibrary = CleanupLibrary(prompts: [f.imported], workflows: [])
                let bootstrap = WorkerGate()
                let bootstrapEntered = expectation(description: "Cleanup bootstrap entered: \(language), workflow=\(hasWorkflow)")
                f.cloud.bootstrapGate = bootstrap
                f.cloud.onCleanupBootstrap = { bootstrapEntered.fulfill() }
                let gate = WorkerGate()
                f.cloud.saveGate = gate
                let saveEntered = XCTestExpectation(description: "Cleanup save entered: \(language)")
                let saveFinished = XCTestExpectation(description: "Cleanup save finished: \(language)")
                f.cloud.onCleanupSave = { saveEntered.fulfill() }
                f.cloud.onCleanupSaveFinished = { saveFinished.fulfill() }
                let app = f.makeApp(initial: initial)
                let applied = expectation(description: "Merged cleanup applied: \(language), workflow=\(hasWorkflow)")
                let applyRemote = try XCTUnwrap(f.cleanup.onRemoteLibrary)
                f.cleanup.onRemoteLibrary = { library in
                    applyRemote(library)
                    applied.fulfill()
                }

                await fulfillment(of: [bootstrapEntered], timeout: 2)
                XCTAssertTrue(bootstrap.entered)
                XCTAssertEqual(app.preferences.cleanupPrompts, [prompt])
                XCTAssertEqual(app.preferences.cleanupWorkflows, hasWorkflow ? [workflow] : [])
                XCTAssertEqual(app.promptLibrary.differsFromDefault, hasWorkflow)

                if hasWorkflow {
                    XCTAssertEqual(f.journal.cleanup?.pendingPromptUpserts, [prompt])
                    XCTAssertEqual(f.journal.cleanup?.pendingWorkflowUpserts, [workflow])
                } else {
                    XCTAssertEqual(f.journal.cleanup?.pendingPromptUpserts, [])
                    XCTAssertEqual(f.journal.cleanup?.pendingWorkflowUpserts, [])
                }
                XCTAssertEqual(f.journal.cleanup?.pendingPromptDeletes, [])
                XCTAssertEqual(f.journal.cleanup?.pendingWorkflowDeletes, [])
                let publicationPending = !(f.journal.cleanup?.pendingPromptUpserts.isEmpty ?? true)
                    || !(f.journal.cleanup?.pendingWorkflowUpserts.isEmpty ?? true)
                bootstrap.release()
                await fulfillment(of: [applied], timeout: 2)
                if publicationPending {
                    await fulfillment(of: [saveEntered], timeout: 2)
                }
                if hasWorkflow {
                    XCTAssertTrue(gate.entered)
                    XCTAssertEqual(app.preferences.cleanupPrompts, [f.imported, prompt])
                    XCTAssertEqual(app.preferences.cleanupWorkflows, [workflow])
                    XCTAssertEqual(f.cloud.cleanupSaves, [CleanupLibrary(prompts: [f.imported, prompt], workflows: [workflow])])
                } else {
                    XCTAssertEqual(app.preferences.cleanupPrompts, [f.imported])
                    XCTAssertTrue(f.cloud.cleanupSaves.isEmpty)
                }
                gate.release()
                if publicationPending {
                    await fulfillment(of: [saveFinished], timeout: 2)
                }
            }
        }
    }

    @MainActor
    func testValidation() async throws {
        let f = try LifecycleFixture()
        defer { f.cleanUp() }
        let app = f.makeApp()
        await workerDrain()
        let original = app.preferences
        var pending = original
        pending.cleanupPrompts[0].instructions = "Pending instructions"
        pending.cleanupWorkflows[0].name = "Pending workflow"
        pending.dictationDictionary.append("pending-term")
        XCTAssertTrue(f.journal.recordCleanup(previous: original.library, desired: pending.library))
        XCTAssertTrue(f.journal.recordDictionary(previous: original.dictationDictionary, desired: pending.dictationDictionary))
        app.preferencesModel.update(pending, to: .immediate)
        XCTAssertEqual(f.preferences.value, pending)
        XCTAssertEqual(f.journal.cleanup?.pendingPromptUpserts, [pending.cleanupPrompts[0]])
        XCTAssertEqual(f.journal.cleanup?.pendingWorkflowUpserts, pending.cleanupWorkflows)
        XCTAssertEqual(f.journal.dictionary?.pendingUpserts, ["pending-term"])
        f.preferences.saved.removeAll()
        let before = app.preferences
        let bytes = try XCTUnwrap(f.defaults.data(forKey: LifecycleFixture.journalKey))
        let cleanupRevision = f.journal.cleanup?.revision
        let dictionaryRevision = f.journal.dictionary?.revision
        let saves = f.cloud.cleanupSaves.count + f.cloud.dictionarySaves.count
        XCTAssertEqual(app.saveCleanupPrompt(CleanupPrompt(name: "Invalid", systemImageName: "circle", instructions: "text")), .invalidIcon)
        XCTAssertEqual(app.promptLibrary.saveWorkflow(CleanupWorkflow(name: "Invalid", promptIDs: [UUID()])), .missingPrompt)
        XCTAssertFalse(app.addDictationDictionaryTerm("   "))
        XCTAssertFalse(app.addDictationDictionaryTerm("one"))
        XCTAssertFalse(app.updateDictationDictionaryTerm("one", to: "two"))
        await workerDrain()
        XCTAssertEqual(app.preferences, before)
        XCTAssertEqual(f.preferences.value, before)
        XCTAssertTrue(f.preferences.saved.isEmpty)
        XCTAssertEqual(f.defaults.data(forKey: LifecycleFixture.journalKey), bytes)
        XCTAssertEqual(f.journal.cleanup?.revision, cleanupRevision)
        XCTAssertEqual(f.journal.dictionary?.revision, dictionaryRevision)
        XCTAssertEqual(f.cloud.cleanupSaves.count + f.cloud.dictionarySaves.count, saves)
        let restarted = CloudSyncJournal(defaults: f.defaults, logger: f.logs)
        XCTAssertEqual(restarted.cleanup?.desired, pending.library)
        XCTAssertEqual(restarted.dictionary?.desired, pending.dictationDictionary)
        XCTAssertEqual(restarted.cleanup?.pendingPromptUpserts, [pending.cleanupPrompts[0]])
        XCTAssertEqual(restarted.cleanup?.pendingWorkflowUpserts, pending.cleanupWorkflows)
        XCTAssertEqual(restarted.dictionary?.pendingUpserts, ["pending-term"])
    }
}

private extension AppPreferences {
    var library: CleanupLibrary { CleanupLibrary(prompts: cleanupPrompts, workflows: cleanupWorkflows) }
}

private enum LifecycleMutation: String, CaseIterable {
    case savePrompt, importPrompt, deletePrompt, saveWorkflow, deleteWorkflow, reset, add, remove, rename
    var isDictionary: Bool { [.add, .remove, .rename].contains(self) }

    @MainActor
    func apply(to app: AppStore, imported: CleanupPrompt) {
        switch self {
        case .savePrompt:
            var prompt = app.preferences.cleanupPrompts[0]
            prompt.instructions = "Updated instructions"
            XCTAssertNil(app.saveCleanupPrompt(prompt))
        case .importPrompt:
            XCTAssertEqual(try? app.importCleanupPrompts(from: URL(fileURLWithPath: #filePath)).get().importedPrompts, [imported])
        case .deletePrompt: app.deleteCleanupPrompt(id: app.preferences.cleanupPrompts[0].id)
        case .saveWorkflow:
            var workflow = app.preferences.cleanupWorkflows[0]
            workflow.name = "Edited workflow"
            XCTAssertNil(app.promptLibrary.saveWorkflow(workflow))
        case .deleteWorkflow: app.promptLibrary.deleteWorkflow(id: app.preferences.cleanupWorkflows[0].id)
        case .reset: app.resetPromptLibrary()
        case .add: XCTAssertTrue(app.addDictationDictionaryTerm(" added "))
        case .remove: app.removeDictationDictionaryTerm("one")
        case .rename: XCTAssertTrue(app.updateDictationDictionaryTerm("one", to: " renamed "))
        }
    }

    @MainActor
    func expected(from old: AppPreferences, imported: CleanupPrompt) -> AppPreferences {
        var next = old
        switch self {
        case .savePrompt:
            next.cleanupPrompts[0].instructions = "Updated instructions"
            next.cleanupPrompt = "Updated instructions"
            next.cleanupPromptMode = .custom
        case .importPrompt: next.cleanupPrompts.append(imported)
        case .deletePrompt:
            next.cleanupPrompts.removeFirst()
            next.cleanupWorkflows[0].promptIDs = []
            next.activeCleanupSelection = .prompt(next.cleanupPrompts[0].id)
            next.cleanupPrompt = next.cleanupPrompts[0].instructions
            next.cleanupPromptMode = .custom
        case .saveWorkflow: next.cleanupWorkflows[0].name = "Edited workflow"
        case .deleteWorkflow:
            next.cleanupWorkflows = []
            next.cleanupPrompt = next.cleanupPrompts[0].instructions
            next.cleanupPromptMode = .custom
        case .reset:
            let prompt = CleanupPrompt(id: AppPreferences.defaultCleanupPromptID, name: "Standard", systemImageName: "wand.and.stars", instructions: EntrevoixLocalization.defaultCleanupPrompt(locale: EntrevoixLocalization.locale(for: old.interfaceLanguage)))
            next.cleanupPrompts = [prompt]
            next.cleanupWorkflows[0].promptIDs = []
            next.activeCleanupSelection = .prompt(prompt.id)
            next.cleanupPrompt = prompt.instructions
            next.cleanupPromptMode = .localizedDefault
        case .add: next.dictationDictionary.append("added")
        case .remove: next.dictationDictionary.removeFirst()
        case .rename: next.dictationDictionary[0] = "renamed"
        }
        return next
    }
}

@MainActor
private final class LifecycleFixture {
    static let journalKey = "entrevoix.cloud-sync-journal.v1"
    static let prompt = CleanupPrompt(name: "P", systemImageName: "quote.bubble", instructions: "Original instructions")
    let suite = "CloudSyncLifecycleStoreTests.\(UUID().uuidString)"
    let defaults: UserDefaults
    let logs = AppLogStore()
    let encoding = LifecycleEncoding()
    let journal: CloudSyncJournal
    let preferences: LifecyclePreferences
    let keychain: SecretStoreSpy
    let cloud = LifecycleCloud()
    let cleanup: CleanupLibraryCloudSync
    let dictionary: DictationDictionaryCloudSync
    let imported = CleanupPrompt(name: "Imported", systemImageName: "quote.bubble", instructions: "Imported instructions")

    init(failure: String? = nil, unknown: Bool = false) throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        var initial = AppPreferences(interfaceLanguage: .english)
        let provider = RemoteProviderProfile.openAI()
        initial.providerCatalog = [.remote(provider)]
        initial.selectedSTTProviderID = .remote(provider.id)
        initial.selectedTTTProviderID = .remote(provider.id)
        initial.cleanupPrompts = [Self.prompt, CleanupPrompt(name: "Fallback", systemImageName: "sparkles", instructions: "Fallback instructions")]
        initial.cleanupWorkflows = [CleanupWorkflow(name: "W", promptIDs: [Self.prompt.id])]
        initial.activeCleanupSelection = .prompt(Self.prompt.id)
        initial.cleanupPrompt = Self.prompt.instructions
        initial.cleanupPromptMode = .custom
        initial.dictationDictionary = ["one", "two"]
        initial.trimLeadingAndTrailingSilence = false
        initial.reduceLongInternalPauses = false
        preferences = LifecyclePreferences(initial, defaults: defaults)
        keychain = SecretStoreSpy(secrets: [provider.id: "fixture-secret"])
        if failure == "corrupt" || failure == "future" {
            defaults.set(Data((failure == "corrupt" ? "not-json" : "{\"version\":2}").utf8), forKey: Self.journalKey)
        }
        if failure == "encoding" {
            let encoding = encoding
            journal = CloudSyncJournal(defaults: defaults, logger: logs, encoder: { payload in
                if encoding.fail { throw NSError(domain: "fixture-private-instructions", code: 1) }
                return try JSONEncoder().encode(payload)
            })
        } else {
            journal = CloudSyncJournal(defaults: defaults, logger: logs)
        }
        if !unknown && (failure == nil || failure == "encoding") {
            XCTAssertTrue(journal.recordCleanup(previous: CleanupLibrary(prompts: [], workflows: []), desired: initial.library))
            XCTAssertTrue(journal.acknowledgeCleanup(initial.library, revision: journal.cleanup!.revision))
            XCTAssertTrue(journal.recordDictionary(previous: [], desired: initial.dictationDictionary))
            XCTAssertTrue(journal.acknowledgeDictionary(initial.dictationDictionary, revision: journal.dictionary!.revision))
        }
        cloud.remoteLibrary = initial.library
        cloud.remoteTerms = initial.dictationDictionary
        cleanup = CleanupLibraryCloudSync(store: cloud, journal: journal, logger: logs)
        dictionary = DictationDictionaryCloudSync(store: cloud, journal: journal, logger: logs)
    }

    func makeApp(initial: AppPreferences? = nil) -> AppStore {
        let permissions = PermissionSpy()
        let recorder = AppRecorderSpy()
        let delivery = AppDeliverySpy()
        let preferencesSnapshot = PreferencesSnapshot(initial ?? preferences.value)
        let coreSecrets = MemorySecretStore()
        let dependencies = DictationDependencies(audioRecorder: recorder, microphonePermission: permissions, textDelivery: delivery, logger: logs, preferences: preferencesSnapshot, secrets: coreSecrets, localSpeech: AppTranscriberSpy(), localCleanup: AppCleanerStub())
        let coordinator = DictationCoordinator(dependencies: dependencies)
        let connection = ConnectionTestCoordinator(dependencies: dependencies, dictation: coordinator)
        return AppStoreFactory.make(dependencies: AppStoreDependencies(coordinator: coordinator, connectionTest: connection, textDelivery: delivery, cleanupPromptExportReader: LifecycleExport(prompt: imported), preferencesStore: preferences, preferencesSnapshot: preferencesSnapshot, coreSecrets: coreSecrets, recordingRetention: RecordingRetentionStore(preferencesStore: LifecycleRetention()), recordingsFolderOpener: LifecycleFolderOpener(), keychain: keychain, hotkeys: HotkeySpy(), launchAtLogin: LaunchAtLoginSpy(), feedback: FeedbackSpy(), listeningIndicator: ListeningIndicatorSpy(), permissions: permissions, cleanupLibraryCloudSync: cleanup, dictationDictionaryCloudSync: dictionary, logStore: logs, now: { .distantPast }), initialPreferences: initial ?? preferences.value)
    }

    func cleanUp() { defaults.removePersistentDomain(forName: suite) }
}

private final class LifecyclePreferences: PreferencesStoring {
    struct Commit {
        let value: AppPreferences
        let journalBytes: Data?
    }
    var value: AppPreferences
    var saved: [Commit] = []
    let defaults: UserDefaults
    init(_ value: AppPreferences, defaults: UserDefaults) { self.value = value; self.defaults = defaults }
    func load() -> PreferencesLoadResult { .loaded(value) }
    func save(_ preferences: AppPreferences) {
        value = preferences
        saved.append(Commit(value: preferences, journalBytes: defaults.data(forKey: "entrevoix.cloud-sync-journal.v1")))
    }
    func reset() { XCTFail("Unexpected preference reset") }
}

private struct LifecycleExport: CleanupPromptExportReading {
    let prompt: CleanupPrompt
    func readExport(at url: URL) throws(CleanupPromptImportError) -> CleanupPromptExport { CleanupPromptExport(prompts: [prompt]) }
}

private final class LifecycleRetention: RecordingRetentionPreferencesStoring {
    func loadDeleteAudioAfterTranscription() -> Bool { true }
    func saveDeleteAudioAfterTranscription(_ enabled: Bool) {}
}

private final class LifecycleEncoding {
    var fail = false
}

@MainActor
private final class LifecycleFolderOpener: RecordingsFolderOpening {
    func openRecordingsFolder() throws { XCTFail("Unexpected folder open") }
}

@MainActor
private final class LifecycleCloud: CleanupLibraryCloudStoring, DictationDictionaryCloudStoring {
    var remoteLibrary = CleanupLibrary(prompts: [], workflows: [])
    var remoteTerms: [String] = []
    var cleanupSaves: [CleanupLibrary] = []
    var dictionarySaves: [[String]] = []
    var fetchGate: WorkerGate?
    var saveGate: WorkerGate?
    var bootstrapGate: WorkerGate?
    var onCleanupBootstrap: (() -> Void)?
    var onCleanupSave: (() -> Void)?
    var onCleanupSaveFinished: (() -> Void)?
    var onFetch: (() -> Void)?
    func ensureSubscription(id: String) async throws {}
    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary {
        onCleanupBootstrap?()
        let gate = bootstrapGate
        bootstrapGate = nil
        if let gate { await gate.wait() }
        return remoteLibrary
    }
    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String] { remoteTerms }
    func fetchLibrary() async throws -> CleanupLibrary? {
        onFetch?()
        let gate = fetchGate
        fetchGate = nil
        if let gate { await gate.wait() }
        return remoteLibrary
    }
    func fetchTerms() async throws -> [String]? {
        onFetch?()
        let gate = fetchGate
        fetchGate = nil
        if let gate { await gate.wait() }
        return remoteTerms
    }
    func saveLibrary(_ library: CleanupLibrary, replacing previous: CleanupLibrary?) async throws {
        cleanupSaves.append(library)
        onCleanupSave?()
        let gate = saveGate
        saveGate = nil
        if let gate { await gate.wait() }
        remoteLibrary = library
        onCleanupSaveFinished?()
    }
    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws {
        dictionarySaves.append(terms)
        let gate = saveGate
        saveGate = nil
        if let gate { await gate.wait() }
        remoteTerms = terms
    }
}
