import CloudKit
import CryptoKit
import Foundation
import XCTest
@testable import Entrevoix
@testable import EntrevoixKit

#if !M03_TEST_SEAM_MISSING
final class CloudKitDictationDictionaryStoreTests: XCTestCase {
    @MainActor
    func testReadsEveryPageAndNormalizesTermsWithFinalMarker() async throws {
        let fixture = M03DictionaryFixture()
        let fake = M03RecordAccessFake(pages: try fixture.pages())
        let actual = try await CloudKitDictationDictionaryStore(access: fake.access).fetchTerms()
        XCTAssertEqual(actual, ["A", "Z"])
        XCTAssertEqual(fake.queryCount, 1)
        XCTAssertEqual(fake.continuationCount, 2)
    }

    @MainActor
    func testMissingMarkerReturnsNilAfterAllPagesAndTombstonesReturnEmpty() async throws {
        let fixture = M03DictionaryFixture()
        let missing = M03RecordAccessFake(pages: try fixture.pages(marker: false))
        let absent = try await CloudKitDictationDictionaryStore(access: missing.access).fetchTerms()
        XCTAssertNil(absent)
        XCTAssertEqual(missing.queryCount, 1)
        XCTAssertEqual(missing.continuationCount, 2)

        let empty = M03RecordAccessFake(pages: [[fixture.tombstone()], [fixture.tombstone()], [fixture.marker()]])
        let actual = try await CloudKitDictationDictionaryStore(access: empty.access).fetchTerms()
        XCTAssertEqual(actual, [])
    }

    @MainActor
    func testLatePageAndRecordFailuresPropagateWithoutSeeding() async throws {
        let fixture = M03DictionaryFixture()
        for recordFailure in [false, true] {
            for bootstrap in [false, true] {
                let fake = M03RecordAccessFake(
                    pages: [[fixture.tombstone()], [try fixture.term(" Z ", order: 1)] + (bootstrap ? [] : [fixture.marker()]), []],
                    finalPageError: recordFailure ? nil : CKError(.networkFailure),
                    finalRecordError: recordFailure ? CKError(.networkFailure) : nil
                )
                let store = CloudKitDictationDictionaryStore(access: fake.access)
                await m03AssertThrows({ () async throws -> [String]? in
                    if bootstrap { return try await store.bootstrap(localTerms: ["local"], seedLocalTerms: true) }
                    return try await store.fetchTerms()
                }, matching: { ($0 as? CKError)?.code == .networkFailure })
                XCTAssertEqual(fake.modifyCount, 0)
                XCTAssertEqual(fake.legacyLookupCount, 0)
            }
        }
    }

    @MainActor
    func testMalformedLivePayloadThrowsEvenWithoutMarker() async throws {
        let fixture = M03DictionaryFixture()
        for hasMarker in [false, true] {
            for payload in [nil, "not Data" as CKRecordValue?, Data([0xff]) as CKRecordValue?] {
                let invalid = try fixture.term("invalid", order: 0)
                invalid["payload"] = payload
                let fake = M03RecordAccessFake(pages: [[fixture.tombstone()], [], [invalid] + (hasMarker ? [fixture.marker()] : [])])
                await m03AssertThrows({
                    try await CloudKitDictationDictionaryStore(access: fake.access).fetchTerms()
                }, matching: { ($0 as? CloudKitRecordAccessError) == .invalidRecord })
            }
        }
    }

    @MainActor
    func testCancellationAfterSuccessfulFinalContinuationThrowsAndNeverSeeds() async throws {
        let fixture = M03DictionaryFixture()
        for bootstrap in [false, true] {
            let suspended = expectation(description: "final dictionary page suspended")
            let gate = M03PageGate(entered: suspended)
            let fake = M03RecordAccessFake(pages: try fixture.pages(marker: !bootstrap), finalPageGate: gate)
            let store = CloudKitDictationDictionaryStore(access: fake.access)
            let task = Task { @MainActor () async throws -> [String]? in
                if bootstrap { return try await store.bootstrap(localTerms: ["local"], seedLocalTerms: true) }
                return try await store.fetchTerms()
            }
            await fulfillment(of: [suspended], timeout: 2)
            task.cancel()
            gate.release()
            await m03AssertThrows({ try await task.value }, matching: { $0 is CancellationError })
            XCTAssertEqual(fake.modifyCount, 0)
        }
    }

