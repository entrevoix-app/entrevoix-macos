import CloudKit
import EntrevoixCore
import Foundation

@MainActor
final class CleanupLibraryCloudSync {
    nonisolated static let subscriptionID = "cleanup-library-v2-macos"
    var onRemoteLibrary: ((CleanupLibrary) -> Void)?

    private let store: any CleanupLibraryCloudStoring
    private var lastLibrary: CleanupLibrary?
    private var initialSyncTask: Task<Void, Never>?
    private var publishTask: Task<Void, Never>?

    init(store: any CleanupLibraryCloudStoring = CloudKitCleanupLibraryStore()) {
        self.store = store
    }

    deinit {
        initialSyncTask?.cancel()
        publishTask?.cancel()
    }

    func start(with localLibrary: CleanupLibrary, seedLocalLibrary: Bool) {
        initialSyncTask?.cancel()
        initialSyncTask = Task { @MainActor [weak self, store] in
            do {
                try await store.ensureSubscription(id: Self.subscriptionID)
                let library = try await store.bootstrap(localLibrary: localLibrary, seedLocalLibrary: seedLocalLibrary)
                guard !Task.isCancelled else { return }
                self?.lastLibrary = library
                self?.onRemoteLibrary?(library)
            } catch { }
        }
    }

    func publish(_ preferences: AppPreferences) {
        let library = CleanupLibrary(prompts: preferences.cleanupPrompts, workflows: preferences.cleanupWorkflows)
        let previousLibrary = lastLibrary
        publishTask?.cancel()
        publishTask = Task { @MainActor [weak self, store] in
            do {
                let replacement = if let previousLibrary { previousLibrary } else { try await store.fetchLibrary() }
                try await store.saveLibrary(library, replacing: replacement)
                guard !Task.isCancelled else { return }
                self?.lastLibrary = library
            } catch { }
        }
    }

    func refresh() {
        initialSyncTask?.cancel()
        initialSyncTask = Task { @MainActor [weak self, store] in
            do {
                guard let library = try await store.fetchLibrary(), !Task.isCancelled else { return }
                self?.lastLibrary = library
                self?.onRemoteLibrary?(library)
            } catch { }
        }
    }
}

@MainActor
final class CloudKitCleanupLibraryStore: CleanupLibraryCloudStoring {
    private static let containerIdentifier = "iCloud.app.entrevoix.shared"
    private static let legacyRecordType = "CleanupLibrary"
    private static let legacyRecordName = "library-v1"
    private static let itemRecordType = "CleanupLibraryItemV2"
    private static let markerRecordName = "library-v2"
    private static let payloadKey = "payload"
    private static let kindKey = "kind"
    private static let orderKey = "order"
    private static let tombstoneKey = "tombstone"

    private let database: CKDatabase?
    private let access: CloudKitRecordAccess

    convenience init() { self.init(database: CKContainer(identifier: Self.containerIdentifier).privateCloudDatabase) }
    init(database: CKDatabase) {
        self.database = database
        access = CloudKitRecordAccess(database: database)
    }
    init(access: CloudKitRecordAccess) {
        database = nil
        self.access = access
    }

    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary {
        if let library = try await fetchV2Library() { return library }
        if let legacyLibrary = try await fetchLegacyLibrary() {
            try await saveLibrary(legacyLibrary, replacing: nil)
            return legacyLibrary
        }
        if seedLocalLibrary { try await saveLibrary(localLibrary, replacing: nil) }
        return localLibrary
    }

    func fetchLibrary() async throws -> CleanupLibrary? { try await fetchV2Library() }

    func saveLibrary(_ library: CleanupLibrary, replacing previousLibrary: CleanupLibrary?) async throws {
        var records = [markerRecord()]
        let oldPrompts = Dictionary(uniqueKeysWithValues: (previousLibrary?.prompts ?? []).map { ($0.id, $0) })
        let oldWorkflows = Dictionary(uniqueKeysWithValues: (previousLibrary?.workflows ?? []).map { ($0.id, $0) })
        let previousPromptOrders = Dictionary(uniqueKeysWithValues: (previousLibrary?.prompts ?? []).enumerated().map { ($0.element.id, $0.offset) })
        let previousWorkflowOrders = Dictionary(uniqueKeysWithValues: (previousLibrary?.workflows ?? []).enumerated().map { ($0.element.id, $0.offset) })
        for (index, prompt) in library.prompts.enumerated() where oldPrompts[prompt.id] != prompt || previousPromptOrders[prompt.id] != index {
            records.append(try itemRecord(prompt, order: index))
        }
        for (index, workflow) in library.workflows.enumerated() where oldWorkflows[workflow.id] != workflow || previousWorkflowOrders[workflow.id] != index {
            records.append(try itemRecord(workflow, order: index))
        }
        for id in Set(oldPrompts.keys).subtracting(library.prompts.map(\.id)) { records.append(tombstoneRecord(kind: .prompt, id: id)) }
        for id in Set(oldWorkflows.keys).subtracting(library.workflows.map(\.id)) { records.append(tombstoneRecord(kind: .workflow, id: id)) }
        try await access.save(records)
    }

