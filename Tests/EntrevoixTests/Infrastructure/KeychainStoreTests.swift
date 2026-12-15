import Foundation
import XCTest
import EntrevoixFFI
import EntrevoixKit
@testable import EntrevoixAppleKit
@testable import Entrevoix

final class KeychainStoreTests: XCTestCase {

    func testCodexSecretStoreKeepsTheCredentialsInTheirOwnKeychainItem() throws {
        let access = MemoryKeychainAccess()
        let store = CodexSecretStore(access: access)
        let id = codexCredentialsSecretId()
        let json = #"{"accessToken":"access-secret","refreshToken":"refresh-secret","expiresAt":1}"#

        XCTAssertEqual(try store.read(ids: [id]), [:])
        try store.save(secrets: [id: json])
        XCTAssertEqual(access.data(service: "com.d9beuD.Entrevoix", account: "codex-oauth"), Data(json.utf8))
        XCTAssertEqual(try store.read(ids: [id]), [id: json])
        XCTAssertEqual(try store.read(ids: [UUID().uuidString]), [:])

        try store.save(secrets: [:])
        XCTAssertNil(access.data(service: "com.d9beuD.Entrevoix", account: "codex-oauth"))
        XCTAssertTrue(access.upserts.allSatisfy { $0 == ("com.d9beuD.Entrevoix", "codex-oauth") })
        XCTAssertTrue(access.deletes.allSatisfy { $0 == ("com.d9beuD.Entrevoix", "codex-oauth") })
    }

    func testCodexSecretStoreReportsKeychainFailuresWithoutSecrets() {
        let access = MemoryKeychainAccess()
        let store = CodexSecretStore(access: access)
        let id = codexCredentialsSecretId()
        let expected = EntrevoixFFI.EntrevoixError.Failed(message: .codexConnectionFailed, logMessage: "Keychain error (-25293).")
        access.readError = CodexKeychainError.unexpectedStatus(-25293)
        access.upsertError = CodexKeychainError.unexpectedStatus(-25293)
        access.deleteError = CodexKeychainError.unexpectedStatus(-25293)

        XCTAssertThrowsError(try store.read(ids: [id])) { XCTAssertEqual($0 as? EntrevoixFFI.EntrevoixError, expected) }
        XCTAssertThrowsError(try store.save(secrets: [id: "refresh-secret"])) { XCTAssertEqual($0 as? EntrevoixFFI.EntrevoixError, expected) }
        access.deleteError = URLError(.unknown)
        XCTAssertThrowsError(try store.save(secrets: [:])) {
            XCTAssertEqual($0 as? EntrevoixFFI.EntrevoixError, .Failed(message: .codexConnectionFailed, logMessage: "Keychain error."))
        }
    }

