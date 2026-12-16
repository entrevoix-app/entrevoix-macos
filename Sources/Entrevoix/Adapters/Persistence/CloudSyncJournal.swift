import EntrevoixFFI
import EntrevoixKit
import Foundation

@MainActor
final class CloudSyncJournal {
    struct CleanupState: Codable {
        var confirmed: CleanupLibrary?
        var desired: CleanupLibrary
        var revision: UInt64 = 0
        var pendingPromptUpserts: [CleanupPrompt] = []
        var pendingPromptDeletes: [UUID] = []
        var pendingWorkflowUpserts: [CleanupWorkflow] = []
        var pendingWorkflowDeletes: [UUID] = []
        var promptOrder: [UUID]?
        var workflowOrder: [UUID]?
    }

    struct DictionaryState: Codable {
        var confirmed: [String]?
        var desired: [String]
        var revision: UInt64 = 0
        var pendingUpserts: [String] = []
        var pendingDeletes: [String] = []
        var order: [String]?
    }

    struct Payload: Codable {
        var version = 1
        var cleanup: CleanupState?
        var dictionary: DictionaryState?
    }

    private let journal: EntrevoixFFI.CloudSyncJournal
    var isAvailable: Bool { journal.isAvailable() }
    var cleanup: CleanupState? { decode(journal.cleanupJson()) }
    var dictionary: DictionaryState? { decode(journal.dictionaryJson()) }

    /// `defaults: nil` keeps the journal in memory only.
    init(defaults: UserDefaults? = nil, logger: any LogWriting) {
        journal = EntrevoixFFI.CloudSyncJournal(
            store: defaults.map(UserDefaultsKeyValueStore.init),
            logger: JournalLogBridge(logger: logger)
        )
    }

    @discardableResult
    func prepareCleanup() -> Bool { journal.prepareCleanup() }

    @discardableResult
    func prepareDictionary() -> Bool { journal.prepareDictionary() }

    @discardableResult
    func recordCleanup(previous: CleanupLibrary, desired: CleanupLibrary) -> Bool {
        guard let previous = json(previous), let desired = json(desired) else { return false }
        return (try? journal.recordCleanup(previousJson: previous, desiredJson: desired)) ?? false
    }

    @discardableResult
    func recordDictionary(previous: [String], desired: [String]) -> Bool {
        journal.recordDictionary(previous: previous, desired: desired)
    }

    @discardableResult
    func updateCleanupDesired(_ library: CleanupLibrary, revision: UInt64) -> Bool {
        guard let library = json(library) else { return false }
        return (try? journal.updateCleanupDesired(libraryJson: library, revision: revision)) ?? false
    }

    @discardableResult
    func updateDictionaryDesired(_ terms: [String], revision: UInt64) -> Bool {
        journal.updateDictionaryDesired(terms: terms, revision: revision)
    }

    @discardableResult
    func acknowledgeCleanup(_ library: CleanupLibrary, revision: UInt64) -> Bool {
        guard let library = json(library) else { return false }
        return (try? journal.acknowledgeCleanup(libraryJson: library, revision: revision)) ?? false
    }

    @discardableResult
    func acknowledgeDictionary(_ terms: [String], revision: UInt64) -> Bool {
        journal.acknowledgeDictionary(terms: terms, revision: revision)
    }

    private func json(_ library: CleanupLibrary) -> String? {
        (try? JSONEncoder().encode(library)).map { String(decoding: $0, as: UTF8.self) }
    }

    private func decode<State: Decodable>(_ json: String?) -> State? {
        json.flatMap { try? JSONDecoder().decode(State.self, from: Data($0.utf8)) }
    }
}

/// The journal's UserDefaults keys, read and written by the core synchronously.
private final class UserDefaultsKeyValueStore: KeyValueStore, @unchecked Sendable {
    private let defaults: UserDefaults

    init(_ defaults: UserDefaults) {
        self.defaults = defaults
    }

    func data(key: String) -> Data? { defaults.data(forKey: key) }
    func setData(key: String, data: Data) { defaults.set(data, forKey: key) }
    func getBool(key: String) -> Bool { defaults.bool(forKey: key) }
    func setBool(key: String, value: Bool) { defaults.set(value, forKey: key) }
}

/// The core logs synchronously from journal calls, which all run on the main actor.
private final class JournalLogBridge: EntrevoixFFI.Logger, @unchecked Sendable {
    private let logger: any LogWriting

    init(logger: any LogWriting) {
        self.logger = logger
    }

    func log(message: String) { MainActor.assumeIsolated { logger.log(message) } }
}

@MainActor
final class CloudSyncNullLogger: LogWriting {
    func log(_ message: String) { }
}
