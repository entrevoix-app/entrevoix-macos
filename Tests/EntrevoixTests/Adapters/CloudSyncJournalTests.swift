import Foundation
import XCTest
@testable import Entrevoix
@testable import EntrevoixKit

final class CloudSyncJournalTests: XCTestCase {
    private let journalKey = "entrevoix.cloud-sync-journal.v1"
    private let disabledKey = "entrevoix.cloud-sync-journal.disabled.v1"

    @MainActor
    func testM06R3() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        let logger = JournalLogger()
        let journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        let values = JournalLibraryFixture()
        let x = CleanupWorkflow(name: "Removed workflow", promptIDs: [values.q.id])
        var renamedP = values.p
        renamedP.name = "Renamed prompt"
        let newP = CleanupPrompt(name: "New prompt", systemImageName: "sparkles", instructions: "New instructions")
        var renamedW = values.w
        renamedW.name = "Renamed workflow"
        let newW = CleanupWorkflow(name: "New workflow", promptIDs: [newP.id])
        let confirmed = CleanupLibrary(prompts: [values.p, values.q], workflows: [values.w, x])
        let desired = CleanupLibrary(prompts: [renamedP, newP], workflows: [renamedW, newW])
        XCTAssertTrue(journal.recordCleanup(previous: CleanupLibrary(prompts: [], workflows: []), desired: confirmed))
        XCTAssertTrue(journal.acknowledgeCleanup(confirmed, revision: try XCTUnwrap(journal.cleanup).revision))
        XCTAssertTrue(journal.recordCleanup(previous: confirmed, desired: desired))
        let revision = try XCTUnwrap(journal.cleanup).revision

