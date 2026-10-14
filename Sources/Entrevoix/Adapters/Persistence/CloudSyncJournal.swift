import EntrevoixCore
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

    private static let key = "entrevoix.cloud-sync-journal.v1"
    private static let disabledKey = "entrevoix.cloud-sync-journal.disabled.v1"
    private let defaults: UserDefaults?
    private let logger: any LogWriting
    private let encoder: (Payload) throws -> Data
    private var payload = Payload()
    private(set) var isAvailable = true
    var cleanup: CleanupState? { payload.cleanup }
    var dictionary: DictionaryState? { payload.dictionary }

    init(defaults: UserDefaults? = nil, logger: any LogWriting,
         encoder: @escaping (Payload) throws -> Data = { try JSONEncoder().encode($0) }) {
        self.defaults = defaults
        self.logger = logger
        self.encoder = encoder
        if defaults?.bool(forKey: Self.disabledKey) == true {
            disable()
            return
        }
        if let data = defaults?.data(forKey: Self.key) {
            do {
                let decoded = try JSONDecoder().decode(Payload.self, from: data)
                guard decoded.version == 1 else { disable(); return }
                payload = decoded
            } catch {
                disable()
            }
        }
    }

    @discardableResult
    func prepareCleanup() -> Bool {
        guard isAvailable else { return false }
        guard cleanup == nil else { return true }
        var candidate = payload
        candidate.cleanup = CleanupState(desired: CleanupLibrary(prompts: [], workflows: []))
        return persist(candidate)
    }

    @discardableResult
    func prepareDictionary() -> Bool {
        guard isAvailable else { return false }
        guard dictionary == nil else { return true }
        var candidate = payload
        candidate.dictionary = DictionaryState(desired: [])
        return persist(candidate)
    }

    @discardableResult
    func recordCleanup(previous: CleanupLibrary, desired: CleanupLibrary) -> Bool {
        guard isAvailable else { return false }
        guard previous != desired else { return true }
        var state = cleanup ?? CleanupState(desired: previous)
        for prompt in desired.prompts where previous.prompts.first(where: { $0.id == prompt.id }) != prompt {
            state.pendingPromptDeletes.removeAll { $0 == prompt.id }
            if let index = state.pendingPromptUpserts.firstIndex(where: { $0.id == prompt.id }) {
                state.pendingPromptUpserts[index] = prompt
            } else {
                state.pendingPromptUpserts.append(prompt)
            }
        }
        for prompt in previous.prompts where !desired.prompts.contains(where: { $0.id == prompt.id }) {
            state.pendingPromptUpserts.removeAll { $0.id == prompt.id }
            if !state.pendingPromptDeletes.contains(prompt.id) { state.pendingPromptDeletes.append(prompt.id) }
        }
        for workflow in desired.workflows where previous.workflows.first(where: { $0.id == workflow.id }) != workflow {
            state.pendingWorkflowDeletes.removeAll { $0 == workflow.id }
            if let index = state.pendingWorkflowUpserts.firstIndex(where: { $0.id == workflow.id }) {
                state.pendingWorkflowUpserts[index] = workflow
            } else {
                state.pendingWorkflowUpserts.append(workflow)
            }
        }
        for workflow in previous.workflows where !desired.workflows.contains(where: { $0.id == workflow.id }) {
            state.pendingWorkflowUpserts.removeAll { $0.id == workflow.id }
            if !state.pendingWorkflowDeletes.contains(workflow.id) { state.pendingWorkflowDeletes.append(workflow.id) }
        }
        if previous.prompts.map(\.id) != desired.prompts.map(\.id) { state.promptOrder = desired.prompts.map(\.id) }
        if previous.workflows.map(\.id) != desired.workflows.map(\.id) { state.workflowOrder = desired.workflows.map(\.id) }
        state.desired = desired
        state.revision += 1
        var candidate = payload
        candidate.cleanup = state
        return persist(candidate)
    }

    @discardableResult
    func recordDictionary(previous: [String], desired: [String]) -> Bool {
        guard isAvailable else { return false }
        let previous = AppPreferences.normalizedDictationDictionary(previous)
        let desired = AppPreferences.normalizedDictationDictionary(desired)
        guard previous != desired else { return true }
        var state = dictionary ?? DictionaryState(desired: previous)
        for term in desired where !previous.contains(term) {
            state.pendingDeletes.removeAll { $0 == term }
            if !state.pendingUpserts.contains(term) { state.pendingUpserts.append(term) }
        }
        for term in previous where !desired.contains(term) {
            state.pendingUpserts.removeAll { $0 == term }
            if !state.pendingDeletes.contains(term) { state.pendingDeletes.append(term) }
        }
        state.order = desired
        state.desired = desired
        state.revision += 1
        var candidate = payload
        candidate.dictionary = state
        return persist(candidate)
    }

    @discardableResult
    func updateCleanupDesired(_ library: CleanupLibrary, revision: UInt64) -> Bool {
        guard isAvailable, var state = cleanup, state.revision == revision else { return false }
        state.desired = library
        var candidate = payload
        candidate.cleanup = state
        return persist(candidate)
    }

    @discardableResult
    func updateDictionaryDesired(_ terms: [String], revision: UInt64) -> Bool {
        guard isAvailable, var state = dictionary, state.revision == revision else { return false }
        state.desired = AppPreferences.normalizedDictationDictionary(terms)
        var candidate = payload
        candidate.dictionary = state
        return persist(candidate)
    }

    @discardableResult
    func acknowledgeCleanup(_ library: CleanupLibrary, revision: UInt64) -> Bool {
        guard isAvailable, let state = cleanup, state.revision == revision else { return false }
        var candidate = payload
        candidate.cleanup = CleanupState(confirmed: library, desired: library, revision: revision)
        return persist(candidate)
    }

    @discardableResult
    func acknowledgeDictionary(_ terms: [String], revision: UInt64) -> Bool {
        guard isAvailable, let state = dictionary, state.revision == revision else { return false }
        let terms = AppPreferences.normalizedDictationDictionary(terms)
        var candidate = payload
        candidate.dictionary = DictionaryState(confirmed: terms, desired: terms, revision: revision)
        return persist(candidate)
    }

    private func persist(_ candidate: Payload) -> Bool {
        payload = candidate
        do {
            let data = try encoder(candidate)
            defaults?.set(data, forKey: Self.key)
            return true
        } catch {
            defaults?.set(true, forKey: Self.disabledKey)
            disable()
            return false
        }
    }

    private func disable() {
        isAvailable = false
        logger.log("Cloud sync journal unavailable.")
    }
}

@MainActor
final class CloudSyncNullLogger: LogWriting {
    func log(_ message: String) { }
}
