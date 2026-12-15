import CloudKit
import CryptoKit
import EntrevoixKit
import Foundation

@MainActor
final class DictationDictionaryCloudSync {
    nonisolated static let subscriptionID = "dictation-dictionary-v1-macos"
    var onRemoteTerms: (([String]) -> Void)?

    private let store: any DictationDictionaryCloudStoring
    let journal: CloudSyncJournal
    let logger: any LogWriting
    private var worker: Task<Void, Never>?
    private var queued = false
    private var needsBootstrap = false
    private var needsSubscription = false

    convenience init(store: any DictationDictionaryCloudStoring = CloudKitDictationDictionaryStore()) {
        let logger = CloudSyncNullLogger()
        self.init(store: store, journal: CloudSyncJournal(logger: logger), logger: logger)
    }

    init(store: any DictationDictionaryCloudStoring = CloudKitDictationDictionaryStore(),
         journal: CloudSyncJournal, logger: any LogWriting) {
        self.store = store
        self.journal = journal
        self.logger = logger
    }

    deinit {
        worker?.cancel()
    }

    func start(with localTerms: [String], seedLocalTerms: Bool) {
        guard journal.prepareDictionary() else { return }
        if journal.dictionary?.confirmed == nil, seedLocalTerms {
            guard journal.recordDictionary(previous: journal.dictionary!.desired, desired: localTerms) else { return }
        }
        needsBootstrap = true
        needsSubscription = true
        enqueue()
    }

    func publish(_ terms: [String]) {
        guard journal.prepareDictionary(),
              journal.recordDictionary(previous: journal.dictionary!.desired, desired: terms) else { return }
        enqueue()
    }

    func refresh() {
        guard journal.prepareDictionary() else { return }
        enqueue()
    }

    private func enqueue() {
        queued = true
        guard worker == nil else { return }
        worker = Task { @MainActor [weak self] in
            await self?.run()
        }
    }

    private func run() async {
        defer { worker = nil }
        while queued, journal.isAvailable, !Task.isCancelled {
            queued = false
            if needsSubscription {
                needsSubscription = false
                do { try await store.ensureSubscription(id: Self.subscriptionID) }
                catch { logger.log("Cloud sync subscription failed.") }
            }
            do {
                var bootstrapped: [String]?
                if needsBootstrap {
                    needsBootstrap = false
                    bootstrapped = try await store.bootstrap(localTerms: [], seedLocalTerms: false)
                }
                guard journal.isAvailable, !Task.isCancelled else { return }
                let remote: [String]?
                if let bootstrapped, let state = journal.dictionary, !hasPending(state) {
                    remote = bootstrapped
                } else {
                    remote = try await store.fetchTerms()
                }
                guard journal.isAvailable, !Task.isCancelled, let state = journal.dictionary else { return }
                var merged = AppPreferences.canonicalDictationDictionary(remote ?? [])
                    .filter { !state.pendingDeletes.contains($0) && !state.pendingUpserts.contains($0) }
                merged += state.pendingUpserts
                if let order = state.order {
                    merged = merged.filter { !order.contains($0) } + order.filter { merged.contains($0) }
                }
                let pending = hasPending(state)
                if pending {
                    guard journal.updateDictionaryDesired(merged, revision: state.revision) else { return }
                } else {
                    guard journal.acknowledgeDictionary(merged, revision: state.revision) else { return }
                }
                onRemoteTerms?(merged)
                if pending {
                    try await store.saveTerms(merged, replacing: remote)
                    guard journal.isAvailable, !Task.isCancelled else { return }
                    journal.acknowledgeDictionary(merged, revision: state.revision)
                }
            } catch {
                logger.log("Cloud sync failed; pending changes retained.")
            }
        }
    }

    private func hasPending(_ state: CloudSyncJournal.DictionaryState) -> Bool {
        !state.pendingUpserts.isEmpty || !state.pendingDeletes.isEmpty || state.order != nil
    }
}

