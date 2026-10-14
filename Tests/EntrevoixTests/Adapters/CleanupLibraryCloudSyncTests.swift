import CloudKit
import XCTest
@testable import Entrevoix
@testable import EntrevoixCore

final class CleanupLibraryCloudSyncTests: XCTestCase {
    @MainActor func testM06R1() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.r1(mode) }
    }
    @MainActor func testM06R2() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.r2(mode) }
    }
    @MainActor func testM06R3() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.r3(mode) }
    }
    @MainActor func testM06R4() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.r4(mode) }
    }
    @MainActor func testA1() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a1(mode) }
    }
    @MainActor func testA2() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a2(mode) }
    }
    @MainActor func testA3() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a3(mode) }
    }
    @MainActor func testA4() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a4(mode) }
    }
    @MainActor func testFailuresRetainIntentAndEveryRetryReadsFreshRemoteWithSafeDiagnostic() async throws {
        for mode in WorkerFixture.cleanupModes {
            try await WorkerScenarios.a5(mode) { f, retry in
                switch retry {
                case "startup": f.start(["2"])
                case "refresh": f.refresh()
                case "edit": f.publish((f.callbacks.last ?? ["2"]) + ["3"])
                default: XCTFail("Unexpected retry fixture")
                }
            }
        }
    }
    @MainActor func testA6() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a6(mode) }
    }
    @MainActor func testA7() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a7(mode) }
    }
    @MainActor func testA8() async throws {
        for mode in WorkerFixture.cleanupModes { try await WorkerScenarios.a8(mode) }
    }
    @MainActor func testF1Prompts() async throws { try await WorkerScenarios.f1(.prompts) }
    @MainActor func testF1Workflows() async throws { try await WorkerScenarios.f1(.workflows) }
    @MainActor func testF2Prompts() async throws { try await WorkerScenarios.f2(.prompts) }
    @MainActor func testF2Workflows() async throws { try await WorkerScenarios.f2(.workflows) }

    @MainActor
    func testAppliesTheRemoteLibraryWhenOneExists() async {
        let remoteLibrary = CleanupLibrary(
            prompts: [CleanupPrompt(name: "Remote", systemImageName: "quote.bubble", instructions: "Use remote text.")],
            workflows: []
        )
        let store = CleanupLibraryCloudStoreSpy(remoteLibrary: remoteLibrary)
        let sync = CleanupLibraryCloudSync(store: store)
        let expectation = expectation(description: "remote library")
        sync.onRemoteLibrary = { library in
            XCTAssertEqual(library, remoteLibrary)
            expectation.fulfill()
        }

        sync.start(with: CleanupLibrary(prompts: [], workflows: []), seedLocalLibrary: true)

        await fulfillment(of: [expectation], timeout: 1)
        XCTAssertTrue(store.savedLibraries.isEmpty)
    }

    @MainActor
    func testSeedsAnEmptyCloudLibraryOnlyWhenRequested() async {
        let localLibrary = CleanupLibrary(
            prompts: [CleanupPrompt(name: "Local", systemImageName: "quote.bubble", instructions: "Keep local text.")],
            workflows: []
        )
        let store = CleanupLibraryCloudStoreSpy(remoteLibrary: nil)
        let sync = CleanupLibraryCloudSync(store: store)

        sync.start(with: localLibrary, seedLocalLibrary: true)

        await waitUntil { store.savedLibraries == [localLibrary] }
    }

    @MainActor
    func testPublishesLibraryUpdates() async {
        var preferences = AppPreferences()
        preferences.cleanupPrompts = [
            CleanupPrompt(name: "Published", systemImageName: "quote.bubble", instructions: "Publish this text.")
        ]
        let store = CleanupLibraryCloudStoreSpy(remoteLibrary: nil)
        let sync = CleanupLibraryCloudSync(store: store)

        sync.publish(preferences)

        await waitUntil {
            store.savedLibraries == [CleanupLibrary(prompts: preferences.cleanupPrompts, workflows: preferences.cleanupWorkflows)]
        }
    }

    @MainActor
    private func waitUntil(
        timeout: TimeInterval = 1,
        condition: @escaping @MainActor () -> Bool
    ) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline {
            await Task.yield()
        }
        XCTAssertTrue(condition())
    }
}