        let restarted = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        let state = try XCTUnwrap(restarted.cleanup)
        XCTAssertTrue(restarted.isAvailable)
        XCTAssertEqual(state.confirmed, confirmed)
        XCTAssertEqual(state.desired, desired)
        XCTAssertEqual(state.revision, revision)
        XCTAssertEqual(state.pendingPromptUpserts, [renamedP, newP])
        XCTAssertEqual(state.pendingPromptDeletes, [values.q.id])
        XCTAssertEqual(state.pendingWorkflowUpserts, [renamedW, newW])
        XCTAssertEqual(state.pendingWorkflowDeletes, [x.id])
        XCTAssertEqual(state.promptOrder, [renamedP.id, newP.id])
        XCTAssertEqual(state.workflowOrder, [renamedW.id, newW.id])
        XCTAssertTrue(logger.messages.isEmpty)
    }

    @MainActor
    func testCleanupRestart() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        let logger = JournalLogger()
        let journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        let values = JournalLibraryFixture()

        XCTAssertTrue(journal.recordCleanup(previous: values.original, desired: values.intermediate))
        XCTAssertTrue(journal.recordCleanup(previous: values.intermediate, desired: values.desired))

        let restarted = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        XCTAssertTrue(restarted.isAvailable)
        let state = try XCTUnwrap(restarted.cleanup)
        XCTAssertEqual(state.revision, 2)
        XCTAssertEqual(state.desired, values.desired)
        XCTAssertNil(state.confirmed)
        XCTAssertEqual(state.pendingPromptUpserts, [values.editedP, values.q])
        XCTAssertEqual(state.pendingWorkflowUpserts, [values.w])
        XCTAssertEqual(state.pendingPromptDeletes, [])
        XCTAssertEqual(state.pendingWorkflowDeletes, [])
        XCTAssertEqual(state.promptOrder, [values.q.id, values.p.id])
        XCTAssertEqual(state.workflowOrder, [values.w.id])
        XCTAssertTrue(logger.messages.isEmpty)
    }

    @MainActor
    func testDictionaryRestart() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        let logger = JournalLogger()
        let journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        XCTAssertTrue(journal.recordDictionary(previous: [" old ", "keep"], desired: ["new", "keep"]))
        XCTAssertTrue(journal.recordDictionary(previous: ["new", "keep"], desired: ["keep", "new"]))

        let restarted = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        XCTAssertTrue(restarted.isAvailable)
        let state = try XCTUnwrap(restarted.dictionary)
        XCTAssertEqual(state.revision, 2)
        XCTAssertEqual(state.desired, ["keep", "new"])
        XCTAssertNil(state.confirmed)
        XCTAssertEqual(state.pendingUpserts, ["new"])
        XCTAssertEqual(state.pendingDeletes, ["old"])
        XCTAssertEqual(state.order, ["keep", "new"])
        XCTAssertTrue(logger.messages.isEmpty)
    }

    @MainActor
    func testRevisionAcknowledgment() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        let logger = JournalLogger()
        let journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        let values = JournalLibraryFixture()
        XCTAssertTrue(journal.recordCleanup(previous: values.original, desired: values.intermediate))
        XCTAssertTrue(journal.recordCleanup(previous: values.intermediate, desired: values.desired))
        XCTAssertTrue(journal.recordDictionary(previous: [" old ", "keep"], desired: ["new", "keep"]))
        XCTAssertTrue(journal.recordDictionary(previous: ["new", "keep"], desired: ["keep", "new"]))
        let bytes = try XCTUnwrap(fixture.defaults.data(forKey: journalKey))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cleanupBefore = try encoder.encode(journal.cleanup)
        let dictionaryBefore = try encoder.encode(journal.dictionary)

        XCTAssertFalse(journal.acknowledgeCleanup(values.intermediate, revision: 1))
        XCTAssertEqual(fixture.defaults.data(forKey: journalKey), bytes)
        XCTAssertEqual(try encoder.encode(journal.cleanup), cleanupBefore)
        XCTAssertEqual(try encoder.encode(journal.dictionary), dictionaryBefore)
        XCTAssertFalse(journal.acknowledgeDictionary(["new", "keep"], revision: 1))
        XCTAssertEqual(fixture.defaults.data(forKey: journalKey), bytes)
        XCTAssertEqual(try encoder.encode(journal.cleanup), cleanupBefore)
        XCTAssertEqual(try encoder.encode(journal.dictionary), dictionaryBefore)

        XCTAssertTrue(journal.acknowledgeCleanup(values.desired, revision: 2))
        XCTAssertTrue(journal.acknowledgeDictionary(["keep", "new"], revision: 2))
        let restarted = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        XCTAssertTrue(restarted.isAvailable)
        let cleanup = try XCTUnwrap(restarted.cleanup)
        XCTAssertEqual(cleanup.revision, 2)
        XCTAssertEqual(cleanup.desired, values.desired)
        XCTAssertEqual(cleanup.confirmed, values.desired)
        XCTAssertEqual(cleanup.pendingPromptUpserts, [])
        XCTAssertEqual(cleanup.pendingPromptDeletes, [])
        XCTAssertEqual(cleanup.pendingWorkflowUpserts, [])
        XCTAssertEqual(cleanup.pendingWorkflowDeletes, [])
        XCTAssertNil(cleanup.promptOrder)
        XCTAssertNil(cleanup.workflowOrder)
        let dictionary = try XCTUnwrap(restarted.dictionary)
        XCTAssertEqual(dictionary.revision, 2)
        XCTAssertEqual(dictionary.desired, ["keep", "new"])
        XCTAssertEqual(dictionary.confirmed, ["keep", "new"])
        XCTAssertEqual(dictionary.pendingUpserts, [])
        XCTAssertEqual(dictionary.pendingDeletes, [])
        XCTAssertNil(dictionary.order)
    }

    @MainActor
    func testInvalidRoot() throws {
        for text in ["{\"version\":2}", "not-json"] {
            let fixture = try JournalDefaultsFixture()
            defer { fixture.cleanUp() }
            let bytes = Data(text.utf8)
            fixture.defaults.set(bytes, forKey: journalKey)
            let logger = JournalLogger()
            let journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
            XCTAssertFalse(journal.isAvailable)
            let values = JournalLibraryFixture()
            XCTAssertFalse(journal.recordCleanup(previous: values.original, desired: values.desired))
            XCTAssertFalse(journal.recordDictionary(previous: ["old"], desired: ["new"]))
            XCTAssertEqual(fixture.defaults.data(forKey: journalKey), bytes)
            XCTAssertFalse(logger.messages.isEmpty)
            XCTAssertEqual(Set(logger.messages), ["Cloud sync journal unavailable."])
        }
    }

    @MainActor
    func testDisabledFlag() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        let logger = JournalLogger()
        let values = JournalLibraryFixture()
        XCTAssertTrue(CloudSyncJournal(defaults: fixture.defaults, logger: logger)
            .recordDictionary(previous: ["old"], desired: ["new"]))
        let bytes = try XCTUnwrap(fixture.defaults.data(forKey: journalKey))
        fixture.defaults.set(true, forKey: disabledKey)

        let restarted = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        XCTAssertFalse(restarted.isAvailable)
        XCTAssertNil(restarted.dictionary)
        XCTAssertFalse(restarted.prepareCleanup())
        XCTAssertFalse(restarted.recordCleanup(previous: values.original, desired: values.desired))
        XCTAssertFalse(restarted.recordDictionary(previous: ["new"], desired: ["newer"]))
        XCTAssertEqual(fixture.defaults.data(forKey: journalKey), bytes)
        XCTAssertEqual(logger.messages, ["Cloud sync journal unavailable."])
    }

    @MainActor
    func testSwiftWrittenPayload() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        // Bytes written by the pre-migration Swift journal (entrevoix-core tests/fixtures/cloud_sync_journal.json).
        let bytes = Data(#"{"cleanup":{"pendingPromptUpserts":[{"systemImageName":"quote.bubble","instructions":"Corrige l’orthographe.\nGarde le \"tutoiement\" et les accents : é à ç.\tFin\\","name":"Écriture “soignée”","id":"00000000-0000-0000-0000-000000000013"}],"desired":{"prompts":[{"systemImageName":"quote.bubble","instructions":"Corrige l’orthographe.\nGarde le \"tutoiement\" et les accents : é à ç.\tFin\\","name":"Écriture “soignée”","id":"00000000-0000-0000-0000-000000000013"},{"systemImageName":"terminal","instructions":"Keep code exact.","name":"Code","id":"00000000-0000-0000-0000-000000000011"}],"workflows":[{"promptIDs":["00000000-0000-0000-0000-000000000013","00000000-0000-0000-0000-000000000011"],"name":"Écrire puis coder","id":"00000000-0000-0000-0000-000000000030"}]},"pendingWorkflowDeletes":["00000000-0000-0000-0000-000000000031"],"revision":3,"pendingWorkflowUpserts":[{"promptIDs":["00000000-0000-0000-0000-000000000013","00000000-0000-0000-0000-000000000011"],"name":"Écrire puis coder","id":"00000000-0000-0000-0000-000000000030"}],"pendingPromptDeletes":["00000000-0000-0000-0000-000000000012"],"promptOrder":["00000000-0000-0000-0000-000000000013","00000000-0000-0000-0000-000000000011"],"confirmed":{"prompts":[{"systemImageName":"terminal","instructions":"Keep code exact.","name":"Code","id":"00000000-0000-0000-0000-000000000011"}],"workflows":[]}},"version":1,"dictionary":{"pendingDeletes":["Old"],"desired":["Symfony","CapRover"],"order":["Symfony","CapRover"],"pendingUpserts":["CapRover"],"revision":18446744073709551615}}"#.utf8)
        fixture.defaults.set(bytes, forKey: journalKey)
        let logger = JournalLogger()

        let journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        let cleanup = try XCTUnwrap(journal.cleanup)
        let dictionary = try XCTUnwrap(journal.dictionary)
        XCTAssertTrue(journal.isAvailable)
        XCTAssertEqual(cleanup.revision, 3)
        XCTAssertEqual(dictionary.revision, UInt64.max)
        XCTAssertEqual(cleanup.desired.prompts.first?.name, "Écriture “soignée”")
        XCTAssertEqual(dictionary.pendingDeletes, ["Old"])

        XCTAssertTrue(journal.updateCleanupDesired(cleanup.desired, revision: 3))
        let rewritten = try XCTUnwrap(fixture.defaults.data(forKey: journalKey))
        XCTAssertEqual(try JSONSerialization.jsonObject(with: rewritten) as? NSDictionary,
                       try JSONSerialization.jsonObject(with: bytes) as? NSDictionary)
        XCTAssertFalse(journal.recordDictionary(previous: ["Symfony"], desired: ["Symfony", "Overflow"]))
        XCTAssertTrue(logger.messages.isEmpty)
    }

    @MainActor
    func testUnavailableWrappers() async throws {
        for reason in ["future", "corrupt", "disabled"] {
            let fixture = try JournalDefaultsFixture()
            defer { fixture.cleanUp() }
            let logger = JournalLogger()
            let journal: CloudSyncJournal
            if reason == "disabled" {
                fixture.defaults.set(true, forKey: disabledKey)
                journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
            } else {
                let text = reason == "future" ? "{\"version\":2}" : "not-json"
                fixture.defaults.set(Data(text.utf8), forKey: journalKey)
                journal = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
            }
            XCTAssertFalse(journal.isAvailable)
            let cleanupStore = JournalCleanupStore()
            let dictionaryStore = JournalDictionaryStore()
            let cleanup = CleanupLibraryCloudSync(store: cleanupStore, journal: journal, logger: logger)
            let dictionary = DictationDictionaryCloudSync(store: dictionaryStore, journal: journal, logger: logger)
            var cleanupCallbacks: [CleanupLibrary] = []
            var dictionaryCallbacks: [[String]] = []
            cleanup.onRemoteLibrary = { cleanupCallbacks.append($0) }
            dictionary.onRemoteTerms = { dictionaryCallbacks.append($0) }
            let values = JournalLibraryFixture()
            var preferences = AppPreferences()
            preferences.cleanupPrompts = values.desired.prompts
            preferences.cleanupWorkflows = values.desired.workflows

            cleanup.start(with: values.desired, seedLocalLibrary: true)
            dictionary.start(with: ["new"], seedLocalTerms: true)
            await journalExecutorBarrier()
            cleanup.publish(preferences)
            dictionary.publish(["new"])
            await journalExecutorBarrier()
            cleanup.refresh()
            dictionary.refresh()
            await journalExecutorBarrier()

            XCTAssertEqual(cleanupStore.calls, [])
            XCTAssertEqual(dictionaryStore.calls, [])
            XCTAssertEqual(cleanupCallbacks, [])
            XCTAssertEqual(dictionaryCallbacks, [])
            XCTAssertFalse(logger.messages.isEmpty)
            XCTAssertEqual(Set(logger.messages), ["Cloud sync journal unavailable."])
        }
    }

    @MainActor
    func testInjectionIsolation() throws {
        let fixture = try JournalDefaultsFixture()
        defer { fixture.cleanUp() }
        let logger = JournalLogger()
        let shared = CloudSyncJournal(defaults: fixture.defaults, logger: logger)
        let cleanup = CleanupLibraryCloudSync(store: JournalCleanupStore(), journal: shared, logger: logger)
        let dictionary = DictationDictionaryCloudSync(store: JournalDictionaryStore(), journal: shared, logger: logger)
        XCTAssertTrue(cleanup.journal === shared)
        XCTAssertTrue(dictionary.journal === shared)
        XCTAssertTrue(cleanup.logger === logger)
        XCTAssertTrue(dictionary.logger === logger)

        let standard = UserDefaults.standard
        let bytesBefore = standard.data(forKey: journalKey)
        let disabledBefore = standard.object(forKey: disabledKey) as? NSNumber
        let first = CleanupLibraryCloudSync(store: JournalCleanupStore())
        let second = DictationDictionaryCloudSync(store: JournalDictionaryStore())
        XCTAssertFalse(first.journal === second.journal)
        XCTAssertTrue(first.journal.isAvailable)
        XCTAssertTrue(second.journal.isAvailable)
        XCTAssertNil(first.journal.cleanup)
        XCTAssertNil(first.journal.dictionary)
        XCTAssertNil(second.journal.cleanup)
        XCTAssertNil(second.journal.dictionary)
        let values = JournalLibraryFixture()
        XCTAssertTrue(first.journal.recordCleanup(previous: values.original, desired: values.desired))
        XCTAssertTrue(first.journal.recordDictionary(previous: ["old"], desired: ["new"]))
        XCTAssertEqual(first.journal.cleanup?.desired, values.desired)
        XCTAssertEqual(first.journal.dictionary?.desired, ["new"])
        XCTAssertNil(second.journal.cleanup)
        XCTAssertNil(second.journal.dictionary)
        XCTAssertEqual(standard.data(forKey: journalKey), bytesBefore)
        XCTAssertEqual(standard.object(forKey: disabledKey) as? NSNumber, disabledBefore)
        XCTAssertNil(fixture.defaults.data(forKey: journalKey))
        XCTAssertNil(fixture.defaults.object(forKey: disabledKey))
    }
}