@MainActor
final class CloudKitDictationDictionaryStore: DictationDictionaryCloudStoring {
    private static let containerIdentifier = "iCloud.app.entrevoix.shared"
    private static let recordType = "DictationDictionaryItemV1"
    private static let markerRecordName = "dictionary-v1"
    private static let payloadKey = "payload"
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

    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String] {
        if let terms = try await fetchTerms() { return terms }
        let normalizedTerms = AppPreferences.canonicalDictationDictionary(localTerms)
        if seedLocalTerms { try await saveTerms(normalizedTerms, replacing: nil) }
        return normalizedTerms
    }

    func fetchTerms() async throws -> [String]? {
        try Task.checkCancellation()
        var page = try await access.query(CKQuery(recordType: Self.recordType, predicate: NSPredicate(value: true)))
        try Task.checkCancellation()
        var marker = false
        var terms = [(Int, String)]()
        while true {
            for (_, result) in page.results {
                let record = try result.get()
                if record.recordID.recordName == Self.markerRecordName { marker = true; continue }
                if (record[Self.tombstoneKey] as? NSNumber)?.boolValue == true { continue }
                guard let payload = record[Self.payloadKey] as? Data,
                      let term = try? JSONDecoder().decode(String.self, from: payload) else { throw CloudKitRecordAccessError.invalidRecord }
                terms.append((record[Self.orderKey] as? Int ?? .max, term))
            }
            guard let next = page.next else { break }
            try Task.checkCancellation()
            page = try await next()
            try Task.checkCancellation()
        }
        guard marker else { return nil }
        return AppPreferences.canonicalDictationDictionary(
            terms.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }.map(\.1)
        )
    }

    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws {
        let normalizedTerms = AppPreferences.canonicalDictationDictionary(terms)
        let previousTerms = AppPreferences.canonicalDictationDictionary(previousTerms ?? [])
        let previousOrders = Dictionary(previousTerms.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
        var records = [markerRecord()]
        for (order, term) in normalizedTerms.enumerated() where previousOrders[term] != order || previousTerms.isEmpty {
            records.append(try itemRecord(term, order: order))
        }
        for term in Set(previousTerms).subtracting(normalizedTerms) {
            records.append(tombstoneRecord(term))
        }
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
        let subscription = CKQuerySubscription(recordType: Self.recordType, predicate: NSPredicate(value: true), subscriptionID: CKSubscription.ID(id), options: [.firesOnRecordCreation, .firesOnRecordUpdate, .firesOnRecordDeletion])
        let notificationInfo = CKSubscription.NotificationInfo()
        notificationInfo.shouldSendContentAvailable = true
        subscription.notificationInfo = notificationInfo
        _ = try await database.save(subscription)
    }

    private func markerRecord() -> CKRecord { CKRecord(recordType: Self.recordType, recordID: CKRecord.ID(recordName: Self.markerRecordName)) }
    private func itemRecord(_ term: String, order: Int) throws -> CKRecord {
        let record = CKRecord(recordType: Self.recordType, recordID: recordID(for: term))
        record[Self.payloadKey] = try JSONEncoder().encode(term) as CKRecordValue
        record[Self.orderKey] = order as CKRecordValue
        record[Self.tombstoneKey] = NSNumber(value: false)
        return record
    }
    private func tombstoneRecord(_ term: String) -> CKRecord {
        let record = CKRecord(recordType: Self.recordType, recordID: recordID(for: term))
        record[Self.tombstoneKey] = NSNumber(value: true)
        return record
    }
    private func recordID(for term: String) -> CKRecord.ID {
        let digest = SHA256.hash(data: Data(term.utf8)).map { String(format: "%02x", $0) }.joined()
        return CKRecord.ID(recordName: "term:\(digest)")
    }
}

extension AppPreferences {
    /// Core normalization, then first-seen dedupe under Swift's canonical-equivalence `==`,
    /// matching the pre-migration app (core 0.2.0 dedupes by bytes, so "café" NFC and NFD both survive).
    /// shortcut: app-side canonical dedupe, drop once the core dedupes dictation terms on an NFC key.
    static func canonicalDictationDictionary(_ terms: [String]) -> [String] {
        var seen = Set<String>()
        return normalizedDictationDictionary(terms).filter { seen.insert($0).inserted }
    }
}
