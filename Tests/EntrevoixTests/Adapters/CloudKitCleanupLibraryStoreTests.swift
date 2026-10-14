import CloudKit
import Foundation
import XCTest
@testable import Entrevoix
@testable import EntrevoixCore

#if !M03_TEST_SEAM_MISSING
final class CloudKitCleanupLibraryStoreTests: XCTestCase {
    @MainActor
    func testReadsEveryPageAndRecognizesFinalMarker() async throws {
        let fixture = M03LibraryFixture()
        let fake = M03RecordAccessFake(pages: try fixture.pages())
        let actual = try await CloudKitCleanupLibraryStore(access: fake.access).fetchLibrary()
        XCTAssertEqual(actual, fixture.library)
        XCTAssertEqual(fake.queryCount, 1)
        XCTAssertEqual(fake.continuationCount, 2)
    }

    @MainActor
    func testMissingMarkerReturnsNilAfterAllPagesAndTombstonesReturnEmpty() async throws {
        let fixture = M03LibraryFixture()
        let missing = M03RecordAccessFake(pages: try fixture.pages(marker: false))
        let absent = try await CloudKitCleanupLibraryStore(access: missing.access).fetchLibrary()
        XCTAssertNil(absent)
        XCTAssertEqual(missing.queryCount, 1)
        XCTAssertEqual(missing.continuationCount, 2)

        let empty = M03RecordAccessFake(pages: [[fixture.tombstone()], [fixture.tombstone()], [fixture.marker()]])
        let actual = try await CloudKitCleanupLibraryStore(access: empty.access).fetchLibrary()
        XCTAssertEqual(actual, CleanupLibrary(prompts: [], workflows: []))
    }

    @MainActor
    func testLatePageAndRecordFailuresPropagateWithoutMigrationOrSeeding() async throws {
        let fixture = M03LibraryFixture()
        for recordFailure in [false, true] {
            for bootstrap in [false, true] {
                let fake = M03RecordAccessFake(
                    pages: [[fixture.tombstone()], [try fixture.prompt(fixture.p2, order: 1)] + (bootstrap ? [] : [fixture.marker()]), []],
                    finalPageError: recordFailure ? nil : CKError(.networkFailure),
                    finalRecordError: recordFailure ? CKError(.networkFailure) : nil
                )
                let store = CloudKitCleanupLibraryStore(access: fake.access)
                await m03AssertThrows({ () async throws -> CleanupLibrary? in
                    if bootstrap {
                        return try await store.bootstrap(localLibrary: fixture.library, seedLocalLibrary: true)
                    }
                    return try await store.fetchLibrary()
                }, matching: { ($0 as? CKError)?.code == .networkFailure })
                XCTAssertEqual(fake.modifyCount, 0)
                XCTAssertEqual(fake.legacyLookupCount, 0)
            }
        }
    }

    @MainActor
    func testMalformedLivePayloadAndKindThrowEvenWithoutMarker() async throws {
        let fixture = M03LibraryFixture()
        for hasMarker in [false, true] {
            for kind in ["prompt", "workflow"] {
                for payload in [nil, "not Data" as CKRecordValue?, Data([0xff]) as CKRecordValue?] {
                    let invalid = CKRecord(recordType: "CleanupLibraryItemV2", recordID: CKRecord.ID(recordName: "invalid"))
                    invalid["kind"] = kind as CKRecordValue
                    invalid["payload"] = payload
                    let fake = M03RecordAccessFake(pages: [[fixture.tombstone()], [], [invalid] + (hasMarker ? [fixture.marker()] : [])])
                    await m03AssertThrows({
                        try await CloudKitCleanupLibraryStore(access: fake.access).fetchLibrary()
                    }, matching: { ($0 as? CloudKitRecordAccessError) == .invalidRecord })
                }
            }
            for kind in [nil, "unknown"] {
                let invalid = try fixture.prompt(fixture.p1, order: 0)
                invalid["kind"] = kind.map { $0 as CKRecordValue }
                let fake = M03RecordAccessFake(pages: [[fixture.tombstone()], [], [invalid] + (hasMarker ? [fixture.marker()] : [])])
                await m03AssertThrows({
                    try await CloudKitCleanupLibraryStore(access: fake.access).fetchLibrary()
                }, matching: { ($0 as? CloudKitRecordAccessError) == .invalidRecord })
            }
        }
    }

