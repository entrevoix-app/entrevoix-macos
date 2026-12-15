import CloudKit

enum CloudKitRecordAccessError: Error, Equatable {
    case invalidRecord
    case duplicateIdentifier
    case missingSaveResult
}

@MainActor
struct CloudKitRecordAccess {
    struct Page {
        let results: [(CKRecord.ID, Result<CKRecord, Error>)]
        let next: (@MainActor () async throws -> Page)?
    }

    typealias ModifyResults = (
        saveResults: [CKRecord.ID: Result<CKRecord, Error>],
        deleteResults: [CKRecord.ID: Result<Void, Error>]
    )

    let query: @MainActor (CKQuery) async throws -> Page
    let record: @MainActor (CKRecord.ID) async throws -> CKRecord
    let modify: @MainActor ([CKRecord], [CKRecord.ID], CKModifyRecordsOperation.RecordSavePolicy, Bool) async throws -> ModifyResults

    init(query: @escaping @MainActor (CKQuery) async throws -> Page,
         record: @escaping @MainActor (CKRecord.ID) async throws -> CKRecord,
         modify: @escaping @MainActor ([CKRecord], [CKRecord.ID], CKModifyRecordsOperation.RecordSavePolicy, Bool) async throws -> ModifyResults) {
        self.query = query
        self.record = record
        self.modify = modify
    }

    init(database: CKDatabase) {
        self.init(query: { query in
            let (results, cursor) = try await database.records(matching: query)
            return Self.page(database: database, results: results, cursor: cursor)
        }, record: { id in
            try await database.record(for: id)
        }, modify: { records, ids, policy, atomically in
            try await database.modifyRecords(saving: records, deleting: ids, savePolicy: policy, atomically: atomically)
        })
    }

    func save(_ records: [CKRecord]) async throws {
        for start in stride(from: 0, to: records.count, by: 200) {
            let batch = Array(records[start..<min(start + 200, records.count)])
            let results = try await modify(batch, [], .allKeys, false)
            for record in batch {
                guard let result = results.saveResults[record.recordID] else {
                    throw CloudKitRecordAccessError.missingSaveResult
                }
                _ = try result.get()
            }
        }
    }

    private static func page(database: CKDatabase, results: [(CKRecord.ID, Result<CKRecord, Error>)], cursor: CKQueryOperation.Cursor?) -> Page {
        guard let cursor else { return Page(results: results, next: nil) }
        return Page(results: results, next: {
            let (results, nextCursor) = try await database.records(continuingMatchFrom: cursor)
            return Self.page(database: database, results: results, cursor: nextCursor)
        })
    }
}