    @MainActor
    func testSaveConfirmsMarkerLiveTermsAndTombstones() async throws {
        let fixture = M03DictionaryFixture()
        let fake = M03RecordAccessFake(pages: [[]])
        let writes = M03WriteCapture()
        let store = CloudKitDictationDictionaryStore(access: writes.access(fake))
        try await store.saveTerms(["B"], replacing: ["A"])
        let records = try XCTUnwrap(writes.batches.first)
        m03AssertRecords(records, equalTo: [fixture.marker(), try fixture.term("B", order: 0), fixture.deleted("A")])
        for id in records.map(\.recordID) {
            for failure in [M03WriteCapture.Failure.record, .omission] {
                writes.reset(failure: failure, targetID: id)
                await m03AssertThrows({ try await store.saveTerms(["B"], replacing: ["A"]) }, matching: failure.matches)
            }
        }
        writes.reset(failure: .operation)
        await m03AssertThrows({ try await store.saveTerms(["B"], replacing: ["A"]) }, matching: M03WriteCapture.Failure.operation.matches)
    }

    @MainActor
    func testBootstrapRequiresConfirmedNormalizedSeed() async throws {
        let fake = M03RecordAccessFake(pages: [[]])
        let writes = M03WriteCapture()
        let store = CloudKitDictationDictionaryStore(access: writes.access(fake))
        let supplied = [" B ", "A", "B", " "]
        let actual = try await store.bootstrap(localTerms: supplied, seedLocalTerms: true)
        XCTAssertEqual(actual, ["B", "A"])
        m03AssertRecords(try XCTUnwrap(writes.batches.first), equalTo: [M03DictionaryFixture().marker(), try M03DictionaryFixture().term("B", order: 0), try M03DictionaryFixture().term("A", order: 1)])
        writes.reset(failure: .omission, targetID: M03DictionaryFixture().marker().recordID)
        await m03AssertThrows({ try await store.bootstrap(localTerms: supplied, seedLocalTerms: true) }, matching: M03WriteCapture.Failure.omission.matches)
    }

    @MainActor
    func testSaveBatches401RecordsStopsAtSecondFailureAndRetriesSameIDs() async throws {
        let terms = (1...400).map { "term-\($0)" }
        try await m03AssertBatchedWrites { access in
            try await CloudKitDictationDictionaryStore(access: access).saveTerms(terms, replacing: nil)
        }
    }

    @MainActor
    func testEqualOrdersUseLexicalTieBreakBeforeMissingOrders() async throws {
        let fixture = M03DictionaryFixture()
        let fake = M03RecordAccessFake(pages: [
            [try fixture.term("0", order: nil)], [try fixture.term("B", order: 0)],
            [try fixture.term("A", order: 0), fixture.marker()]
        ])
        let actual = try await CloudKitDictationDictionaryStore(access: fake.access).fetchTerms()
        XCTAssertEqual(actual, ["A", "B", "0"])
    }

    @MainActor
    func testCanonicallyEquivalentTermsCollapseToFirstSpellingAndSaveWithoutTrapping() async throws {
        let composed = "caf\u{E9}", decomposed = "cafe\u{301}"
        let fixture = M03DictionaryFixture()
        let fake = M03RecordAccessFake(pages: [[try fixture.term(composed, order: 0), try fixture.term(decomposed, order: 1), fixture.marker()]])
        let fetchedTerms = try await CloudKitDictationDictionaryStore(access: fake.access).fetchTerms()
        let fetched = try XCTUnwrap(fetchedTerms)
        // Swift `==` equates the two forms, so compare scalars to prove the first spelling won.
        XCTAssertEqual(fetched.map { Array($0.unicodeScalars) }, [Array(composed.unicodeScalars)])
        let writes = M03WriteCapture()
        try await CloudKitDictationDictionaryStore(access: writes.access(M03RecordAccessFake(pages: [[]])))
            .saveTerms(fetched + [decomposed], replacing: [composed, decomposed])
        m03AssertRecords(try XCTUnwrap(writes.batches.first), equalTo: [fixture.marker()])
    }
}