    @MainActor
    func testDuplicateIdentifiersRejectV2AndLegacyButKindsHaveSeparateNamespaces() async throws {
        let fixture = M03LibraryFixture()
        for workflow in [false, true] {
            let first = workflow ? try fixture.workflow(fixture.w1, order: 0) : try fixture.prompt(fixture.p1, order: 0)
            let duplicate = CKRecord(recordType: first.recordType, recordID: CKRecord.ID(recordName: "duplicate-payload"))
            duplicate["kind"] = first["kind"]
            duplicate["payload"] = first["payload"]
            duplicate["order"] = 1 as CKRecordValue
            let fake = M03RecordAccessFake(pages: [[first], [fixture.tombstone()], [duplicate, fixture.marker()]])
            await m03AssertThrows({
                try await CloudKitCleanupLibraryStore(access: fake.access).fetchLibrary()
            }, matching: { ($0 as? CloudKitRecordAccessError) == .duplicateIdentifier })

            let legacyLibrary = CleanupLibrary(
                prompts: workflow ? [fixture.p1] : [fixture.p1, fixture.p1],
                workflows: workflow ? [fixture.w1, fixture.w1] : [fixture.w1]
            )
            let legacy = CKRecord(recordType: "CleanupLibrary", recordID: CKRecord.ID(recordName: "library-v1"))
            legacy["payload"] = try JSONEncoder().encode(legacyLibrary) as CKRecordValue
            let migration = M03RecordAccessFake(pages: try fixture.pages(marker: false), legacyRecord: legacy)
            await m03AssertThrows({
                try await CloudKitCleanupLibraryStore(access: migration.access).bootstrap(localLibrary: fixture.library, seedLocalLibrary: true)
            }, matching: { ($0 as? CloudKitRecordAccessError) == .duplicateIdentifier })
            XCTAssertEqual(migration.modifyCount, 0)
        }

        let separateKinds = M03RecordAccessFake(pages: [
            [try fixture.prompt(fixture.p1, order: 0)], [], [try fixture.workflow(fixture.w1, order: 0), fixture.marker()]
        ])
        let actual = try await CloudKitCleanupLibraryStore(access: separateKinds.access).fetchLibrary()
        XCTAssertEqual(actual, CleanupLibrary(prompts: [fixture.p1], workflows: [fixture.w1]))
    }

    @MainActor
    func testCancellationAfterSuccessfulFinalContinuationThrowsAndNeverSeeds() async throws {
        let fixture = M03LibraryFixture()
        for bootstrap in [false, true] {
            let suspended = expectation(description: "final library page suspended")
            let gate = M03PageGate(entered: suspended)
            let fake = M03RecordAccessFake(pages: try fixture.pages(marker: !bootstrap), finalPageGate: gate)
            let store = CloudKitCleanupLibraryStore(access: fake.access)
            let task = Task { @MainActor () async throws -> CleanupLibrary? in
                if bootstrap {
                    return try await store.bootstrap(localLibrary: fixture.library, seedLocalLibrary: true)
                }
                return try await store.fetchLibrary()
            }
            await fulfillment(of: [suspended], timeout: 2)
            task.cancel()
            gate.release()
            await m03AssertThrows({ try await task.value }, matching: { $0 is CancellationError })
            XCTAssertEqual(fake.modifyCount, 0)
        }
    }

    @MainActor
    func testCancellationDuringLegacyUnknownItemThrowsAndNeverSeeds() async throws {
        let fixture = M03LibraryFixture()
        let fake = M03RecordAccessFake(pages: [[]])
        let suspended = expectation(description: "legacy library lookup suspended")
        var lookup: CheckedContinuation<CKRecord, Error>?
        let access = CloudKitRecordAccess(query: fake.access.query, record: { id in
            XCTAssertEqual(id.recordName, "library-v1")
            return try await withCheckedThrowingContinuation { continuation in
                lookup = continuation
                suspended.fulfill()
            }
        }, modify: fake.access.modify)
        let store = CloudKitCleanupLibraryStore(access: access)
        let task = Task { @MainActor in
            try await store.bootstrap(localLibrary: fixture.library, seedLocalLibrary: true)
        }
        await fulfillment(of: [suspended], timeout: 2)
        task.cancel()
        let continuation = try XCTUnwrap(lookup)
        continuation.resume(throwing: CKError(.unknownItem))
        await m03AssertThrows({ try await task.value }, matching: { $0 is CancellationError })
        XCTAssertEqual(fake.modifyCount, 0)
    }