@MainActor
final class CleanupLibraryCloudStoreSpy: CleanupLibraryCloudStoring {
    let remoteLibrary: CleanupLibrary?
    private(set) var savedLibraries: [CleanupLibrary] = []

    init(remoteLibrary: CleanupLibrary?) {
        self.remoteLibrary = remoteLibrary
    }

    func fetchLibrary() async throws -> CleanupLibrary? {
        remoteLibrary
    }

    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary {
        if remoteLibrary == nil, seedLocalLibrary { savedLibraries.append(localLibrary) }
        return remoteLibrary ?? localLibrary
    }

    func saveLibrary(_ library: CleanupLibrary, replacing _: CleanupLibrary?) async throws {
        savedLibraries.append(library)
    }

    func ensureSubscription(id _: String) async throws {}
}

// Shared behavioral fixtures exercise the same contract for all three identity kinds.
enum WorkerMode { case dictionary, prompts, workflows }

@MainActor
final class WorkerLogger: LogWriting {
    var messages: [String] = []
    func log(_ message: String) { messages.append(message) }
}

@MainActor
final class WorkerGate {
    private var continuation: CheckedContinuation<Void, Never>?
    private var entryWaiter: CheckedContinuation<Void, Never>?
    private(set) var entered = false
    private var released = false
    func wait() async {
        entered = true
        entryWaiter?.resume()
        entryWaiter = nil
        if released { return }
        await withCheckedContinuation { continuation = $0 }
    }
    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
    func waitForEntry() async {
        if entered { return }
        await withCheckedContinuation { entryWaiter = $0 }
    }
}

@MainActor
final class WorkerStore: CleanupLibraryCloudStoring, DictationDictionaryCloudStoring {
    let mode: WorkerMode
    var remote: [String]?
    var legacy: [String]?
    var marker = false
    var failBootstrap = false
    var failFetch = false
    var failSave = false
    var partialSaveFailure: CKError.Code?
    var partialRemote: [String] = []
    var failSubscription = false
    var fetchGate: WorkerGate?
    var saveGate: WorkerGate?
    var calls: [String] = []
    var saves: [[String]] = []
    var replacements: [[String]?] = []
    var bootstraps: [([String], Bool)] = []
    var active = 0
    var maximumActive = 0
    var activeSaves = 0
    var maximumSaves = 0
    let failure = NSError(domain: "private-payload", code: 1)