// Passing dictionary controls run inside the red library regression, independently seeded per case.
@MainActor
func m03AssertDictionaryOrderedRoundTrips(file: StaticString = #filePath, line: UInt = #line) async throws {
    let fixture = M03DictionaryFixture()
    let cases: [(previous: [String], desired: [String], normalized: [String], live: [(String, Int)], deleted: [String])] = [
        (["A", "Z"], ["Z", "B"], ["Z", "B"], [("Z", 0), ("B", 1)], ["A"]),
        (["A", "Z", "B"], ["B", "A", "Z"], ["B", "A", "Z"], [("B", 0), ("A", 1), ("Z", 2)], []),
        (["A", "Z", "B"], ["A", "B"], ["A", "B"], [("B", 1)], ["Z"]),
        (["A", "Z"], [" A ", "Z", "A", " "], ["A", "Z"], [], [])
    ]
    for scenario in cases {
        let fake = M03RecordAccessFake(pages: [[]])
        let writes = M03WriteCapture()
        let store = CloudKitDictationDictionaryStore(access: writes.access(fake))
        let _: Void = try await store.saveTerms(scenario.previous, replacing: nil)
        writes.reset()
        let _: Void = try await store.saveTerms(scenario.desired, replacing: scenario.previous)
        let expected = [fixture.marker()] + (try scenario.live.map { try fixture.term($0.0, order: $0.1) }) + scenario.deleted.map { fixture.deleted($0) }
        m03AssertRecords(writes.batches.flatMap { $0 }, equalTo: expected, file: file, line: line)
        let records = Array(writes.server.values)
        let markerID = fixture.marker().recordID
        let readback = M03RecordAccessFake(pages: [
            records.filter { $0.recordID != markerID }, records.filter { $0.recordID == markerID }
        ])
        let actual = try await CloudKitDictationDictionaryStore(access: readback.access).fetchTerms()
        XCTAssertEqual(actual, scenario.normalized, "previous=\(scenario.previous), desired=\(scenario.desired)", file: file, line: line)
    }
}

private struct M03DictionaryFixture {
    func marker() -> CKRecord { CKRecord(recordType: "DictationDictionaryItemV1", recordID: CKRecord.ID(recordName: "dictionary-v1")) }
    func deleted(_ term: String) -> CKRecord {
        let record = CKRecord(recordType: "DictationDictionaryItemV1", recordID: id(for: term))
        record["tombstone"] = NSNumber(value: true)
        return record
    }
    func tombstone() -> CKRecord {
        let record = CKRecord(recordType: "DictationDictionaryItemV1", recordID: id(for: "deleted"))
        record["tombstone"] = NSNumber(value: true)
        record["payload"] = Data([0xff]) as CKRecordValue
        return record
    }
    func term(_ term: String, order: Int?) throws -> CKRecord {
        let record = CKRecord(recordType: "DictationDictionaryItemV1", recordID: id(for: term))
        record["payload"] = try JSONEncoder().encode(term) as CKRecordValue
        record["order"] = order.map { $0 as CKRecordValue }
        record["tombstone"] = NSNumber(value: false)
        return record
    }
    private func id(for term: String) -> CKRecord.ID {
        let digest = SHA256.hash(data: Data(term.utf8)).map { String(format: "%02x", $0) }.joined()
        return CKRecord.ID(recordName: "term:\(digest)")
    }
    func pages(marker includeMarker: Bool = true) throws -> [[CKRecord]] {
        [[tombstone()], [try term(" Z ", order: 1), try term("A", order: 0)],
         [try term("A", order: 2), try term("", order: 3)] + (includeMarker ? [marker()] : [])]
    }
}
#else
final class CloudKitDictationDictionaryStoreTests: XCTestCase {
    func testReadsEveryPageAndNormalizesTermsWithFinalMarker() { XCTFail("M03 adapter seam missing") }
    func testMissingMarkerReturnsNilAfterAllPagesAndTombstonesReturnEmpty() { XCTFail("M03 adapter seam missing") }
    func testLatePageAndRecordFailuresPropagateWithoutSeeding() { XCTFail("M03 adapter seam missing") }
    func testMalformedLivePayloadThrowsEvenWithoutMarker() { XCTFail("M03 adapter seam missing") }
    func testCancellationAfterSuccessfulFinalContinuationThrowsAndNeverSeeds() { XCTFail("M03 adapter seam missing") }
    func testEqualOrdersUseLexicalTieBreakBeforeMissingOrders() { XCTFail("M03 adapter seam missing") }
    func testCanonicallyEquivalentTermsCollapseToFirstSpellingAndSaveWithoutTrapping() { XCTFail("M03 adapter seam missing") }
}
#endif