    @MainActor
    func testSaveConfirmsMarkerLiveItemsAndTombstones() async throws {
        let fixture = M03LibraryFixture()
        let library = CleanupLibrary(prompts: [fixture.p2], workflows: [fixture.w2])
        for previous in [fixture.library, nil] {
            let fake = M03RecordAccessFake(pages: [[]])
            let writes = M03WriteCapture()
            let store = CloudKitCleanupLibraryStore(access: writes.access(fake))
            try await store.saveLibrary(library, replacing: previous)
            let records = try XCTUnwrap(writes.batches.first)
            let expected = previous == nil
                ? [fixture.marker(), try fixture.prompt(fixture.p2, order: 0), try fixture.workflow(fixture.w2, order: 0)]
                : [fixture.marker(), try fixture.prompt(fixture.p2, order: 0), try fixture.workflow(fixture.w2, order: 0),
                   fixture.deleted(kind: "prompt", id: fixture.p1.id), fixture.deleted(kind: "workflow", id: fixture.w1.id)]
            m03AssertRecords(records, equalTo: expected)
            for id in records.map(\.recordID) {
                for failure in [M03WriteCapture.Failure.record, .omission] {
                    writes.reset(failure: failure, targetID: id)
                    await m03AssertThrows({ try await store.saveLibrary(library, replacing: previous) }, matching: failure.matches)
                }
            }
            writes.reset(failure: .operation)
            await m03AssertThrows({ try await store.saveLibrary(library, replacing: previous) }, matching: M03WriteCapture.Failure.operation.matches)
        }
    }

    @MainActor
    func testBootstrapRequiresConfirmedSeedAndLegacyMigration() async throws {
        let fixture = M03LibraryFixture()
        let legacy = CKRecord(recordType: "CleanupLibrary", recordID: CKRecord.ID(recordName: "library-v1"))
        legacy["payload"] = try JSONEncoder().encode(fixture.library) as CKRecordValue
        for legacyRecord in [nil, legacy] {
            let fake = M03RecordAccessFake(pages: [[]], legacyRecord: legacyRecord)
            let writes = M03WriteCapture()
            let store = CloudKitCleanupLibraryStore(access: writes.access(fake))
            let supplied = legacyRecord == nil ? fixture.library : CleanupLibrary(prompts: [], workflows: [])
            let actual = try await store.bootstrap(localLibrary: supplied, seedLocalLibrary: true)
            XCTAssertEqual(actual, fixture.library)
            writes.reset(failure: .omission, targetID: fixture.marker().recordID)
            await m03AssertThrows({ try await store.bootstrap(localLibrary: supplied, seedLocalLibrary: true) }, matching: M03WriteCapture.Failure.omission.matches)
        }
    }