    init(_ mode: WorkerMode, remote: [String]?) { self.mode = mode; self.remote = remote }
    func enter(_ name: String) {
        calls.append(name)
        active += 1
        maximumActive = max(maximumActive, active)
    }
    func ensureSubscription(id: String) async throws {
        enter("subscription")
        defer { active -= 1 }
        if failSubscription { throw failure }
    }
    func bootstrapValues(_ local: [String], seed: Bool) async throws -> [String] {
        enter("bootstrap")
        defer { active -= 1 }
        bootstraps.append((local, seed))
        if failBootstrap { throw failure }
        if !marker, let legacy { remote = legacy; marker = true }
        if remote == nil, seed { remote = local }
        return remote ?? []
    }
    func fetchValues() async throws -> [String]? {
        enter("fetch")
        defer { active -= 1 }
        let snapshot = remote
        let gate = fetchGate
        fetchGate = nil
        if let gate { await gate.wait() }
        if failFetch { throw failure }
        return snapshot
    }
    func saveValues(_ values: [String], replacing previous: [String]?) async throws {
        enter("save")
        activeSaves += 1
        maximumSaves = max(maximumSaves, activeSaves)
        defer { active -= 1; activeSaves -= 1 }
        saves.append(values)
        replacements.append(previous)
        let gate = saveGate
        saveGate = nil
        if let gate { await gate.wait() }
        if let partialSaveFailure {
            remote = partialRemote
            throw CKError(partialSaveFailure, userInfo: [NSLocalizedDescriptionKey: "private-payload"])
        }
        if failSave { throw failure }
        remote = values
        marker = true
    }
    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String] {
        try await bootstrapValues(localTerms, seed: seedLocalTerms)
    }
    func fetchTerms() async throws -> [String]? { try await fetchValues() }
    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws {
        try await saveValues(terms, replacing: previousTerms)
    }
    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary {
        let values = try await bootstrapValues(tokens(localLibrary), seed: seedLocalLibrary)
        return library(values)
    }
    func fetchLibrary() async throws -> CleanupLibrary? {
        guard let values = try await fetchValues() else { return nil }
        return library(values)
    }
    func saveLibrary(_ library: CleanupLibrary, replacing previous: CleanupLibrary?) async throws {
        try await saveValues(tokens(library), replacing: previous.map(tokens))
    }
    func library(_ values: [String]) -> CleanupLibrary {
        let prompts = values.map { value in
            CleanupPrompt(id: identity(value), name: value == "1*" ? "edited" : value,
                          systemImageName: "quote.bubble", instructions: value == "1*" ? "1" : value)
        }
        let workflows = values.map { value in
            CleanupWorkflow(id: identity(value), name: value == "1*" ? "edited" : value, promptIDs: [])
        }
        return CleanupLibrary(prompts: mode == .prompts ? prompts : [],
                              workflows: mode == .workflows ? workflows : [])
    }
    func tokens(_ library: CleanupLibrary) -> [String] {
        let names = mode == .prompts ? library.prompts.map(\.name) : library.workflows.map(\.name)
        return names.map { $0 == "edited" ? "1*" : $0 }
    }
    func identity(_ token: String) -> UUID {
        UUID(uuidString: "00000000-0000-0000-0000-00000000000\(token.prefix(1))")!
    }
}

@MainActor
final class WorkerFixture {
    static let cleanupModes: [WorkerMode] = [.prompts, .workflows]
    let suite = "SerializedMergeWorkers.\(UUID().uuidString)"
    let defaults: UserDefaults
    let mode: WorkerMode
    let store: WorkerStore
    let logger = WorkerLogger()
    var journal: CloudSyncJournal
    var cleanup: CleanupLibraryCloudSync?
    var dictionary: DictationDictionaryCloudSync?
    var callbacks: [[String]] = []
    var desiredAtCallback: [[String]] = []
    let key = "entrevoix.cloud-sync-journal.v1"