    /// Acceptance: a Keychain item written by earlier releases reads as connected, and
    /// disconnecting deletes only that item.
    func testCodexAccountReadsTheSwiftWrittenItemAndDisconnectDeletesOnlyIt() async throws {
        let access = MemoryKeychainAccess()
        // Byte copy of entrevoix-core tests/fixtures/codex_credentials.json.
        let fixture = #"{"expiresAt":800000000.125,"refreshToken":"fake-refresh-token","accountID":"fake-account","computeResidency":"us","accessToken":"fake-access-token"}"#
        access.seed(Data(fixture.utf8), service: "com.d9beuD.Entrevoix", account: "codex-oauth")
        access.seed(Data(#"{"00000000-0000-0000-0000-000000000001":"api-key"}"#.utf8), service: "com.d9beuD.Entrevoix", account: "api-keys")
        let account = CodexAccount(store: CodexSecretStore(access: access), browser: UnusedCodexBrowser())

        let connected = try await account.isConnected()
        XCTAssertTrue(connected)
        XCTAssertTrue(access.upserts.isEmpty)
        try await account.disconnect()
        let disconnected = try await account.isConnected()
        XCTAssertFalse(disconnected)
        XCTAssertEqual(access.deletes.map(\.1), ["codex-oauth"])
        XCTAssertNotNil(access.data(service: "com.d9beuD.Entrevoix", account: "api-keys"))
    }

    private let service = "EntrevoixTests"

    func testSaveReadFilterUpdateAndDelete() throws {
        let access = MemoryKeychainAccess()
        let store = KeychainStore(service: service, legacyService: nil, access: access)
        let first = UUID()
        let second = UUID()

        try store.save([first: "first-key", second: ""])
        XCTAssertEqual(try store.read(profileIDs: [first, second]), [first: "first-key"])
        XCTAssertEqual(access.upserts.map(\.1), ["api-keys"])

        try store.save([first: "updated", second: "second-key"])
        XCTAssertEqual(try store.read(profileID: first), "updated")
        XCTAssertEqual(try store.read(profileIDs: [second]), [second: "second-key"])

        try store.save([:])
        XCTAssertEqual(access.deletes.map(\.1), ["api-keys"])
        XCTAssertEqual(try store.read(profileIDs: []), [:])
    }

    func testMalformedConsolidatedDataAndInvalidUUIDsAreIgnored() throws {
        let access = MemoryKeychainAccess()
        let store = KeychainStore(service: service, legacyService: nil, access: access)
        let requested = UUID()
        access.seed(Data("not-json".utf8), service: service, account: "api-keys")
        XCTAssertEqual(try store.read(profileIDs: [requested]), [:])

        let data = try JSONEncoder().encode([
            "invalid": "ignored",
            requested.uuidString: "kept"
        ])
        access.seed(data, service: service, account: "api-keys")
        XCTAssertEqual(try store.read(profileIDs: [requested]), [requested: "kept"])
    }

    func testLegacyItemsAreReadAndMigrated() throws {
        let access = MemoryKeychainAccess()
        let store = KeychainStore(service: service, legacyService: nil, access: access)
        let first = UUID()
        let second = UUID()
        access.seed(Data("legacy-key".utf8), service: service, account: first.uuidString)

        XCTAssertEqual(try store.read(profileIDs: [first, second]), [first: "legacy-key"])
        XCTAssertEqual(access.reads.first?.1, "api-keys")
        XCTAssertEqual(Set(access.reads.dropFirst().map(\.1)), Set([first.uuidString, second.uuidString]))
        let migratedData = try XCTUnwrap(access.data(service: service, account: "api-keys"))
        let migrated = try JSONDecoder().decode([String: String].self, from: migratedData)
        XCTAssertEqual(migrated, [first.uuidString: "legacy-key"])
    }

    func testHistoricalServiceIsCopiedToCurrentService() throws {
        let access = MemoryKeychainAccess()
        let legacyService = "LegacyServiceTests"
        let store = KeychainStore(service: service, legacyService: legacyService, access: access)
        let profileID = UUID()
        let data = try JSONEncoder().encode([profileID.uuidString: "legacy-key"])
        access.seed(data, service: legacyService, account: "api-keys")

        XCTAssertEqual(try store.read(profileIDs: [profileID]), [profileID: "legacy-key"])
        XCTAssertEqual(access.data(service: service, account: "api-keys"), data)
        XCTAssertEqual(access.data(service: legacyService, account: "api-keys"), data)
    }

    func testBackendErrorsPropagateWithoutSecrets() {
        let access = MemoryKeychainAccess()
        access.readError = KeychainStoreError.unexpectedStatus(-50)
        let store = KeychainStore(service: service, legacyService: nil, access: access)

        XCTAssertThrowsError(try store.read(profileIDs: [UUID()])) { error in
            XCTAssertEqual(error.localizedDescription, "Keychain error (-50).")
            XCTAssertFalse(error.localizedDescription.contains("secret"))
        }

        let writeAccess = MemoryKeychainAccess()
        writeAccess.upsertError = KeychainStoreError.unexpectedStatus(-25299)
        XCTAssertThrowsError(try KeychainStore(service: service, legacyService: nil, access: writeAccess).save([UUID(): "key"]))

        let deleteAccess = MemoryKeychainAccess()
        deleteAccess.deleteError = KeychainStoreError.unexpectedStatus(-25300)
        XCTAssertThrowsError(try KeychainStore(service: service, legacyService: nil, access: deleteAccess).save([:]))
    }
}

private final class UnusedCodexBrowser: CodexAuthorizationBrowser {
    func authorize(authorizationUrl: String, expectedState: String) async throws -> String {
        throw CodexAuthorizationFailure.Unexpected
    }
}