    @MainActor
    func testSaveBatches401RecordsStopsAtSecondFailureAndRetriesSameIDs() async throws {
        let prompts = (1...400).map { index in
            CleanupPrompt(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", index))!, name: "P\(index)", systemImageName: "sparkles", instructions: "x")
        }
        let library = CleanupLibrary(prompts: prompts, workflows: [])
        try await m03AssertBatchedWrites { access in
            try await CloudKitCleanupLibraryStore(access: access).saveLibrary(library, replacing: nil)
        }
    }

    @MainActor
    func testPromptOrderedDiffRoundTripsAndDictionaryControls() async throws {
        try await m03AssertDictionaryOrderedRoundTrips()
        try await assertOrderedRoundTrips(workflows: false)
    }

    @MainActor
    func testWorkflowOrderedDiffRoundTrips() async throws {
        try await assertOrderedRoundTrips(workflows: true)
    }

    @MainActor
    private func assertOrderedRoundTrips(workflows: Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let fixture = M03LibraryFixture()
        let prompts = [
            CleanupPrompt(id: fixture.p1.id, name: "A", systemImageName: "sparkles", instructions: "x"),
            CleanupPrompt(id: UUID(uuidString: "00000000-0000-0000-0000-000000000003")!, name: "B", systemImageName: "sparkles", instructions: "x"),
            CleanupPrompt(id: fixture.p2.id, name: "C", systemImageName: "sparkles", instructions: "x")
        ]
        let orderedWorkflows = prompts.map { CleanupWorkflow(id: $0.id, name: $0.name, promptIDs: [prompts[0].id]) }
        XCTAssertGreaterThan(prompts[1].id.uuidString, prompts[2].id.uuidString, file: file, line: line)
        let cases: [(previous: [Int], desired: [Int], live: [Int], deleted: [Int], edit: Bool)] = [
            ([0, 1], [1, 2], [1, 2], [0], false),
            ([0, 1, 2], [2, 0, 1], [2, 0, 1], [], false),
            ([0, 1, 2], [0, 2], [2], [1], false),
            ([0, 1], [0, 1], [0], [], true),
            ([0, 1], [0, 1], [], [], false)
        ]
        for scenario in cases {
            let previous = CleanupLibrary(
                prompts: workflows ? [] : scenario.previous.map { prompts[$0] },
                workflows: workflows ? scenario.previous.map { orderedWorkflows[$0] } : []
            )
            var desiredPrompts = prompts
            var desiredWorkflows = orderedWorkflows
            if scenario.edit {
                desiredPrompts[0] = CleanupPrompt(id: prompts[0].id, name: "edited", systemImageName: "sparkles", instructions: "x")
                desiredWorkflows[0] = CleanupWorkflow(id: prompts[0].id, name: "edited", promptIDs: [prompts[0].id])
            }
            let desired = CleanupLibrary(
                prompts: workflows ? [] : scenario.desired.map { desiredPrompts[$0] },
                workflows: workflows ? scenario.desired.map { desiredWorkflows[$0] } : []
            )
            let fake = M03RecordAccessFake(pages: [[]])
            let writes = M03WriteCapture()
            let store = CloudKitCleanupLibraryStore(access: writes.access(fake))
            let _: Void = try await store.saveLibrary(previous, replacing: nil)
            writes.reset()
            let _: Void = try await store.saveLibrary(desired, replacing: previous)
            var expected = [fixture.marker()]
            for (order, index) in scenario.desired.enumerated() where scenario.live.contains(index) {
                expected.append(workflows
                    ? try fixture.workflow(desiredWorkflows[index], order: order)
                    : try fixture.prompt(desiredPrompts[index], order: order))
            }
            expected += scenario.deleted.map { fixture.deleted(kind: workflows ? "workflow" : "prompt", id: prompts[$0].id) }
            m03AssertRecords(writes.batches.flatMap { $0 }, equalTo: expected, file: file, line: line)
            let records = Array(writes.server.values)
            let markerID = fixture.marker().recordID
            let readback = M03RecordAccessFake(pages: [
                records.filter { $0.recordID != markerID }, records.filter { $0.recordID == markerID }
            ])
            let actual = try await CloudKitCleanupLibraryStore(access: readback.access).fetchLibrary()
            XCTAssertEqual(actual, desired, "previous=\(scenario.previous), desired=\(scenario.desired), edit=\(scenario.edit), workflows=\(workflows)", file: file, line: line)
        }
    }

    @MainActor
    func testEqualOrdersUseUUIDTieBreakBeforeMissingOrders() async throws {
        let fixture = M03LibraryFixture()
        let p3 = CleanupPrompt(id: UUID(uuidString: "00000000-0000-0000-0000-000000000000")!, name: "P3", systemImageName: "sparkles", instructions: "x")
        let w3 = CleanupWorkflow(id: p3.id, name: "W3", promptIDs: [fixture.p1.id])
        let fake = M03RecordAccessFake(pages: [
            [try fixture.prompt(p3, order: nil), try fixture.workflow(w3, order: nil)],
            [try fixture.prompt(fixture.p2, order: 0), try fixture.workflow(fixture.w2, order: 0)],
            [try fixture.prompt(fixture.p1, order: 0), try fixture.workflow(fixture.w1, order: 0), fixture.marker()]
        ])
        let actual = try await CloudKitCleanupLibraryStore(access: fake.access).fetchLibrary()
        XCTAssertEqual(actual, CleanupLibrary(prompts: [fixture.p1, fixture.p2, p3], workflows: [fixture.w1, fixture.w2, w3]))
    }
}

private struct M03LibraryFixture {
    let p1 = CleanupPrompt(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, name: "P1", systemImageName: "sparkles", instructions: "x")
    let p2 = CleanupPrompt(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "P2", systemImageName: "sparkles", instructions: "x")
    var w1: CleanupWorkflow { CleanupWorkflow(id: p1.id, name: "W1", promptIDs: [p1.id]) }
    var w2: CleanupWorkflow { CleanupWorkflow(id: p2.id, name: "W2", promptIDs: [p1.id]) }
    var library: CleanupLibrary { CleanupLibrary(prompts: [p1, p2], workflows: [w1, w2]) }

