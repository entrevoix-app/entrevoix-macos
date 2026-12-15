import Foundation
import EntrevoixAppleKit
import class EntrevoixFFI.CodexAccount
import EntrevoixKit

@MainActor
enum CompositionRoot {
    enum LaunchState {
        case ready(AppEnvironment, recoveredPreferences: Bool)
        case incompatible(
            schemaVersion: Int,
            preferencesStore: any PreferencesStoring,
            updater: any ApplicationUpdating
        )
    }

    static func makeLaunchState() -> LaunchState {
        LegacyMurmureMigration.run()
        let updater = SparkleUpdateService()
        let preferencesStore = UserDefaultsPreferencesStore()
        var loadedPreferences: AppPreferences
        let recovered: Bool
        let initialPreferencesAreFresh: Bool

        switch preferencesStore.load() {
        case .loaded(let preferences):
            loadedPreferences = preferences
            recovered = false
            initialPreferencesAreFresh = preferencesStore.didLoadFreshPreferences
        case .recovered(let preferences):
            loadedPreferences = preferences
            recovered = true
            initialPreferencesAreFresh = false
        case .incompatible(let schemaVersion):
            return .incompatible(
                schemaVersion: schemaVersion,
                preferencesStore: preferencesStore,
                updater: updater
            )
        }

        var migrationFailed = false
        let migratedPreferences = PreferencesMigrator.migrate(
            loadedPreferences,
            localizedDefaultPrompt: EntrevoixLocalization.defaultCleanupPrompt(
                locale: EntrevoixLocalization.locale(for: loadedPreferences.interfaceLanguage)
            ),
            onFailure: { migrationFailed = true }
        )
        if migratedPreferences != loadedPreferences {
            preferencesStore.save(migratedPreferences)
            loadedPreferences = migratedPreferences
        }

        let environment = makeEnvironment(
            preferencesStore: preferencesStore,
            initialPreferences: loadedPreferences,
            updater: updater,
            initialPreferencesAreFresh: initialPreferencesAreFresh,
            secretMigrationCopies: preferencesStore.secretMigrationCopies
        )
        if migrationFailed {
            // Fixed text only: the preferences hold prompts.
            environment.appStore.logStore.log("Error: preferences could not be migrated; using them unchanged.")
        }
        return .ready(environment, recoveredPreferences: recovered)
    }

