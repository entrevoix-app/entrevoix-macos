import XCTest
@testable import Entrevoix

final class DictationDictionaryCloudSyncTests: XCTestCase {
    @MainActor func testM06R1() async throws { try await WorkerScenarios.r1(.dictionary) }
    @MainActor func testM06R2() async throws { try await WorkerScenarios.r2(.dictionary) }
    @MainActor func testM06R3() async throws { try await WorkerScenarios.r3(.dictionary) }
    @MainActor func testM06R4() async throws { try await WorkerScenarios.r4(.dictionary) }
    @MainActor func testA1() async throws { try await WorkerScenarios.a1(.dictionary) }
    @MainActor func testA3() async throws { try await WorkerScenarios.a3(.dictionary) }
    @MainActor func testA4() async throws { try await WorkerScenarios.a4(.dictionary) }
    @MainActor func testFailuresRetainIntentAndEveryRetryReadsFreshRemoteWithSafeDiagnostic() async throws {
        try await WorkerScenarios.a5(.dictionary) { f, retry in
            switch retry {
            case "startup": f.start(["2"])
            case "refresh": f.refresh()
            case "edit": f.publish((f.callbacks.last ?? ["2"]) + ["3"])
            default: XCTFail("Unexpected retry fixture")
            }
        }
    }
    @MainActor func testA6() async throws { try await WorkerScenarios.a6(.dictionary) }
    @MainActor func testA7() async throws { try await WorkerScenarios.a7(.dictionary) }
    @MainActor func testA8() async throws { try await WorkerScenarios.a8(.dictionary) }
    @MainActor func testA9() async throws {
        let f = try WorkerFixture(.dictionary, confirmed: ["old", "keep"], remote: ["old", "remote", "keep"])
        defer { f.cleanUp() }
        let gate = WorkerGate()
        f.store.saveGate = gate
        f.publish([" new ", "keep", "new"])
        await workerDrain()
        XCTAssertTrue(gate.entered)
        XCTAssertEqual(f.upserts, ["new"])
        XCTAssertEqual(f.deletes, ["old"])
        XCTAssertTrue(f.pending)
        XCTAssertEqual(f.store.saves, [["remote", "new", "keep"]])
        XCTAssertEqual(f.store.replacements, [["old", "remote", "keep"]])
        gate.release()
        await workerDrain()
        XCTAssertFalse(f.pending)
        XCTAssertEqual(f.desired, ["remote", "new", "keep"])
    }
    @MainActor func testF1Dictionary() async throws { try await WorkerScenarios.f1(.dictionary) }

    @MainActor
    func testAppliesTheRemoteTermsWhenTheyExist() async {
        let remoteTerms = ["Symfony", "CapRover"]
        let store = DictationDictionaryCloudStoreSpy(remoteTerms: remoteTerms)
        let sync = DictationDictionaryCloudSync(store: store)
        let expectation = expectation(description: "remote dictionary")
        sync.onRemoteTerms = { terms in
            XCTAssertEqual(terms, remoteTerms + ["Local"])
            expectation.fulfill()
        }

        sync.start(with: ["Local"], seedLocalTerms: true)

        await fulfillment(of: [expectation], timeout: 1)
        XCTAssertEqual(store.savedTerms, [remoteTerms + ["Local"]])
        XCTAssertEqual(store.replacedTerms, [remoteTerms])
    }

    @MainActor
    func testSeedsOnlyANonemptyLocalDictionary() async {
        let store = DictationDictionaryCloudStoreSpy(remoteTerms: nil)
        let sync = DictationDictionaryCloudSync(store: store)

        sync.start(with: ["  Symfony  ", "Symfony", "CapRover"], seedLocalTerms: true)

        await waitUntil { store.savedTerms == [["Symfony", "CapRover"]] }
    }

    @MainActor
    func testPublishesTermUpdatesAndTombstonesAgainstTheLastRemoteTerms() async {
        let store = DictationDictionaryCloudStoreSpy(remoteTerms: ["Symfony", "CapRover"])
        let sync = DictationDictionaryCloudSync(store: store)
        sync.start(with: [], seedLocalTerms: false)
        await waitUntil { store.didBootstrap }

        sync.publish(["Symfony Framework", "CapRover"])

        await waitUntil { store.savedTerms == [["Symfony Framework", "CapRover"]] }
        XCTAssertEqual(store.replacedTerms, [["Symfony", "CapRover"]])
    }

    @MainActor
    func testRefreshAppliesRemoteTermsWithoutRepublishingThem() async {
        let store = DictationDictionaryCloudStoreSpy(remoteTerms: ["Remote"])
        let sync = DictationDictionaryCloudSync(store: store)
        let expectation = expectation(description: "refreshed dictionary")
        sync.onRemoteTerms = { terms in
            guard terms == ["Remote"] else { return }
            expectation.fulfill()
        }

        sync.refresh()

        await fulfillment(of: [expectation], timeout: 1)
        XCTAssertTrue(store.savedTerms.isEmpty)
    }

    @MainActor
    private func waitUntil(timeout: TimeInterval = 1, condition: @escaping @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() && Date() < deadline { await Task.yield() }
        XCTAssertTrue(condition())
    }
}

@MainActor
final class DictationDictionaryCloudStoreSpy: DictationDictionaryCloudStoring {
    let remoteTerms: [String]?
    private(set) var savedTerms: [[String]] = []
    private(set) var replacedTerms: [[String]?] = []
    private(set) var didBootstrap = false

    init(remoteTerms: [String]?) { self.remoteTerms = remoteTerms }

    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String] {
        didBootstrap = true
        if remoteTerms == nil, seedLocalTerms { savedTerms.append(localTerms) }
        return remoteTerms ?? localTerms
    }

    func fetchTerms() async throws -> [String]? { remoteTerms }

    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws {
        savedTerms.append(terms)
        replacedTerms.append(previousTerms)
    }

    func ensureSubscription(id _: String) async throws {}
}