    func marker() -> CKRecord { CKRecord(recordType: "CleanupLibraryItemV2", recordID: CKRecord.ID(recordName: "library-v2")) }
    func deleted(kind: String, id: UUID) -> CKRecord {
        let record = CKRecord(recordType: "CleanupLibraryItemV2", recordID: CKRecord.ID(recordName: "\(kind):\(id.uuidString)"))
        record["kind"] = kind as CKRecordValue
        record["tombstone"] = NSNumber(value: true)
        return record
    }
    func tombstone() -> CKRecord {
        let record = CKRecord(recordType: "CleanupLibraryItemV2", recordID: CKRecord.ID(recordName: "prompt:00000000-0000-0000-0000-000000000099"))
        record["tombstone"] = NSNumber(value: true)
        record["payload"] = Data([0xff]) as CKRecordValue
        return record
    }
    func prompt(_ prompt: CleanupPrompt, order: Int?) throws -> CKRecord {
        try item(kind: "prompt", id: prompt.id, payload: JSONEncoder().encode(prompt), order: order)
    }
    func workflow(_ workflow: CleanupWorkflow, order: Int?) throws -> CKRecord {
        try item(kind: "workflow", id: workflow.id, payload: JSONEncoder().encode(workflow), order: order)
    }
    private func item(kind: String, id: UUID, payload: Data, order: Int?) -> CKRecord {
        let record = CKRecord(recordType: "CleanupLibraryItemV2", recordID: CKRecord.ID(recordName: "\(kind):\(id.uuidString)"))
        record["kind"] = kind as CKRecordValue
        record["payload"] = payload as CKRecordValue
        record["order"] = order.map { $0 as CKRecordValue }
        record["tombstone"] = NSNumber(value: false)
        return record
    }
    func pages(marker includeMarker: Bool = true) throws -> [[CKRecord]] {
        [[tombstone()], [try prompt(p2, order: 1), try workflow(w2, order: 1)],
         [try prompt(p1, order: 0), try workflow(w1, order: 0)] + (includeMarker ? [marker()] : [])]
    }
}

@MainActor
final class M03WriteCapture {
    enum Failure {
        case operation, record, omission
        func matches(_ error: Error) -> Bool {
            switch self {
            case .operation, .record: return (error as? CKError)?.code == .networkFailure
            // Compare case identity without referencing the not-yet-implemented enum case.
            case .omission: return error is CloudKitRecordAccessError && String(describing: error) == "missingSaveResult"
            }
        }
    }
    var failure: Failure?
    var failureBatch = 1
    var targetID: CKRecord.ID?
    private(set) var batches: [[CKRecord]] = []
    private(set) var server: [CKRecord.ID: CKRecord] = [:]

    func reset(failure: Failure? = nil, targetID: CKRecord.ID? = nil, batch: Int = 1) {
        batches = []
        self.failure = failure
        self.targetID = targetID
        failureBatch = batch
    }