    static func makeEnvironment(
        preferencesStore: any PreferencesStoring,
        initialPreferences: AppPreferences,
        updater: any ApplicationUpdating = SparkleUpdateService(),
        initialPreferencesAreFresh: Bool = false,
        secretMigrationCopies: [UUID: UUID] = [:]
    ) -> AppEnvironment {
        let audioInputDevices = CoreAudioInputDeviceCatalog()
        let logStore = AppLogStore()
        let cloudSyncJournal = CloudSyncJournal(defaults: .standard, logger: logStore)
        let audioRecorder = AudioRecorder(logger: logStore)
        let recordingRetentionPreferences = UserDefaultsRecordingRetentionPreferencesStore()
        let recordingRetention = RecordingRetentionStore(preferencesStore: recordingRetentionPreferences)
        let recordingArchive = RecordingArchive()
        let dictationAudioRecorder = DictationAudioRetentionRecorder(
            recorder: audioRecorder,
            archive: recordingArchive,
            deleteAudioAfterTranscription: { recordingRetention.deleteAudioAfterTranscription },
            logger: logStore
        )
        let permissions = SystemPermissionProvider()
        let transport = SafeNetworkSession()
        // The only Codex account: settings and dictation cleanup share its credentials cache.
        let codexAccount = CodexAccount(store: CodexSecretStore(), browser: CodexBrowserAuthorization())
        let textDelivery = TextDelivery()
        let audioCaptureTrimmer = AppleSpeechAudioCaptureTrimmer()
        let audioCaptureTrimmingResources = AppleSpeechAudioCaptureTrimmingResourceManager()
        let preferencesSnapshot = PreferencesSnapshot(initialPreferences)
        let coreSecrets = MemorySecretStore()
        let localSpeech = AppleSpeechLocalProvider(
            service: AppleSpeechTranscriptionService(resources: AppleSpeechResourceManager())
        )
        let localCleanup = AppleFoundationLocalProvider()
        let uploadEncoder = M4AAudioUploadEncoder()

        func dependencies(recorder: any AudioRecording) -> DictationDependencies {
            DictationDependencies(
                audioRecorder: recorder,
                audioCaptureTrimmer: audioCaptureTrimmer,
                microphonePermission: permissions,
                textDelivery: textDelivery,
                logger: logStore,
                preferences: preferencesSnapshot,
                secrets: coreSecrets,
                uploadEncoder: uploadEncoder,
                localSpeech: localSpeech,
                localCleanup: localCleanup,
                codex: codexAccount
            )
        }
        let coordinator = DictationCoordinator(dependencies: dependencies(recorder: dictationAudioRecorder))
        // The connection test uses the bare recorder so it never archives its sample.
        let connectionTest = ConnectionTestCoordinator(
            dependencies: dependencies(recorder: audioRecorder),
            dictation: coordinator
        )

        let appStore = AppStoreFactory.make(dependencies: AppStoreDependencies(
            coordinator: coordinator,
            connectionTest: connectionTest,
            textDelivery: textDelivery,
            cleanupPromptExportReader: JSONCleanupPromptExportReader(),
            preferencesStore: preferencesStore,
            preferencesSnapshot: preferencesSnapshot,
            coreSecrets: coreSecrets,
            secretMigrationCopies: secretMigrationCopies,
            recordingRetention: recordingRetention,
            recordingsFolderOpener: recordingArchive,
            keychain: KeychainStore(legacyService: LegacyMurmureMigration.legacyKeychainService),
            codexAccount: codexAccount,
            modelCatalog: RemoteModelCatalogClient(transport: transport),
            audioCaptureTrimmingResources: audioCaptureTrimmingResources,
            providerAlerts: QueuedProviderAlertPresenter(),
            hotkeys: HotkeyService(),
            launchAtLogin: LaunchAtLoginService(),
            feedback: SoundFeedback(),
            listeningIndicator: ListeningIndicatorController(
                audioLevelProvider: audioRecorder,
                logger: logStore
            ),
            permissions: permissions,
            audioInputDevices: audioInputDevices,
            updater: updater,
            cleanupLibraryCloudSync: CleanupLibraryCloudSync(journal: cloudSyncJournal, logger: logStore),
            dictationDictionaryCloudSync: DictationDictionaryCloudSync(journal: cloudSyncJournal, logger: logStore),
            logStore: logStore,
            now: Date.init
        ), initialPreferences: initialPreferences, initialPreferencesAreFresh: initialPreferencesAreFresh)
        return AppEnvironment(appStore: appStore)
    }
}

@MainActor
final class IncompatibleStartupActionHandler {
    enum Action {
        case update
        case openAnyway
        case quit
    }

    enum Result {
        case incompatible
        case ready(AppPreferences, any PreferencesStoring)
    }

    private let updater: any ApplicationUpdating
    private let terminate: () -> Void

    init(
        preferencesStore: any PreferencesStoring,
        updater: any ApplicationUpdating,
        terminate: @escaping () -> Void
    ) {
        self.updater = updater
        self.terminate = terminate
    }

    @discardableResult
    func handle(_ action: Action) -> Result {
        switch action {
        case .update:
            updater.checkForUpdates()
            return .incompatible
        case .openAnyway:
            return .ready(AppPreferences(), InMemoryPreferencesStore())
        case .quit:
            terminate()
            return .incompatible
        }
    }
}

private final class InMemoryPreferencesStore: PreferencesStoring {
    private var preferences = AppPreferences()

    func load() -> PreferencesLoadResult {
        .loaded(preferences)
    }

    func save(_ preferences: AppPreferences) {
        self.preferences = preferences
    }

    func reset() {
        preferences = AppPreferences()
    }
}
