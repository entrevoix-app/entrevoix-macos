import Observation
import Synchronization
import XCTest
@testable import Entrevoix

final class AppLogStoreTests: XCTestCase {
    @MainActor
    func testBoundaryCountsRetainNewestEntriesAndAppendTimeIdentity() throws {
        for count in [0, 999, 1_000, 1_001] {
            let store = AppLogStore()
            var snapshots: [AppLogEntry] = []
            for index in 0..<count {
                store.log("entry-\(index)")
                snapshots.append(try XCTUnwrap(store.entries.last))
            }

            let expectedMessages = (max(0, count - 1_000)..<count).map { "entry-\($0)" }
            XCTAssertEqual(store.entries.count, min(count, 1_000), "append count: \(count)")
            XCTAssertTrue(store.entries.map(\.message) == expectedMessages,
                          "Newest messages must remain in exact chronological order at append count \(count)")
            XCTAssertTrue(store.entries == Array(snapshots.suffix(1_000)),
                          "Retained UUIDs, dates, and messages must equal append-time snapshots at append count \(count)")
        }
    }

    @MainActor
    func testTenThousandAppendsRetainNewestThousandThenClearAndReuse() throws {
        let store = AppLogStore()
        var snapshots: [AppLogEntry] = []
        for index in 0..<10_000 {
            store.log("entry-\(index)")
            snapshots.append(try XCTUnwrap(store.entries.last))
        }

        XCTAssertEqual(store.entries.count, 1_000)
        XCTAssertTrue(store.entries.map(\.message) == (9_000..<10_000).map { "entry-\($0)" },
                      "Stress history must contain exactly entry-9000 through entry-9999 in order")
        XCTAssertTrue(store.entries == Array(snapshots.suffix(1_000)),
                      "Stress eviction must preserve full append-time entries, including UUIDs and dates")
        let retainedIDs = Set(store.entries.map(\.id))
        XCTAssertEqual(retainedIDs.count, 1_000)

        store.clear()
        XCTAssertTrue(store.entries == [])
        store.clear()
        XCTAssertTrue(store.entries == [])
        store.log("reused")
        XCTAssertEqual(store.entries.count, 1)
        let reused = try XCTUnwrap(store.entries.first)
        XCTAssertEqual(reused.message, "reused")
        XCTAssertFalse(retainedIDs.contains(reused.id))
    }

    @MainActor
    func testReplacementAtCapacityAndClearEachNotifyObservationOnce() throws {
        let store = AppLogStore()
        for index in 0..<1_000 {
            store.log("entry-\(index)")
        }
        let previousEntries = store.entries
        let oldest = try XCTUnwrap(previousEntries.first)
        let replacementChanges = Mutex(0)
        withObservationTracking { _ = store.entries } onChange: {
            replacementChanges.withLock { $0 += 1 }
        }

        store.log("replacement")
        let replacement = try XCTUnwrap(store.entries.last)
        XCTAssertEqual(store.entries.count, 1_000)
        XCTAssertEqual(replacement.message, "replacement")
        XCTAssertFalse(store.entries.contains { $0.id == oldest.id })
        XCTAssertTrue(store.entries == Array(previousEntries.dropFirst()) + [replacement],
                      "Observed eviction must preserve retained UUIDs, dates, and messages")
        XCTAssertEqual(replacementChanges.withLock { $0 }, 1)

        let clearChanges = Mutex(0)
        withObservationTracking { _ = store.entries } onChange: {
            clearChanges.withLock { $0 += 1 }
        }
        store.clear()
        XCTAssertTrue(store.entries == [])
        XCTAssertEqual(clearChanges.withLock { $0 }, 1)
    }
}