@MainActor
private final class JournalDefaultsFixture {
    let suite = "CloudSyncJournalTests.\(UUID().uuidString)"
    let defaults: UserDefaults

    init() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    func cleanUp() { defaults.removePersistentDomain(forName: suite) }
}

@MainActor
private final class JournalLogger: LogWriting {
    var messages: [String] = []
    func log(_ message: String) { messages.append(message) }
}

private struct JournalLibraryFixture {
    let p = CleanupPrompt(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                          name: "private-p", systemImageName: "quote.bubble", instructions: "private-instructions")
    let q = CleanupPrompt(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!,
                          name: "private-q", systemImageName: "quote.bubble", instructions: "private-instructions")
    var editedP: CleanupPrompt {
        var result = p
        result.name = "private-p-edited"
        return result
    }
    var w: CleanupWorkflow {
        CleanupWorkflow(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                        name: "private-w", promptIDs: [p.id])
    }
    var original: CleanupLibrary { CleanupLibrary(prompts: [p, q], workflows: [w]) }
    var intermediate: CleanupLibrary { CleanupLibrary(prompts: [editedP], workflows: []) }
    var desired: CleanupLibrary { CleanupLibrary(prompts: [q, editedP], workflows: [w]) }
}

@MainActor
private final class JournalCleanupStore: CleanupLibraryCloudStoring {
    var calls: [String] = []
    func ensureSubscription(id: String) async throws { calls.append("subscription") }
    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary {
        calls.append("bootstrap")
        return JournalLibraryFixture().desired
    }
    func fetchLibrary() async throws -> CleanupLibrary? {
        calls.append("fetch")
        return JournalLibraryFixture().desired
    }
    func saveLibrary(_ library: CleanupLibrary, replacing previous: CleanupLibrary?) async throws {
        calls.append("save")
    }
}

@MainActor
private final class JournalDictionaryStore: DictationDictionaryCloudStoring {
    var calls: [String] = []
    func ensureSubscription(id: String) async throws { calls.append("subscription") }
    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String] {
        calls.append("bootstrap")
        return ["remote"]
    }
    func fetchTerms() async throws -> [String]? {
        calls.append("fetch")
        return ["remote"]
    }
    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws { calls.append("save") }
}

@MainActor
private func journalExecutorBarrier() async {
    await withCheckedContinuation { continuation in
        Task { @MainActor in continuation.resume() }
    }
}