    init(_ mode: WorkerMode, confirmed: [String]? = ["1"], remote: [String]? = ["1"]) throws {
        self.mode = mode
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        store = WorkerStore(mode, remote: remote)
        journal = CloudSyncJournal(defaults: defaults, logger: logger)
        if let confirmed {
            record(previous: [], desired: confirmed)
            if mode == .dictionary {
                XCTAssertTrue(journal.acknowledgeDictionary(confirmed, revision: revision))
            } else {
                XCTAssertTrue(journal.acknowledgeCleanup(store.library(confirmed), revision: revision))
            }
        }
        connect()
    }
    func cleanUp() { defaults.removePersistentDomain(forName: suite) }
    func connect() {
        if mode == .dictionary {
            let sync = DictationDictionaryCloudSync(store: store, journal: journal, logger: logger)
            sync.onRemoteTerms = { [weak self] terms in
                guard let self else { return }
                desiredAtCallback.append(desired)
                callbacks.append(terms)
            }
            dictionary = sync
        } else {
            let sync = CleanupLibraryCloudSync(store: store, journal: journal, logger: logger)
            sync.onRemoteLibrary = { [weak self] library in
                guard let self else { return }
                desiredAtCallback.append(desired)
                callbacks.append(store.tokens(library))
            }
            cleanup = sync
        }
    }
    var revision: UInt64 { mode == .dictionary ? journal.dictionary?.revision ?? 0 : journal.cleanup?.revision ?? 0 }
    var desired: [String] {
        mode == .dictionary ? journal.dictionary?.desired ?? [] : journal.cleanup.map { store.tokens($0.desired) } ?? []
    }
    var deletes: [String] {
        if mode == .dictionary { return journal.dictionary?.pendingDeletes ?? [] }
        let ids = mode == .prompts ? journal.cleanup?.pendingPromptDeletes : journal.cleanup?.pendingWorkflowDeletes
        return (ids ?? []).map { String($0.uuidString.suffix(1)) }
    }
    var upserts: [String] {
        if mode == .dictionary { return journal.dictionary?.pendingUpserts ?? [] }
        guard let state = journal.cleanup else { return [] }
        return store.tokens(CleanupLibrary(prompts: state.pendingPromptUpserts, workflows: state.pendingWorkflowUpserts))
    }
    var pending: Bool {
        if mode == .dictionary {
            guard let state = journal.dictionary else { return false }
            return !state.pendingUpserts.isEmpty || !state.pendingDeletes.isEmpty || state.order != nil
        }
        guard let state = journal.cleanup else { return false }
        return !state.pendingPromptUpserts.isEmpty || !state.pendingPromptDeletes.isEmpty
            || !state.pendingWorkflowUpserts.isEmpty || !state.pendingWorkflowDeletes.isEmpty
            || state.promptOrder != nil || state.workflowOrder != nil
    }
    func record(previous: [String], desired: [String]) {
        if mode == .dictionary {
            XCTAssertTrue(journal.recordDictionary(previous: previous, desired: desired))
        } else {
            XCTAssertTrue(journal.recordCleanup(previous: store.library(previous), desired: store.library(desired)))
        }
    }
    func record(_ values: [String]) { record(previous: desired, desired: values) }
    func publish(_ values: [String]) {
        if mode == .dictionary { dictionary?.publish(values) } else {
            var preferences = AppPreferences()
            let library = store.library(values)
            preferences.cleanupPrompts = library.prompts
            preferences.cleanupWorkflows = library.workflows
            cleanup?.publish(preferences)
        }
    }
    func start(_ values: [String], adopt: Bool = true) {
        if mode == .dictionary { dictionary?.start(with: values, seedLocalTerms: adopt) }
        else { cleanup?.start(with: store.library(values), seedLocalLibrary: adopt) }
    }
    func refresh() { if mode == .dictionary { dictionary?.refresh() } else { cleanup?.refresh() } }
    func restart() {
        cleanup = nil
        dictionary = nil
        journal = CloudSyncJournal(defaults: defaults, logger: logger)
        connect()
    }
}

@MainActor
func workerDrain() async {
    // Executor barriers, not elapsed-time delays; fake cloud operations complete synchronously unless gated.
    for _ in 0..<40 {
        await withCheckedContinuation { continuation in
            Task { @MainActor in continuation.resume() }
        }
    }
}