    func ensureSubscription(id: String) async throws {
        guard let database else { throw CKError(.internalError) }
        do {
            _ = try await database.subscription(for: CKSubscription.ID(id))
            return
        } catch let error as CKError {
            guard error.code == .unknownItem else { throw error }
        }
        let subscription = CKQuerySubscription(recordType: Self.itemRecordType, predicate: NSPredicate(value: true), subscriptionID: CKSubscription.ID(id), options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion])
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        subscription.notificationInfo = notificationInfo
        _ = try await database.save(subscription)
    }

    private func fetchV2Library() async throws -> CleanupLibrary? {
        try Task.checkCancellation()
        var page = try await access.query(CKQuery(recordType: Self.itemRecordType, predicate: NSPredicate(value: true)))
        try Task.checkCancellation()
        var marker = false
        var prompts = [(Int, CleanupPrompt)]()
        var workflows = [(Int, CleanupWorkflow)]()
        var promptIDs = Set<UUID>()
        var workflowIDs = Set<UUID>()
        while true {
            for (_, result) in page.results {
                let record = try result.get()
                if record.recordID.recordName == Self.markerRecordName { marker = true; continue }
                if (record[Self.tombstoneKey] as? NSNumber)?.boolValue == true { continue }
                guard let kind = ItemKind(rawValue: record[Self.kindKey] as? String ?? ""),
                      let payload = record[Self.payloadKey] as? Data else { throw CloudKitRecordAccessError.invalidRecord }
                let order = record[Self.orderKey] as? Int ?? .max
                switch kind {
                case .prompt:
                    guard let prompt = try? JSONDecoder().decode(CleanupPrompt.self, from: payload) else { throw CloudKitRecordAccessError.invalidRecord }
                    guard promptIDs.insert(prompt.id).inserted else { throw CloudKitRecordAccessError.duplicateIdentifier }
                    prompts.append((order, prompt))
                case .workflow:
                    guard let workflow = try? JSONDecoder().decode(CleanupWorkflow.self, from: payload) else { throw CloudKitRecordAccessError.invalidRecord }
                    guard workflowIDs.insert(workflow.id).inserted else { throw CloudKitRecordAccessError.duplicateIdentifier }
                    workflows.append((order, workflow))
                }
            }
            guard let next = page.next else { break }
            try Task.checkCancellation()
            page = try await next()
            try Task.checkCancellation()
        }
        guard marker else { return nil }
        return CleanupLibrary(
            prompts: prompts.sorted { $0.0 == $1.0 ? $0.1.id.uuidString < $1.1.id.uuidString : $0.0 < $1.0 }.map(\.1),
            workflows: workflows.sorted { $0.0 == $1.0 ? $0.1.id.uuidString < $1.1.id.uuidString : $0.0 < $1.0 }.map(\.1)
        )
    }

    private func fetchLegacyLibrary() async throws -> CleanupLibrary? {
        do {
            try Task.checkCancellation()
            let record = try await access.record(CKRecord.ID(recordName: Self.legacyRecordName))
            try Task.checkCancellation()
            guard record.recordType == Self.legacyRecordType, let payload = record[Self.payloadKey] as? Data,
                  let library = try? JSONDecoder().decode(CleanupLibrary.self, from: payload) else { throw CloudKitRecordAccessError.invalidRecord }
            guard Set(library.prompts.map(\.id)).count == library.prompts.count,
                  Set(library.workflows.map(\.id)).count == library.workflows.count else { throw CloudKitRecordAccessError.duplicateIdentifier }
            return library
        } catch let error as CKError where error.code == .unknownItem {
            try Task.checkCancellation()
            return nil
        }
    }

    private func markerRecord() -> CKRecord { CKRecord(recordType: Self.itemRecordType, recordID: CKRecord.ID(recordName: Self.markerRecordName)) }
    private func itemRecord(_ prompt: CleanupPrompt, order: Int) throws -> CKRecord { try itemRecord(kind: .prompt, id: prompt.id, payload: JSONEncoder().encode(prompt), order: order) }
    private func itemRecord(_ workflow: CleanupWorkflow, order: Int) throws -> CKRecord { try itemRecord(kind: .workflow, id: workflow.id, payload: JSONEncoder().encode(workflow), order: order) }
    private func itemRecord(kind: ItemKind, id: UUID, payload: Data, order: Int) -> CKRecord {
        let record = CKRecord(recordType: Self.itemRecordType, recordID: CKRecord.ID(recordName: "\(kind.rawValue):\(id.uuidString)"))
        record[Self.kindKey] = kind.rawValue as CKRecordValue
        record[Self.payloadKey] = payload as CKRecordValue
        record[Self.orderKey] = order as CKRecordValue
        record[Self.tombstoneKey] = NSNumber(value: false)
        return record
    }
    private func tombstoneRecord(kind: ItemKind, id: UUID) -> CKRecord {
        let record = CKRecord(recordType: Self.itemRecordType, recordID: CKRecord.ID(recordName: "\(kind.rawValue):\(id.uuidString)"))
        record[Self.kindKey] = kind.rawValue as CKRecordValue
        record[Self.tombstoneKey] = NSNumber(value: true)
        return record
    }

    private enum ItemKind: String { case prompt, workflow }
}
