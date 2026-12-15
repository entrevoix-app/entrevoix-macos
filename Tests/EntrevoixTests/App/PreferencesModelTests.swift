import Foundation
import XCTest
@testable import Entrevoix
import EntrevoixKit

final class PreferencesStoreTests: XCTestCase {
    @MainActor
    func testRepeatedReadFailuresPreserveUneditedSecrets() {
        let fixture = SecretReadFailureFixture()
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: fixture.preferences)

        model.flushPendingWrites()
        model.flushPendingWrites()

        XCTAssertEqual(keychain.reads.count, 3)
        XCTAssertTrue(keychain.successfulReads.isEmpty)
        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertEqual(model.persistenceError, .keychainReadFailed)

        keychain.readFails = false
        model.flushPendingWrites()

        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.saves.last == fixture.backend)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.aID)) == fixture.a)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.bID)) == fixture.b)
        XCTAssertNil(model.persistenceError)
    }

    @MainActor
    func testPendingThirdProviderSecretSurvivesRepeatedReadFailures() {
        let fixture = SecretReadFailureFixture()
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: fixture.preferences)

        model.setAPIKey(fixture.c, for: .remote(fixture.cID), to: .debounced)
        model.flushPendingWrites()
        model.flushPendingWrites()

        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.cID)) == fixture.c)
        XCTAssertEqual(model.persistenceError, .keychainReadFailed)

        keychain.readFails = false
        model.flushPendingWrites()

        let expected = [fixture.aID: fixture.a, fixture.bID: fixture.b, fixture.cID: fixture.c]
        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.saves.last == expected)
        XCTAssertTrue(keychain.backend == expected)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.cID)) == fixture.c)
        XCTAssertNil(model.persistenceError)
    }

    @MainActor
    func testPendingThirdProviderSecretSurvivesReadRecoveryAndSaveFailure() {
        let fixture = SecretReadFailureFixture()
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: fixture.preferences)
        model.setAPIKey(fixture.c, for: .remote(fixture.cID), to: .debounced)
        model.flushPendingWrites()
        model.flushPendingWrites()

        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.cID)) == fixture.c)
        XCTAssertEqual(model.persistenceError, .keychainReadFailed)

        keychain.readFails = false
        keychain.saveFails = true
        model.flushPendingWrites()

        let expected = [fixture.aID: fixture.a, fixture.bID: fixture.b, fixture.cID: fixture.c]
        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.saves.last == expected)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.cID)) == fixture.c)
        XCTAssertEqual(model.persistenceError, .keychainSaveFailed)

        keychain.saveFails = false
        model.flushPendingWrites()

        XCTAssertEqual(keychain.saves.count, 2)
        XCTAssertTrue(keychain.saves.allSatisfy { $0 == expected })
        XCTAssertTrue(keychain.backend == expected)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.cID)) == fixture.c)
        XCTAssertNil(model.persistenceError)
    }

    @MainActor
    func testPendingEmptySecretRequiresCompleteReadBeforeImmediateSave() {
        let fixture = SecretReadFailureFixture()
        let migrationSourceID = UUID()
        let preferences = fixture.preferences
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: preferences, secretMigrationCopies: [fixture.bID: migrationSourceID])
        model.setAPIKey("", for: .remote(fixture.aID), to: .debounced)

        model.saveSecretsImmediately()

        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertEqual(model.persistenceError, .keychainReadFailed)

        keychain.readFails = false
        model.saveSecretsImmediately()

        let expected = [fixture.aID: "", fixture.bID: fixture.b]
        XCTAssertEqual(keychain.successfulReads.count, 1)
        XCTAssertEqual(Set(keychain.successfulReads.last ?? []), Set([fixture.aID, fixture.bID, fixture.cID, migrationSourceID]))
        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.successfulReadsAtSave == [1])
        XCTAssertTrue(keychain.saves.last == expected)
        XCTAssertTrue(keychain.backend == expected)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.aID)).isEmpty)
        XCTAssertNil(model.persistenceError)
    }

    @MainActor
    func testDebouncedPreferenceWritesRemainIndependentOfSecretReadAndSaveFailures() {
        for readFails in [true, false] {
            let fixture = SecretReadFailureFixture()
            let store = PreferencesStoreSpy()
            let keychain = ReadFailingSecretStore(backend: fixture.backend)
            keychain.readFails = readFails
            keychain.saveFails = !readFails
            let model = PreferencesStore(preferencesStore: store, keychain: keychain, initialPreferences: fixture.preferences)
            var updated = fixture.preferences
            updated.schemaVersion = AppPreferences.currentSchemaVersion - 1
            updated.playFeedbackSounds.toggle()

            model.update(updated, to: .debounced)

            XCTAssertTrue(store.saved.isEmpty)
            XCTAssertTrue(keychain.saves.isEmpty)
            model.flushPendingWrites()

            var expected = updated
            expected.schemaVersion = AppPreferences.currentSchemaVersion
            XCTAssertEqual(store.saved, [expected])
            XCTAssertTrue(keychain.backend == fixture.backend)
            if readFails {
                XCTAssertTrue(keychain.saves.isEmpty)
                XCTAssertEqual(model.persistenceError, .keychainReadFailed)
            } else {
                XCTAssertEqual(keychain.saves.count, 1)
                XCTAssertTrue(keychain.saves.last == fixture.backend)
                XCTAssertEqual(model.persistenceError, .keychainSaveFailed)
            }
        }
    }

    @MainActor
    func testFailedSecretReadPreventsFlushFromReplacingBackend() {
        let fixture = SecretReadFailureFixture()
        let store = PreferencesStoreSpy()
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: store, keychain: keychain, initialPreferences: fixture.preferences)

        model.flushPendingWrites()

        XCTAssertEqual(model.persistenceError, .keychainReadFailed)
        XCTAssertEqual(store.saved.count, 1)
        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)
    }

    @MainActor
    func testPendingSecretEditSurvivesFailedReadAndMergesOnRetry() {
        let fixture = SecretReadFailureFixture()
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: fixture.preferences)

        model.setAPIKey(fixture.c, for: .remote(fixture.aID), to: .debounced)
        model.flushPendingWrites()

        XCTAssertTrue(model.apiKey(for: .remote(fixture.aID)) == fixture.c)
        XCTAssertEqual(model.persistenceError, .keychainReadFailed)
        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)

        keychain.readFails = false
        model.flushPendingWrites()

        let expected = [fixture.aID: fixture.c, fixture.bID: fixture.b]
        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.saves.last == expected)
        XCTAssertTrue(keychain.backend == expected)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.bID)) == fixture.b)
        XCTAssertNil(model.persistenceError)
    }

    @MainActor
    func testPendingEmptySecretWinsRetryAndReadsCatalogueAndMigrationSources() {
        let fixture = SecretReadFailureFixture()
        let migrationSourceID = UUID()
        let preferences = fixture.preferences
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: preferences, secretMigrationCopies: [fixture.bID: migrationSourceID])

        model.setAPIKey("", for: .remote(fixture.aID), to: .debounced)
        keychain.readFails = false
        model.saveSecretsImmediately()

        let expected = [fixture.aID: "", fixture.bID: fixture.b]
        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.saves.last == expected)
        XCTAssertTrue(keychain.backend == expected)
        XCTAssertTrue(model.apiKey(for: .remote(fixture.aID)).isEmpty)
        XCTAssertNil(model.persistenceError)
        XCTAssertEqual(keychain.reads.count, 2)
        XCTAssertEqual(Set(keychain.successfulReads.last ?? []), Set([fixture.aID, fixture.bID, fixture.cID, migrationSourceID]))
    }

    @MainActor
    func testImmediatePreferenceWritesRemainIndependentOfFailedSecretRead() {
        let fixture = SecretReadFailureFixture()
        let store = PreferencesStoreSpy()
        let keychain = ReadFailingSecretStore(backend: fixture.backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: store, keychain: keychain, initialPreferences: fixture.preferences)
        var updated = fixture.preferences
        updated.schemaVersion = AppPreferences.currentSchemaVersion - 1
        updated.playFeedbackSounds.toggle()

        model.update(updated, to: .immediate)
        model.savePreferencesImmediately()

        var expected = updated
        expected.schemaVersion = AppPreferences.currentSchemaVersion
        XCTAssertEqual(store.saved, [expected, expected])
        XCTAssertTrue(keychain.saves.isEmpty)
        XCTAssertTrue(keychain.backend == fixture.backend)
        XCTAssertEqual(model.persistenceError, .keychainReadFailed)
    }

    @MainActor
    func testProviderSecretRemovalRequiresSuccessfulReadAndConfirmedSave() {
        let fixture = SecretReadFailureFixture()
        let unreadKeychain = ReadFailingSecretStore(backend: fixture.backend)
        unreadKeychain.readFails = true
        let unreadModel = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: unreadKeychain, initialPreferences: fixture.preferences)

        XCTAssertFalse(unreadModel.removeProviderSecret(fixture.aID))
        XCTAssertTrue(unreadKeychain.saves.isEmpty)
        XCTAssertTrue(unreadKeychain.backend == fixture.backend)
        XCTAssertEqual(unreadModel.preferences.providerCatalog, fixture.preferences.providerCatalog)
        XCTAssertEqual(unreadModel.persistenceError, .keychainReadFailed)

        let loadedKeychain = ReadFailingSecretStore(backend: fixture.backend)
        let loadedModel = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: loadedKeychain, initialPreferences: fixture.preferences)
        loadedKeychain.saveFails = true

        XCTAssertFalse(loadedModel.removeProviderSecret(fixture.aID))
        XCTAssertTrue(loadedModel.providerSecrets == fixture.backend)
        XCTAssertTrue(loadedKeychain.backend == fixture.backend)
        XCTAssertEqual(loadedModel.preferences.providerCatalog, fixture.preferences.providerCatalog)
        XCTAssertEqual(loadedModel.persistenceError, .keychainSaveFailed)
    }

    @MainActor
    func testSecretRetryAppliesLegacyUUIDMigrationCopies() throws {
        // The core's legacy_schema8_collision.json fixture: STT and cleanup share one id.
        let data = Data(#"{"schemaVersion":8,"stt":{"id":"00000000-0000-0000-0000-000000000082","name":"STT","baseURL":"https://example.com","path":"audio/transcriptions","model":"stt","authentication":"bearer","customHeaderName":"Authorization","timeout":20},"cleanupProvider":{"id":"00000000-0000-0000-0000-000000000082","name":"TTT","baseURL":"https://example.com","path":"responses","model":"ttt","authentication":"bearer","customHeaderName":"Authorization","timeout":20}}"#.utf8)
        let fixture = SecretReadFailureFixture()
        let aID = try XCTUnwrap(UUID(uuidString: "00000000-0000-0000-0000-000000000082"))
        let stored = StoredPreferences(decoding: data)
        guard case .loaded(let preferences) = stored.result else { return XCTFail("Legacy payload did not load") }
        let bID = try XCTUnwrap(preferences.selectedTTTProviderID?.remoteID)
        XCTAssertNotEqual(bID, aID)
        XCTAssertEqual(stored.secretMigrationCopies, [bID: aID])
        let backend = [aID: fixture.a]
        let keychain = ReadFailingSecretStore(backend: backend)
        keychain.readFails = true
        let model = PreferencesStore(preferencesStore: PreferencesStoreSpy(), keychain: keychain, initialPreferences: preferences, secretMigrationCopies: stored.secretMigrationCopies)

        keychain.readFails = false
        model.saveSecretsImmediately()

        let expected = [aID: fixture.a, bID: fixture.a]
        XCTAssertEqual(keychain.saves.count, 1)
        XCTAssertTrue(keychain.saves.last == expected)
        XCTAssertTrue(keychain.backend == expected)
        XCTAssertTrue(model.apiKey(for: .remote(bID)) == fixture.a)
        XCTAssertNil(model.persistenceError)
    }

    @MainActor
    func testPreferencesAndSecretsHaveIndependentPersistence() {
        let store = PreferencesStoreSpy()
        let keychain = SecretStoreSpy()
        let model = PreferencesStore(
            preferencesStore: store,
            keychain: keychain,
            initialPreferences: configuredPreferences()
        )

        var updated = model.preferences
        updated.playFeedbackSounds.toggle()
        model.update(updated, to: .immediate)

        XCTAssertEqual(store.saved.count, 1)
        XCTAssertTrue(keychain.saves.isEmpty)

        model.updateSTTAPIKey("secret", to: .debounced)
        XCTAssertTrue(keychain.saves.isEmpty)
        model.flushPendingWrites()

        XCTAssertTrue(keychain.saves.last?.values.contains("secret") == true)
        XCTAssertEqual(store.saved.last?.cleanupPromptMode, .localizedDefault)
    }

    @MainActor
    func testDebouncedWritesCanBeFlushedAndSuperseded() {
        let store = PreferencesStoreSpy()
        let keychain = SecretStoreSpy()
        let model = PreferencesStore(
            preferencesStore: store,
            keychain: keychain,
            initialPreferences: configuredPreferences()
        )

        var first = model.preferences
        first.playFeedbackSounds = false
        model.update(first)
        var second = first
        second.launchAtLogin = true
        model.update(second)

        XCTAssertTrue(store.saved.isEmpty)
        model.flushPendingWrites()

        XCTAssertEqual(store.saved.count, 1)
        XCTAssertEqual(store.saved.first?.launchAtLogin, true)
        XCTAssertEqual(store.saved.first?.playFeedbackSounds, false)
    }

    @MainActor
    func testKeychainFailureIsGenericAndDoesNotExposeSecret() {
        let store = PreferencesStoreSpy()
        let keychain = SecretStoreSpy()
        keychain.saveError = AppStubError.failure
        let model = PreferencesStore(
            preferencesStore: store,
            keychain: keychain,
            initialPreferences: configuredPreferences()
        )

        model.updateSTTAPIKey("super-secret", to: .immediate)

        XCTAssertEqual(model.persistenceError, .keychainSaveFailed)
        XCTAssertFalse(String(describing: model.persistenceError).contains("super-secret"))
    }

    func testFreshPreferencesEnableAudioProcessingAndPreserveExistingAudioChoices() throws {
        let fresh = AppPreferences()
        XCTAssertTrue(fresh.trimLeadingAndTrailingSilence)
        XCTAssertTrue(fresh.reduceLongInternalPauses)

        let existing = AppPreferences(
            schemaVersion: AppPreferences.currentSchemaVersion,
            trimLeadingAndTrailingSilence: false,
            reduceLongInternalPauses: false
        )
        let restored = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(existing))

        XCTAssertEqual(restored.schemaVersion, existing.schemaVersion)
        XCTAssertFalse(restored.trimLeadingAndTrailingSilence)
        XCTAssertFalse(restored.reduceLongInternalPauses)
    }

    func testFreshPreferencesUseAutomaticInsertionAndPreserveExistingDeliveryChoice() throws {
        XCTAssertEqual(AppPreferences().outputMode, .paste)

        let existing = AppPreferences(
            schemaVersion: AppPreferences.currentSchemaVersion,
            outputMode: .clipboard
        )
        let restored = try JSONDecoder().decode(AppPreferences.self, from: JSONEncoder().encode(existing))

        XCTAssertEqual(restored.schemaVersion, existing.schemaVersion)
        XCTAssertEqual(restored.outputMode, .clipboard)
    }
}

