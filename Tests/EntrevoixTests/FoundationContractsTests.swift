import Foundation
import XCTest
import EntrevoixCore
@testable import Entrevoix

final class FoundationContractsTests: XCTestCase {
    @MainActor
    func testFoundationContractsCompileAndCompleteWithFakeDependencies() async throws {
        let cleanup: any CleanupLibraryCloudStoring = FoundationCleanupCloudFake()
        let dictionary: any DictationDictionaryCloudStoring = FoundationDictionaryCloudFake()
        let _: (CleanupLibrary, Bool) async throws -> CleanupLibrary = cleanup.bootstrap
        let _: () async throws -> CleanupLibrary? = cleanup.fetchLibrary
        let _: (CleanupLibrary, CleanupLibrary?) async throws -> Void = cleanup.saveLibrary
        let _: (String) async throws -> Void = cleanup.ensureSubscription
        let _: ([String], Bool) async throws -> [String] = dictionary.bootstrap
        let _: () async throws -> [String]? = dictionary.fetchTerms
        let _: ([String], [String]?) async throws -> Void = dictionary.saveTerms
        let _: (String) async throws -> Void = dictionary.ensureSubscription

        let library = CleanupLibrary(prompts: [], workflows: [])
        _ = try await cleanup.bootstrap(localLibrary: library, seedLocalLibrary: false)
        _ = try await cleanup.fetchLibrary()
        try await cleanup.saveLibrary(library, replacing: nil)
        try await cleanup.ensureSubscription(id: "foundation-contracts")
        _ = try await dictionary.bootstrap(localTerms: [], seedLocalTerms: false)
        _ = try await dictionary.fetchTerms()
        try await dictionary.saveTerms([], replacing: nil)
        try await dictionary.ensureSubscription(id: "foundation-contracts")

        let dictation = DictationCoordinator(dependencies: DictationDependencies(
            audioRecorder: AppRecorderSpy(),
            microphonePermission: PermissionSpy(),
            textDelivery: AppDeliverySpy(),
            transcriber: AppTranscriberSpy(),
            cleaner: AppCleanerStub(),
            logger: FoundationLoggerFake()
        ))
        let connection = ConnectionTestCoordinator(
            audioRecorder: AppRecorderSpy(),
            microphonePermission: PermissionSpy(),
            transcriber: AppTranscriberSpy(),
            logger: FoundationLoggerFake()
        )
        let _: () -> Void = dictation.stopRecording
        let _: (DictationRequest) -> Void = dictation.stopRecording(request:)
        let _: () -> Void = connection.finish
        let _: (TranscriptionRequest) -> Void = connection.finish(request:)
        dictation.stopRecording()
        connection.finish()

        let preferences = PreferencesStore(
            preferencesStore: FoundationPreferencesFake(),
            keychain: SecretStoreSpy(),
            initialPreferences: AppPreferences()
        )
        let _: AppPreferences = preferences.preferences
        let _: [UUID: String] = preferences.providerSecrets
        let _: PreferencesPersistenceError? = preferences.persistenceError
        let _: PreferencesPersistencePolicy = .immediate
        let _: PreferencesPersistencePolicy = .debounced
        let _: PreferencesPersistenceError = .keychainReadFailed
        let _: PreferencesPersistenceError = .keychainSaveFailed
        let _: (AppPreferences, PreferencesPersistencePolicy) -> Void = preferences.update
        let _: (ProviderIdentifier?) -> String = preferences.apiKey(for:)
        let _: (String, ProviderIdentifier?, PreferencesPersistencePolicy) -> Void = preferences.setAPIKey
        let _: (UUID) -> Bool = preferences.removeProviderSecret
        let _: () -> Void = preferences.flushPendingWrites
        let _: () -> Void = preferences.savePreferencesImmediately
        let _: () -> Void = preferences.saveSecretsImmediately
        preferences.update(AppPreferences())
        preferences.update(AppPreferences(), to: .immediate)
        _ = preferences.apiKey(for: nil)
        preferences.setAPIKey("", for: nil)
        preferences.setAPIKey("", for: nil, to: .immediate)
        _ = preferences.removeProviderSecret(UUID())
        preferences.flushPendingWrites()
        preferences.savePreferencesImmediately()
        preferences.saveSecretsImmediately()

        // Compile every feature signature without constructing AppStore or invoking actions.
        let _: @MainActor (AppStore) -> Void = referenceFeatureAccess
    }
}

@MainActor
private func referenceFeatureAccess(_ app: AppStore) {
    let dictation: DictationStore = app.dictationSession
    let connection: ConnectionTestStore = app.connectionTestStore
    let _: ProviderStore = app.providerStore
    let _: PromptLibraryStore = app.promptLibrary
    let _: PreferencesStore = app.preferencesModel
    let _: DictationState = dictation.state
    let _: TriggerMode = dictation.mode
    let _: URL? = dictation.lastAudioURL
    let _: String? = dictation.lastTranscript
    let _: (TriggerMode) -> Void = dictation.setMode
    let _: () -> Void = dictation.handleKeyDown
    let _: () -> Void = dictation.handleKeyUp
    let _: () -> Void = dictation.handleEscape
    let _: () -> Void = dictation.startRecording
    let _: () -> Void = dictation.stopRecording
    let _: () -> Void = dictation.cancelRecording
    let _: () -> Void = dictation.deleteLastCapture
    let _: () -> Void = dictation.copyTranscript
    let _: () -> Void = dictation.deliverTranscript
    let _: ConnectionTestState = connection.state
    let _: () -> Void = connection.start
    let _: () -> Void = connection.finish
    let _: () -> Void = connection.cancel
    let _: () -> Void = connection.copyTestText
    let _: () -> Void = connection.pasteTestText
}

@MainActor
private final class FoundationCleanupCloudFake: CleanupLibraryCloudStoring {
    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary {
        localLibrary
    }

    func fetchLibrary() async throws -> CleanupLibrary? { nil }
    func saveLibrary(_ library: CleanupLibrary, replacing previousLibrary: CleanupLibrary?) async throws {}
    func ensureSubscription(id: String) async throws {}
}

@MainActor
private final class FoundationDictionaryCloudFake: DictationDictionaryCloudStoring {
    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String] {
        localTerms
    }

    func fetchTerms() async throws -> [String]? { nil }
    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws {}
    func ensureSubscription(id: String) async throws {}
}

private final class FoundationPreferencesFake: PreferencesStoring {
    func load() -> PreferencesLoadResult { .loaded(AppPreferences()) }
    func save(_ preferences: AppPreferences) {}
    func reset() {}
}

@MainActor
private final class FoundationLoggerFake: LogWriting {
    func log(_ message: String) {}
}