    func access(_ fake: M03RecordAccessFake) -> CloudKitRecordAccess {
        CloudKitRecordAccess(query: fake.access.query, record: fake.access.record, modify: { records, ids, policy, atomic in
            self.batches.append(records)
            XCTAssertEqual(ids, [])
            XCTAssertEqual(policy, .allKeys)
            XCTAssertFalse(atomic)
            let injected = self.batches.count == self.failureBatch ? self.failure : nil
            if injected == .operation { throw CKError(.networkFailure) }
            let target = self.targetID ?? records.first?.recordID
            var results: [CKRecord.ID: Result<CKRecord, Error>] = [:]
            for record in records {
                if record.recordID == target, injected == .record {
                    results[record.recordID] = .failure(CKError(.networkFailure))
                } else {
                    self.server[record.recordID] = record
                    if record.recordID != target || injected != .omission {
                        results[record.recordID] = .success(record)
                    }
                }
            }
            return (saveResults: results, deleteResults: [:])
        })
    }
}

@MainActor
func m03AssertRecords(_ actual: [CKRecord], equalTo expected: [CKRecord], file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(Set(actual.map(\.recordID)), Set(expected.map(\.recordID)), file: file, line: line)
    XCTAssertEqual(actual.count, expected.count, file: file, line: line)
    for expectedRecord in expected {
        guard let record = actual.first(where: { $0.recordID == expectedRecord.recordID }) else { continue }
        XCTAssertEqual(record.recordType, expectedRecord.recordType, file: file, line: line)
        XCTAssertEqual(Set(record.allKeys()), Set(expectedRecord.allKeys()), file: file, line: line)
        for key in expectedRecord.allKeys() {
            if key == "payload" {
                do {
                    let actualData = try XCTUnwrap(record[key] as? Data, file: file, line: line)
                    let expectedData = try XCTUnwrap(expectedRecord[key] as? Data, file: file, line: line)
                    // JSON object key order is not part of the stored payload's meaning.
                    let actualJSON = try JSONSerialization.jsonObject(with: actualData, options: .fragmentsAllowed)
                    let expectedJSON = try JSONSerialization.jsonObject(with: expectedData, options: .fragmentsAllowed)
                    XCTAssertEqual(try XCTUnwrap(actualJSON as? NSObject, file: file, line: line),
                                   try XCTUnwrap(expectedJSON as? NSObject, file: file, line: line), file: file, line: line)
                } catch {
                    XCTFail("Expected valid JSON Data payloads: \(type(of: error))", file: file, line: line)
                }
            } else {
                XCTAssertEqual(record[key] as? NSObject, expectedRecord[key] as? NSObject, file: file, line: line)
            }
        }
    }
}

@MainActor
func m03AssertBatchedWrites(_ save: @MainActor (CloudKitRecordAccess) async throws -> Void,
                           file: StaticString = #filePath, line: UInt = #line) async throws {
    let fake = M03RecordAccessFake(pages: [[]])
    let complete = M03WriteCapture()
    try await save(complete.access(fake))
    XCTAssertEqual(complete.batches.map(\.count), [200, 200, 1], file: file, line: line)
    let expectedIDs = Set(complete.batches.flatMap { $0.map(\.recordID) })
    XCTAssertEqual(expectedIDs.count, 401, file: file, line: line)
    for failure in [M03WriteCapture.Failure.operation, .record, .omission] {
        let writes = M03WriteCapture()
        writes.reset(failure: failure, batch: 2)
        let access = writes.access(fake)
        await m03AssertThrows({ try await save(access) }, matching: failure.matches, file: file, line: line)
        XCTAssertEqual(writes.batches.map(\.count), [200, 200], file: file, line: line)
        let attemptedIDs = Set(writes.batches.flatMap { $0.map(\.recordID) })
        XCTAssertEqual(attemptedIDs, Set(complete.batches.prefix(2).flatMap { $0.map(\.recordID) }), file: file, line: line)
        writes.reset()
        try await save(access)
        XCTAssertEqual(writes.batches.map(\.count), [200, 200, 1], file: file, line: line)
        XCTAssertEqual(Set(writes.batches.flatMap { $0.map(\.recordID) }), expectedIDs, file: file, line: line)
        XCTAssertEqual(Set(writes.server.keys), expectedIDs, file: file, line: line)
        m03AssertRecords(Array(writes.server.values), equalTo: complete.batches.flatMap { $0 }, file: file, line: line)
    }
}

// Shared fake stays in owned test files; no database/container/account is created.
@MainActor
final class M03RecordAccessFake {
    private let pages: [[CKRecord]]
    private let finalPageError: Error?
    private let finalRecordError: Error?
    private let legacyRecord: CKRecord?
    private let finalPageGate: M03PageGate?
    private(set) var queryCount = 0
    private(set) var continuationCount = 0
    private(set) var legacyLookupCount = 0
    private(set) var modifyCount = 0