private func configuredPreferences() -> AppPreferences {
    let configuration = ProviderConfiguration.openAITranscription
    let profile = RemoteProviderProfile(id: configuration.id, kind: .openAICompatible, name: configuration.name, baseURL: configuration.baseURL, authentication: configuration.authentication, customHeaderName: configuration.customHeaderName, timeout: configuration.timeout, stt: STTCapability(path: configuration.path, model: configuration.model))
    return AppPreferences(providerCatalog: [.remote(profile)], selectedSTTProviderID: .remote(profile.id))
}

private struct SecretReadFailureFixture {
    let aID = UUID()
    let bID = UUID()
    let cID = UUID()
    let a = "synthetic-a"
    let b = "synthetic-b"
    let c = "synthetic-c"

    var backend: [UUID: String] { [aID: a, bID: b] }

    var preferences: AppPreferences {
        let configuration = ProviderConfiguration.openAITranscription
        let profiles = [aID, bID, cID].map { id in
            ProviderCatalogEntry.remote(RemoteProviderProfile(id: id, kind: .openAICompatible, name: configuration.name, baseURL: configuration.baseURL, authentication: configuration.authentication, customHeaderName: configuration.customHeaderName, timeout: configuration.timeout, stt: STTCapability(path: configuration.path, model: configuration.model)))
        }
        return AppPreferences(providerCatalog: profiles, selectedSTTProviderID: .remote(aID))
    }
}

private final class ReadFailingSecretStore: SecretStoring {
    private enum Failure: Error { case read, save }

    var readFails = false
    var saveFails = false
    private(set) var backend: [UUID: String]
    private(set) var reads: [[UUID]] = []
    private(set) var successfulReads: [[UUID]] = []
    private(set) var saves: [[UUID: String]] = []
    private(set) var successfulReadsAtSave: [Int] = []

    init(backend: [UUID: String]) {
        self.backend = backend
    }

    func read(profileIDs: [UUID]) throws -> [UUID: String] {
        reads.append(profileIDs)
        if readFails { throw Failure.read }
        successfulReads.append(profileIDs)
        return backend.filter { profileIDs.contains($0.key) }
    }

    func save(_ secrets: [UUID: String]) throws {
        successfulReadsAtSave.append(successfulReads.count)
        saves.append(secrets)
        if saveFails { throw Failure.save }
        backend = secrets
    }
}