@MainActor
enum WorkerScenarios {
    static func r1(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode, remote: ["1", "4"])
        defer { f.cleanUp() }
        let fetch = WorkerGate()
        f.store.fetchGate = fetch
        f.refresh()
        await fetch.waitForEntry()
        f.publish(["1", "2"])
        XCTAssertEqual(f.store.saves, [])
        fetch.release()
        await workerDrain()
        XCTAssertFalse(f.callbacks.isEmpty)
        XCTAssertTrue(f.callbacks.allSatisfy { $0.contains("2") && $0.contains("4") })
        XCTAssertEqual(f.store.remote, ["4", "1", "2"])
        XCTAssertEqual(f.store.maximumActive, 1)
        XCTAssertFalse(f.pending)
    }

    static func r2(_ mode: WorkerMode) async throws {
        for failure in [CKError.Code.partialFailure, .unknownItem] {
            for retry in ["startup", "refresh", "edit"] {
                let f = try WorkerFixture(mode, remote: ["1", "4"])
                defer { f.cleanUp() }
                f.store.partialSaveFailure = failure
                f.store.partialRemote = ["4", "2"]
                f.publish(["2", "3"])
                let revision = f.revision
                await workerDrain()
                XCTAssertEqual(f.store.remote, ["4", "2"])
                XCTAssertEqual(f.store.saves, [["4", "2", "3"]])
                XCTAssertEqual(f.revision, revision)
                XCTAssertEqual(f.upserts, ["2", "3"])
                XCTAssertEqual(f.deletes, ["1"])
                XCTAssertTrue(f.pending)
                f.restart()
                XCTAssertEqual(f.revision, revision)
                XCTAssertEqual(f.upserts, ["2", "3"])
                XCTAssertEqual(f.deletes, ["1"])
                XCTAssertTrue(f.pending)
                f.store.partialSaveFailure = nil
                f.store.calls = []
                f.store.saves = []
                f.store.replacements = []
                switch retry {
                case "startup": f.start(f.desired)
                case "refresh": f.refresh()
                case "edit": f.publish(f.desired + ["5"])
                default: XCTFail("Unexpected retry fixture")
                }
                await workerDrain()
                let expected = retry == "edit" ? ["4", "2", "3", "5"] : ["4", "2", "3"]
                XCTAssertEqual(f.store.saves, [expected])
                XCTAssertEqual(f.store.remote, expected)
                XCTAssertEqual(f.store.replacements, [["4", "2"]])
                let fetch = try XCTUnwrap(f.store.calls.firstIndex(of: "fetch"))
                let save = try XCTUnwrap(f.store.calls.firstIndex(of: "save"))
                XCTAssertLessThan(fetch, save)
                XCTAssertFalse(f.pending)
                XCTAssertFalse(f.logger.messages.joined().contains("private-payload"))
            }
        }
    }

    static func r3(_ mode: WorkerMode) async throws {
        let dictionary = mode == .dictionary
        let baseline = dictionary ? ["old", "keep"] : ["1", "2"]
        let unrelated = dictionary ? "remote" : "4"
        let desired = dictionary ? ["new", "keep"] : ["1*", "3"]
        let f = try WorkerFixture(mode, confirmed: baseline, remote: baseline + [unrelated])
        defer { f.cleanUp() }
        f.store.failSave = true
        f.publish(dictionary ? [" new ", "keep", "new"] : desired)
        let revision = f.revision
        await workerDrain()
        let upserts = dictionary ? ["new"] : desired
        let deletes = dictionary ? ["old"] : ["2"]
        XCTAssertEqual(f.upserts, upserts)
        XCTAssertEqual(f.deletes, deletes)
        XCTAssertTrue(f.pending)
        f.restart()
        XCTAssertEqual(f.revision, revision)
        XCTAssertEqual(f.desired, [unrelated] + desired)
        XCTAssertEqual(f.upserts, upserts)
        XCTAssertEqual(f.deletes, deletes)
        XCTAssertTrue(f.pending)
        f.store.failSave = false
        f.refresh()
        await workerDrain()
        XCTAssertEqual(f.store.remote, [unrelated] + desired)
        XCTAssertEqual(f.store.replacements.last ?? nil, baseline + [unrelated])
        XCTAssertFalse(f.pending)
    }

    static func r4(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode, remote: ["4"])
        defer { f.cleanUp() }
        f.record(["2"])
        let revision = f.revision
        f.store.failSubscription = true
        f.store.failSave = true
        f.start(["2"])
        await workerDrain()
        XCTAssertTrue(f.logger.messages.contains { $0.lowercased().contains("subscription") && $0.lowercased().contains("fail") })
        XCTAssertTrue(f.logger.messages.contains { $0.lowercased().contains("save") && $0.lowercased().contains("fail") && $0.lowercased().contains("pending") })
        XCTAssertEqual(f.revision, revision)
        XCTAssertTrue(f.pending)
        f.restart()
        XCTAssertEqual(f.revision, revision)
        XCTAssertEqual(f.upserts, ["2"])
        XCTAssertEqual(f.deletes, ["1"])
        XCTAssertTrue(f.pending)
        f.store.failSave = false
        f.store.calls = []
        f.store.saves = []
        f.store.replacements = []
        f.start(f.desired)
        await workerDrain()
        XCTAssertTrue(f.store.failSubscription)
        XCTAssertEqual(f.store.saves, [["4", "2"]])
        XCTAssertEqual(f.store.replacements, [["4"]])
        XCTAssertEqual(f.store.remote, ["4", "2"])
        let fetch = try XCTUnwrap(f.store.calls.firstIndex(of: "fetch"))
        let save = try XCTUnwrap(f.store.calls.firstIndex(of: "save"))
        XCTAssertLessThan(fetch, save)
        XCTAssertFalse(f.pending)
        XCTAssertFalse(f.logger.messages.joined().contains("private-payload"))
    }

    static func a1(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode, confirmed: ["1", "2"], remote: ["1", "4", "2"])
        defer { f.cleanUp() }
        f.record(["2", "3"])
        let revision = f.revision
        f.refresh()
        await workerDrain()
        XCTAssertEqual(f.callbacks.last, ["4", "2", "3"])
        XCTAssertEqual(f.store.saves, [["4", "2", "3"]])
        XCTAssertEqual(f.store.replacements, [["1", "4", "2"]])
        XCTAssertEqual(f.revision, revision)
        XCTAssertFalse(f.pending)
        f.restart()
        XCTAssertEqual(f.desired, ["4", "2", "3"])
        XCTAssertFalse(f.pending)
    }
    static func a2(_ mode: WorkerMode) async throws {
        for remote in [["1", "4"], ["4"]] {
            let f = try WorkerFixture(mode, remote: remote)
            defer { f.cleanUp() }
            f.record(["1*"])
            f.refresh()
            await workerDrain()
            XCTAssertEqual(f.callbacks.last, ["4", "1*"])
            XCTAssertEqual(f.store.saves, [["4", "1*"]])
            XCTAssertEqual(f.store.replacements, [remote])
            XCTAssertFalse(f.pending)
        }
        let f = try WorkerFixture(mode, remote: ["4", "1"])
        defer { f.cleanUp() }
        f.refresh()
        await workerDrain()
        XCTAssertEqual(f.callbacks, [["4", "1"]])
        XCTAssertTrue(f.store.saves.isEmpty)
    }
    static func a3(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode)
        defer { f.cleanUp() }
        let gate = WorkerGate()
        f.store.fetchGate = gate
        f.refresh()
        await workerDrain()
        XCTAssertTrue(gate.entered)
        f.publish(["1", "2"])
        await workerDrain()
        gate.release()
        await workerDrain()
        XCTAssertFalse(f.callbacks.isEmpty)
        XCTAssertTrue(f.callbacks.allSatisfy { $0.contains("2") })
        XCTAssertEqual(f.store.remote, ["1", "2"])
        XCTAssertEqual(f.store.maximumActive, 1)
        XCTAssertFalse(f.pending)
    }
    static func a4(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode)
        defer { f.cleanUp() }
        let oldSave = WorkerGate()
        f.store.saveGate = oldSave
        f.publish(["1", "2"])
        await workerDrain()
        XCTAssertTrue(oldSave.entered)
        let firstRevision = f.revision
        let nextFetch = WorkerGate()
        f.store.fetchGate = nextFetch
        f.publish(["1", "2", "3"])
        XCTAssertEqual(f.revision, firstRevision + 1)
        await workerDrain()
        oldSave.release()
        await workerDrain()
        XCTAssertTrue(nextFetch.entered)
        XCTAssertTrue(f.pending)
        XCTAssertEqual(f.desired, ["1", "2", "3"])
        XCTAssertEqual(f.upserts, ["2", "3"])
        nextFetch.release()
        await workerDrain()
        XCTAssertEqual(f.store.remote, ["1", "2", "3"])
        XCTAssertFalse(f.pending)
        XCTAssertEqual(f.store.maximumSaves, 1)
        XCTAssertEqual(f.store.maximumActive, 1)
    }
    static func a5(_ mode: WorkerMode, retryAction: (WorkerFixture, String) -> Void) async throws {
        for failure in ["fetch", "save"] {
            for retry in ["startup", "refresh", "edit"] {
                let f = try WorkerFixture(mode, remote: ["4"])
                defer { f.cleanUp() }
                f.record(["2"])
                let revision = f.revision
                let deletes = f.deletes
                let upserts = f.upserts
                f.store.failFetch = failure == "fetch"
                f.store.failSave = failure == "save"
                f.refresh()
                await workerDrain()
                XCTAssertEqual(f.revision, revision)
                XCTAssertEqual(f.deletes, deletes)
                XCTAssertEqual(f.upserts, upserts)
                XCTAssertTrue(f.pending)
                XCTAssertTrue(f.logger.messages.contains { $0.lowercased().contains("fail") && $0.lowercased().contains("pending") })
                XCTAssertFalse(f.logger.messages.joined().contains("private-payload"))
                f.restart()
                XCTAssertEqual(f.revision, revision)
                XCTAssertEqual(f.deletes, deletes)
                XCTAssertEqual(f.upserts, upserts)
                f.store.failFetch = false
                f.store.failSave = false
                f.store.calls = []
                f.store.saves = []
                f.store.replacements = []
                retryAction(f, retry)
                await workerDrain()
                let expected = retry == "edit" ? ["4", "2", "3"] : ["4", "2"]
                XCTAssertEqual(f.store.saves.last, expected)
                XCTAssertEqual(f.store.replacements.last ?? nil, ["4"])
                let fetch = f.store.calls.firstIndex(of: "fetch")
                let save = f.store.calls.firstIndex(of: "save")
                XCTAssertNotNil(fetch)
                XCTAssertNotNil(save)
                if let fetch, let save { XCTAssertLessThan(fetch, save) }
                XCTAssertFalse(f.pending)
                XCTAssertFalse(f.logger.messages.joined().contains("private-payload"))
            }
        }
    }
    static func a6(_ mode: WorkerMode) async throws {
        for adopt in [true, false] {
            let f = try WorkerFixture(mode, confirmed: nil, remote: ["4"])
            defer { f.cleanUp() }
            f.start(["2"], adopt: adopt)
            await workerDrain()
            XCTAssertEqual(f.callbacks.last, adopt ? ["4", "2"] : ["4"])
            XCTAssertEqual(f.store.saves, adopt ? [["4", "2"]] : [])
            XCTAssertEqual(f.store.replacements, adopt ? [["4"]] : [])
            XCTAssertFalse(f.store.bootstraps.isEmpty)
            for (input, seed) in f.store.bootstraps { XCTAssertEqual(input, []); XCTAssertFalse(seed) }
        }
    }
    static func a7(_ mode: WorkerMode) async throws {
        for fail in [false, true] {
            let f = try WorkerFixture(mode, confirmed: nil, remote: nil)
            defer { f.cleanUp() }
            f.record(previous: [], desired: ["2"])
            let revision = f.revision
            f.store.legacy = ["4"]
            f.store.failBootstrap = fail
            f.start(["2"])
            await workerDrain()
            if fail {
                XCTAssertEqual(f.callbacks, [])
                XCTAssertEqual(f.store.saves, [])
                XCTAssertEqual(f.revision, revision)
                XCTAssertTrue(f.pending)
            } else {
                XCTAssertEqual(f.callbacks.last, ["4", "2"])
                XCTAssertEqual(f.store.saves, [["4", "2"]])
                XCTAssertEqual(f.store.replacements, [["4"]])
                XCTAssertFalse(f.pending)
            }
        }
    }
    static func a8(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode, remote: ["4"])
        defer { f.cleanUp() }
        f.record(["2"])
        f.store.failSubscription = true
        f.start(["2"])
        await workerDrain()
        XCTAssertEqual(f.store.saves, [["4", "2"]])
        XCTAssertEqual(f.callbacks.last, ["4", "2"])
        XCTAssertFalse(f.pending)
        XCTAssertTrue(f.logger.messages.contains { $0.lowercased().contains("subscription") })
        XCTAssertFalse(f.logger.messages.joined().contains("private-payload"))
        let bytes = Data("{\"version\":2}".utf8)
        f.defaults.set(bytes, forKey: f.key)
        f.restart()
        f.store.calls = []
        f.callbacks = []
        f.start(["2"])
        f.publish(["2", "3"])
        f.refresh()
        await workerDrain()
        XCTAssertEqual(f.store.calls, [])
        XCTAssertEqual(f.callbacks, [])
        XCTAssertEqual(f.defaults.data(forKey: f.key), bytes)
    }
    static func f1(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode, remote: ["1", "4"])
        defer { f.cleanUp() }
        let oldSave = WorkerGate()
        f.store.saveGate = oldSave
        f.publish(["1", "2"])
        await workerDrain()
        XCTAssertTrue(oldSave.entered)
        XCTAssertEqual(f.callbacks.last, ["4", "1", "2"])
        XCTAssertEqual(f.desiredAtCallback.last, ["4", "1", "2"])
        XCTAssertEqual(f.desired, ["4", "1", "2"])
        let callbackCount = f.callbacks.count
        let revision = f.revision
        let nextFetch = WorkerGate()
        f.store.fetchGate = nextFetch
        f.publish(["1", "2"])
        XCTAssertGreaterThan(f.revision, revision)
        XCTAssertEqual(f.deletes, ["4"])
        let deletionRevision = f.revision
        await workerDrain()
        oldSave.release()
        await workerDrain()
        XCTAssertTrue(nextFetch.entered)
        XCTAssertEqual(f.revision, deletionRevision)
        XCTAssertEqual(f.deletes, ["4"])
        XCTAssertTrue(f.pending)
        XCTAssertTrue(f.callbacks.dropFirst(callbackCount).allSatisfy { !$0.contains("4") })
        f.store.failFetch = true
        nextFetch.release()
        await workerDrain()
        f.restart()
        XCTAssertEqual(f.deletes, ["4"])
        XCTAssertEqual(f.revision, deletionRevision)
        f.store.failFetch = false
        f.refresh()
        await workerDrain()
        XCTAssertEqual(f.store.remote, ["1", "2"])
        XCTAssertEqual(f.callbacks.last, ["1", "2"])
        XCTAssertTrue(f.callbacks.dropFirst(callbackCount).allSatisfy { !$0.contains("4") })
        XCTAssertEqual(f.store.replacements.last ?? nil, ["4", "1", "2"])
        XCTAssertFalse(f.pending)
        XCTAssertEqual(f.store.maximumActive, 1)
        f.restart()
        XCTAssertEqual(f.desired, ["1", "2"])
        XCTAssertFalse(f.pending)
    }
    static func f2(_ mode: WorkerMode) async throws {
        let f = try WorkerFixture(mode, confirmed: nil, remote: nil)
        defer { f.cleanUp() }
        f.record(previous: [], desired: ["2"])
        let revision = f.revision
        f.store.legacy = ["4"]
        f.store.failBootstrap = true
        f.start(["2"])
        await workerDrain()
        for _ in 0..<2 {
            f.refresh()
            await workerDrain()
            XCTAssertEqual(f.callbacks, [])
            XCTAssertEqual(f.store.saves, [])
            XCTAssertFalse(f.store.marker)
            XCTAssertNil(f.store.remote)
            XCTAssertEqual(f.revision, revision)
            XCTAssertEqual(f.upserts, ["2"])
            XCTAssertTrue(f.pending)
        }
        XCTAssertEqual(f.store.bootstraps.count, 3)
        f.restart()
        XCTAssertTrue(f.pending)
        f.start(["2"])
        await workerDrain()
        XCTAssertEqual(f.callbacks, [])
        XCTAssertEqual(f.store.saves, [])
        XCTAssertFalse(f.store.marker)
        XCTAssertEqual(f.upserts, ["2"])
        f.store.failBootstrap = false
        f.refresh()
        await workerDrain()
        XCTAssertTrue(f.store.marker)
        XCTAssertEqual(f.callbacks.last, ["4", "2"])
        XCTAssertEqual(f.store.saves, [["4", "2"]])
        XCTAssertEqual(f.store.replacements, [["4"]])
        XCTAssertFalse(f.store.saves.contains(["2"]))
        XCTAssertFalse(f.pending)
        f.restart()
        XCTAssertEqual(f.desired, ["4", "2"])
        XCTAssertFalse(f.pending)
    }
}