    init(pages: [[CKRecord]], finalPageError: Error? = nil, finalRecordError: Error? = nil,
         legacyRecord: CKRecord? = nil, finalPageGate: M03PageGate? = nil) {
        precondition(!pages.isEmpty)
        self.pages = pages
        self.finalPageError = finalPageError
        self.finalRecordError = finalRecordError
        self.legacyRecord = legacyRecord
        self.finalPageGate = finalPageGate
    }

    // Required seam: @MainActor init(query:record:modify:) with native-shaped modify result.
    var access: CloudKitRecordAccess {
        CloudKitRecordAccess(query: { _ in
            self.queryCount += 1
            return try await self.page(at: 0)
        }, record: { id in
            self.legacyLookupCount += 1
            guard let record = self.legacyRecord, record.recordID == id else { throw CKError(.unknownItem) }
            return record
        }, modify: { records, ids, _, _ in
            self.modifyCount += 1
            return (saveResults: Dictionary(uniqueKeysWithValues: records.map { ($0.recordID, Result<CKRecord, Error>.success($0)) }),
                    deleteResults: Dictionary(uniqueKeysWithValues: ids.map { ($0, Result<Void, Error>.success(())) }))
        })
    }

    private func page(at index: Int) async throws -> CloudKitRecordAccess.Page {
        let isFinal = index == pages.count - 1
        if isFinal {
            if let finalPageGate { await finalPageGate.wait() }
            if let finalPageError { throw finalPageError }
        }
        var results: [(CKRecord.ID, Result<CKRecord, Error>)] = pages[index].map { ($0.recordID, .success($0)) }
        if isFinal, let finalRecordError {
            results.append((CKRecord.ID(recordName: "failed-record"), .failure(finalRecordError)))
        }
        let next: (@MainActor () async throws -> CloudKitRecordAccess.Page)?
        if isFinal {
            next = nil
        } else {
            next = { @MainActor in
                self.continuationCount += 1
                return try await self.page(at: index + 1)
            }
        }
        return CloudKitRecordAccess.Page(results: results, next: next)
    }
}

@MainActor
final class M03PageGate {
    private let entered: XCTestExpectation
    private var continuation: CheckedContinuation<Void, Never>?
    private var released = false
    init(entered: XCTestExpectation) { self.entered = entered }
    func wait() async {
        await withCheckedContinuation { continuation in
            if released { continuation.resume(); return }
            self.continuation = continuation
            entered.fulfill()
        }
    }
    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

@MainActor
func m03AssertThrows<T>(_ operation: @MainActor () async throws -> T,
                        matching matches: (Error) -> Bool,
                        file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await operation()
        XCTFail("Expected fetch/bootstrap to throw", file: file, line: line)
    } catch {
        XCTAssertTrue(matches(error), "Unexpected error type: \(type(of: error))", file: file, line: line)
    }
}
#else
final class CloudKitCleanupLibraryStoreTests: XCTestCase {
    func testReadsEveryPageAndRecognizesFinalMarker() { XCTFail("M03 adapter seam missing") }
    func testMissingMarkerReturnsNilAfterAllPagesAndTombstonesReturnEmpty() { XCTFail("M03 adapter seam missing") }
    func testLatePageAndRecordFailuresPropagateWithoutMigrationOrSeeding() { XCTFail("M03 adapter seam missing") }
    func testMalformedLivePayloadAndKindThrowEvenWithoutMarker() { XCTFail("M03 adapter seam missing") }
    func testDuplicateIdentifiersRejectV2AndLegacyButKindsHaveSeparateNamespaces() { XCTFail("M03 adapter seam missing") }
    func testCancellationAfterSuccessfulFinalContinuationThrowsAndNeverSeeds() { XCTFail("M03 adapter seam missing") }
    func testCancellationDuringLegacyUnknownItemThrowsAndNeverSeeds() { XCTFail("M03 adapter seam missing") }
    func testEqualOrdersUseUUIDTieBreakBeforeMissingOrders() { XCTFail("M03 adapter seam missing") }
}
#endif
