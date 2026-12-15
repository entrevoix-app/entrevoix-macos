import Foundation
import Observation
import Synchronization
import XCTest
@testable import EntrevoixKit
@testable import Entrevoix

final class FrozenStopTests: XCTestCase {
    @MainActor
    func testKeyUpStopsAfterProviderRemoval() async throws {
        try await assertDirectStoreObservation()
        try await assertPendingPermissionCancellation()
        try await assertAccessibilityBlocksDirectStart()
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        fixture.model.dictationSession.startRecording()
        await appWaitUntil("push-to-talk recording") { fixture.model.dictationSession.state == .recording }
        XCTAssertEqual(fixture.model.dictationSession.mode, .pushToTalk)
        fixture.mutate(.removal)
        fixture.clock.advance(by: 1)
        fixture.model.dictationSession.handleKeyUp()
        fixture.model.dictationSession.handleKeyUp()
        await fixture.assertDictationCompletion()
        fixture.assertMutationRetained(.removal)
    }

    @MainActor
    func testToggleStopsAfterProviderRemoval() async throws {
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        fixture.model.dictationSession.setMode(.toggle)
        fixture.model.dictationSession.handleKeyDown()
        await appWaitUntil("toggle recording") { fixture.model.dictationSession.state == .recording }
        fixture.model.dictationSession.handleKeyUp()
        XCTAssertEqual(fixture.model.dictationSession.state, .recording)
        fixture.mutate(.removal)
        fixture.clock.advance(by: 1)
        fixture.model.dictationSession.handleKeyDown()
        fixture.model.dictationSession.stopRecording()
        await fixture.assertDictationCompletion()
        fixture.assertMutationRetained(.removal)
        XCTAssertEqual(fixture.feedback.events, [.recordingStarted, .recordingStopped])
    }

    @MainActor
    func testWatchdogStopsAfterProviderRemoval() async throws {
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        fixture.model.dictationSession.startRecording()
        await appWaitUntil("recording with armed watchdog") {
            let pending = await fixture.watchdog.pendingCount
            return fixture.model.dictationSession.state == .recording && pending == 1
        }
        fixture.mutate(.removal)
        fixture.clock.advance(by: 599)
        await fixture.watchdog.advance(by: .seconds(599))
        XCTAssertEqual(fixture.model.dictationSession.state, .recording)
        XCTAssertEqual(fixture.recorder.stopCount, 0)
        XCTAssertEqual(fixture.indicator.hideCount, 0)
        let pending = await fixture.watchdog.pendingCount
        XCTAssertEqual(pending, 1)
        fixture.clock.advance(by: 1)
        await fixture.watchdog.advance(by: .seconds(1))
        await fixture.assertDictationCompletion()
        fixture.assertMutationRetained(.removal)
        fixture.clock.advance(by: 600)
        await fixture.watchdog.advance(by: .seconds(600))
        fixture.model.dictationSession.stopRecording()
        XCTAssertEqual(fixture.recorder.stopCount, 1)
        XCTAssertEqual(fixture.recorder.deleteCount, 1)
        XCTAssertEqual(fixture.indicator.hideCount, 1)
    }

    @MainActor
    func testFinishStopsAfterNilSelection() async throws {
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        fixture.model.connectionTestStore.start()
        await appWaitUntil("connection recording before nil selection") {
            fixture.model.connectionTestStore.state == .recording
        }
        fixture.mutate(.nilSelection)
        fixture.clock.advance(by: 1)
        fixture.model.connectionTestStore.finish()
        fixture.model.connectionTestStore.finish()
        await appWaitUntil("connection completion after nil selection") {
            fixture.model.connectionTestStore.state == .succeeded(characterCount: 3)
        }
        XCTAssertEqual(fixture.model.connectionTestStore.state, .succeeded(characterCount: 3))
        await fixture.assertCompletedCapture()
        fixture.assertMutationRetained(.nilSelection)
        XCTAssertEqual(fixture.feedback.events, [.recordingStarted, .recordingStopped, .connectionTestSucceeded])
    }

    @MainActor
    private func assertDirectStoreObservation() async throws {
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        let modeChanges = Mutex(0)
        let stateChanges = Mutex(0)
        let audioChanges = Mutex(0)
        let transcriptChanges = Mutex(0)
        withObservationTracking { _ = fixture.model.dictationSession.mode } onChange: {
            modeChanges.withLock { $0 += 1 }
        }
        fixture.model.dictationSession.setMode(.toggle)
        XCTAssertEqual(fixture.model.dictationSession.mode, .toggle)
        XCTAssertEqual(modeChanges.withLock { $0 }, 1)
        withObservationTracking { _ = fixture.model.dictationSession.state } onChange: {
            stateChanges.withLock { $0 += 1 }
        }
        withObservationTracking { _ = fixture.model.dictationSession.lastAudioURL } onChange: {
            audioChanges.withLock { $0 += 1 }
        }
        withObservationTracking { _ = fixture.model.dictationSession.lastTranscript } onChange: {
            transcriptChanges.withLock { $0 += 1 }
        }
        fixture.model.dictationSession.startRecording()
        await appWaitUntil("observed direct dictation start") { fixture.model.dictationSession.state == .recording }
        XCTAssertEqual(stateChanges.withLock { $0 }, 1)
        XCTAssertEqual(audioChanges.withLock { $0 }, 1)
        XCTAssertEqual(transcriptChanges.withLock { $0 }, 1)

        let connection = try await Fixture()
        defer { connection.dispose() }
        let connectionChanges = Mutex(0)
        withObservationTracking { _ = connection.model.connectionTestStore.state } onChange: {
            connectionChanges.withLock { $0 += 1 }
        }
        connection.model.connectionTestStore.start()
        await appWaitUntil("observed direct connection start") { connection.model.connectionTestStore.state == .recording }
        XCTAssertEqual(connectionChanges.withLock { $0 }, 1)
    }

    @MainActor
    private func assertPendingPermissionCancellation() async throws {
        for enabled in [true, false] {
            for route in 0..<4 {
                let permissions = PermissionSpy()
                permissions.holdMicrophoneRequest = true
                let fixture = try await Fixture(permissions: permissions)
                defer { fixture.dispose() }
                fixture.model.preferences.playFeedbackSounds = enabled
                if route == 3 { fixture.model.connectionTestStore.start() }
                else { fixture.model.dictationSession.startRecording() }
                await appWaitUntil("held microphone request") { permissions.microphoneRequestCount == 1 }
                if route == 3 {
                    XCTAssertEqual(fixture.model.connectionTestStore.state, .requestingPermission)
                } else {
                    XCTAssertEqual(fixture.model.dictationSession.state, .requestingPermission)
                }
                for _ in 0..<2 {
                    switch route {
                    case 0: fixture.model.dictationSession.handleKeyUp()
                    case 1: fixture.model.dictationSession.handleEscape()
                    case 2: fixture.model.dictationSession.cancelRecording()
                    default: fixture.model.connectionTestStore.cancel()
                    }
                }
                permissions.resolveNextMicrophonePermission(true)
                await Task.yield()
                await Task.yield()
                XCTAssertEqual(fixture.model.dictationSession.state, .idle)
                XCTAssertEqual(fixture.model.connectionTestStore.state, .idle)
                XCTAssertEqual(fixture.recorder.startCount, 0)
                XCTAssertEqual(fixture.feedback.events, enabled ? [.recordingCancelled] : [])
            }
        }
    }

    @MainActor
    private func assertAccessibilityBlocksDirectStart() async throws {
        let permissions = PermissionSpy()
        permissions.microphonePermission = .granted
        let fixture = try await Fixture(permissions: permissions)
        defer { fixture.dispose() }
        fixture.model.preferences.outputMode = .paste
        fixture.model.dictationSession.startRecording()
        XCTAssertEqual(fixture.model.dictationSession.state, .idle)
        XCTAssertEqual(fixture.recorder.startCount, 0)
        XCTAssertEqual(permissions.accessibilityRequestCount, 1)
        XCTAssertEqual(fixture.feedback.events, [.error])
    }

    @MainActor
    func testManualStopUsesFrozenRequestAfterProviderMutation() async throws {
        try await assertIdleStopAndFinishAreNoOps()
        try await assertInvalidSelectionStillBlocksStart()
        try await assertStopPreservesFrozenCleanupAndOutput()

        for mutation in Mutation.allCases {
            let fixture = try await Fixture()
            defer { fixture.dispose() }
            fixture.model.dictationSession.startRecording()
            await appWaitUntil("dictation recording: \(mutation)") {
                fixture.model.dictationSession.state == .recording
            }
            fixture.mutate(mutation)
            fixture.clock.advance(by: 1)
            fixture.model.dictationSession.stopRecording()
            fixture.model.dictationSession.stopRecording()
            await appWaitUntil("frozen dictation completion: \(mutation)") {
                fixture.model.dictationSession.state == .idle
            }

            XCTAssertEqual(fixture.model.dictationSession.state, .idle, "\(mutation)")
            await fixture.assertCompletedCapture()
            await fixture.assertCleanupAndDelivery()
            fixture.assertMutationRetained(mutation)
        }
    }

    @MainActor
    func testFinishUsesFrozenRequestAfterProviderMutation() async throws {
        for mutation in Mutation.allCases {
            let fixture = try await Fixture()
            defer { fixture.dispose() }
            fixture.model.connectionTestStore.start()
            await appWaitUntil("connection recording: \(mutation)") {
                fixture.model.connectionTestStore.state == .recording
            }
            fixture.mutate(mutation)
            fixture.clock.advance(by: 1)
            fixture.model.connectionTestStore.finish()
            fixture.model.connectionTestStore.finish()
            await appWaitUntil("frozen connection completion: \(mutation)") {
                fixture.model.connectionTestStore.state == .succeeded(characterCount: 3)
            }

            XCTAssertEqual(fixture.model.connectionTestStore.state, .succeeded(characterCount: 3), "\(mutation)")
            await fixture.assertCompletedCapture()
            fixture.assertMutationRetained(mutation)
        }
    }

    // Preservation checks share the regression oracle; no standalone passing tests added.
    @MainActor
    private func assertStopPreservesFrozenCleanupAndOutput() async throws {
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        fixture.model.dictationSession.startRecording()
        await appWaitUntil("dictation recording before cleanup/output edit") {
            fixture.model.dictationSession.state == .recording
        }
        fixture.model.preferences.cleanupEnabled = false
        fixture.model.preferences.outputMode = .paste
        fixture.clock.advance(by: 1)
        fixture.model.dictationSession.stopRecording()
        await appWaitUntil("dictation completion after cleanup/output edit") {
            fixture.model.dictationSession.state == .idle
        }
        XCTAssertEqual(fixture.model.dictationSession.state, .idle)
        await fixture.assertCleanupAndDelivery()
        XCTAssertFalse(fixture.model.preferences.cleanupEnabled)
        XCTAssertEqual(fixture.model.preferences.outputMode, .paste)
    }

    @MainActor
    private func assertInvalidSelectionStillBlocksStart() async throws {
        for mutation in Mutation.allCases {
            let fixture = try await Fixture()
            defer { fixture.dispose() }
            fixture.mutate(mutation)
            fixture.model.dictationSession.startRecording()
            fixture.model.connectionTestStore.start()
            XCTAssertEqual(fixture.model.dictationSession.state, .idle, "\(mutation)")
            XCTAssertEqual(fixture.model.connectionTestStore.state, .idle, "\(mutation)")
            XCTAssertEqual(fixture.recorder.startCount, 0, "\(mutation)")
            let calls = await fixture.server.calls
            XCTAssertTrue(calls.isEmpty, "\(mutation)")
            fixture.assertMutationRetained(mutation)
        }
    }

    @MainActor
    private func assertIdleStopAndFinishAreNoOps() async throws {
        let fixture = try await Fixture()
        defer { fixture.dispose() }
        fixture.model.dictationSession.stopRecording()
        fixture.model.connectionTestStore.finish()
        XCTAssertEqual(fixture.model.dictationSession.state, .idle)
        XCTAssertEqual(fixture.model.connectionTestStore.state, .idle)
        XCTAssertEqual(fixture.recorder.startCount, 0)
        XCTAssertEqual(fixture.recorder.stopCount, 0)
        XCTAssertEqual(fixture.recorder.cancelCount, 0)
        XCTAssertEqual(fixture.recorder.deleteCount, 0)
    }
}

private enum Mutation: CaseIterable {
    case removal, nilSelection, emptyEndpoint, emptyModel
}

@MainActor
private struct Fixture {
    let model: AppStore
    let recorder: AppRecorderSpy
    let server: TranscriptionServerStub
    let cleaner: AppSequencedCleaner
    let delivery: AppDeliverySpy
    let clock: AppDate
    let watchdog: FrozenSuspendedClock
    let permissions: PermissionSpy
    let hotkeys: HotkeySpy
    let feedback: FeedbackSpy
    let indicator: ListeningIndicatorSpy
    let capture: URL
    let originalModel: String
    let originalAuthorization: String
    let originalPrompt: String
    let providerID: ProviderIdentifier

    /// STT goes to a loopback server so the frozen request is observable on the wire; cleanup
    /// goes to the Apple fake.
    init(permissions suppliedPermissions: PermissionSpy? = nil) async throws {
        let server = try await TranscriptionServerStub.start(reply: "raw")
        let stt = server.profile()
        let apiKey = UUID().uuidString
        var preferences = AppPreferences(interfaceLanguage: .english)
        preferences.providerCatalog = [.remote(stt), .apple]
        preferences.selectedSTTProviderID = .remote(stt.id)
        preferences.selectedTTTProviderID = .apple
        preferences.sttLanguage = .french
        preferences.dictationDictionary = ["Entrevoix"]
        preferences.cleanupEnabled = true
        preferences.outputMode = .clipboard
        preferences.trimLeadingAndTrailingSilence = false
        preferences.reduceLongInternalPauses = false
        let recorder = AppRecorderSpy()
        let cleaner = AppSequencedCleaner(results: [.success("clean")])
        let delivery = AppDeliverySpy()
        let clock = AppDate()
        let logs = AppLogStore()
        let permissions = suppliedPermissions ?? PermissionSpy()
        if suppliedPermissions == nil {
            permissions.microphonePermission = .granted
            permissions.accessibilityPermission = .granted
        }
        let watchdog = FrozenSuspendedClock()
        let hotkeys = HotkeySpy()
        let feedback = FeedbackSpy()
        let indicator = ListeningIndicatorSpy()
        let preferencesSnapshot = PreferencesSnapshot(preferences)
        let coreSecrets = MemorySecretStore()
        let dependencies = DictationDependencies(
            audioRecorder: recorder,
            microphonePermission: permissions,
            textDelivery: delivery,
            logger: logs,
            preferences: preferencesSnapshot,
            secrets: coreSecrets,
            localSpeech: AppTranscriberSpy(),
            localCleanup: cleaner
        )
        let coordinator = DictationCoordinator(
            dependencies: dependencies,
            now: { clock.value },
            sleep: { duration in try await watchdog.sleep(for: duration) }
        )
        let connection = ConnectionTestCoordinator(dependencies: dependencies, dictation: coordinator, now: { clock.value })
        let model = AppStoreFactory.make(dependencies: AppStoreDependencies(
            coordinator: coordinator,
            connectionTest: connection,
            textDelivery: delivery,
            cleanupPromptExportReader: FrozenExportReader(),
            preferencesStore: PreferencesStoreSpy(preferences: preferences),
            preferencesSnapshot: preferencesSnapshot,
            coreSecrets: coreSecrets,
            recordingRetention: RecordingRetentionStore(preferencesStore: FrozenRetentionPreferences()),
            recordingsFolderOpener: FrozenFolderOpener(),
            keychain: SecretStoreSpy(secrets: [stt.id: apiKey]),
            hotkeys: hotkeys,
            launchAtLogin: LaunchAtLoginSpy(),
            feedback: feedback,
            listeningIndicator: indicator,
            permissions: permissions,
            cleanupLibraryCloudSync: CleanupLibraryCloudSync(store: CleanupLibraryCloudStoreSpy(remoteLibrary: nil)),
            dictationDictionaryCloudSync: DictationDictionaryCloudSync(store: DictationDictionaryCloudStoreSpy(remoteTerms: nil)),
            logStore: logs,
            now: { clock.value }
        ), initialPreferences: preferences)
        XCTAssertTrue(model.providerStore.isValidSTTSelection(.remote(stt.id)))
        let prompt = try XCTUnwrap(model.activeCleanupPrompt).instructions
        let capture = try appTemporaryFile()
        recorder.stopURL = capture
        self.model = model
        self.recorder = recorder
        self.server = server
        self.cleaner = cleaner
        self.delivery = delivery
        self.clock = clock
        self.watchdog = watchdog
        self.permissions = permissions
        self.hotkeys = hotkeys
        self.feedback = feedback
        self.indicator = indicator
        self.capture = capture
        originalModel = stt.stt?.model ?? ""
        originalAuthorization = "Bearer \(apiKey)"
        originalPrompt = prompt
        providerID = .remote(stt.id)
    }

    func mutate(_ mutation: Mutation) {
        switch mutation {
        case .removal:
            XCTAssertTrue(model.providerStore.removeProvider(providerID))
        case .nilSelection:
            model.providerStore.setSTTProvider(nil)
        case .emptyEndpoint, .emptyModel:
            var preferences = model.preferences
            guard let index = preferences.providerCatalog.firstIndex(where: { $0.id == providerID }),
                  case .remote(var profile) = preferences.providerCatalog[index] else {
                XCTFail("Fixture selected remote provider missing")
                return
            }
            if mutation == .emptyEndpoint { profile.baseURL = "" }
            else { profile.stt?.model = "" }
            preferences.providerCatalog[index] = .remote(profile)
            model.preferences = preferences
        }
        assertMutationRetained(mutation)
        // The rule the core's request builder applies; `assertInvalidSelectionStillBlocksStart` checks the core.
        let configuration = model.preferences.provider(for: model.preferences.selectedSTTProviderID)?.remoteProfile?.configuration(for: .stt)
        let usable = configuration.map { $0.validationIssues(apiKey: "").allSatisfy { $0 == .missingAPIKey } } ?? false
        XCTAssertFalse(usable, "\(mutation)")
    }

    func assertMutationRetained(_ mutation: Mutation) {
        switch mutation {
        case .removal:
            XCTAssertFalse(model.preferences.providerCatalog.contains { $0.id == providerID })
        case .nilSelection:
            XCTAssertNil(model.preferences.selectedSTTProviderID)
        case .emptyEndpoint:
            XCTAssertEqual(model.preferences.provider(for: providerID)?.remoteProfile?.baseURL, "")
        case .emptyModel:
            XCTAssertEqual(model.preferences.provider(for: providerID)?.remoteProfile?.stt?.model, "")
        }
    }

    func assertDictationCompletion() async {
        await appWaitUntil("frozen dictation completion") { model.dictationSession.state == .idle }
        XCTAssertEqual(model.dictationSession.state, .idle)
        await assertCompletedCapture()
        await assertCleanupAndDelivery()
        XCTAssertEqual(indicator.hideCount, 1)
    }

    func assertCompletedCapture() async {
        XCTAssertEqual(recorder.stopCount, 1)
        XCTAssertEqual(recorder.cancelCount, 0)
        XCTAssertEqual(recorder.deleteCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: capture.path))
        let calls = await server.calls
        XCTAssertEqual(calls.count, 1)
        for call in calls {
            XCTAssertEqual(call.model, originalModel)
            XCTAssertTrue(call.authorization == originalAuthorization, "Frozen credential differs")
            XCTAssertEqual(call.prompt, "Entrevoix")
            XCTAssertEqual(call.language, "fr")
        }
    }

    func assertCleanupAndDelivery() async {
        let calls = await cleaner.calls
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(calls.first?.text, "raw")
        XCTAssertEqual(calls.first?.prompt, originalPrompt)
        XCTAssertEqual(delivery.delivered.map { $0.0 }, ["clean"])
        XCTAssertEqual(delivery.delivered.map { $0.1 }, [.clipboard])
        XCTAssertEqual(model.dictationSession.lastTranscript, "clean")
    }

    func dispose() {
        model.dictationSession.cancelRecording()
        model.connectionTestStore.cancel()
        Task { [server] in await server.stop() }
        if FileManager.default.fileExists(atPath: capture.path) {
            do { try FileManager.default.removeItem(at: capture) }
            catch { XCTFail("Failed to remove fixture capture") }
        }
    }
}

private actor FrozenSuspendedClock {
    private var pending: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var deadlines: [UUID: Duration] = [:]
    private var elapsed: Duration = .zero
    var pendingCount: Int { pending.count }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                if Task.isCancelled { continuation.resume(throwing: CancellationError()) }
                else {
                    pending[id] = continuation
                    deadlines[id] = elapsed + duration
                }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        deadlines.removeValue(forKey: id)
        pending.removeValue(forKey: id)?.resume(throwing: CancellationError())
    }

    func advance(by duration: Duration) {
        elapsed += duration
        let ready = deadlines.filter { $0.value <= elapsed }.map(\.key)
        for id in ready {
            deadlines.removeValue(forKey: id)
            pending.removeValue(forKey: id)?.resume()
        }
    }
}

private struct FrozenExportReader: CleanupPromptExportReading {
    func readExport(at url: URL) throws(CleanupPromptImportError) -> CleanupPromptExport {
        throw .unreadableFile
    }
}

private final class FrozenRetentionPreferences: RecordingRetentionPreferencesStoring {
    func loadDeleteAudioAfterTranscription() -> Bool { true }
    func saveDeleteAudioAfterTranscription(_ enabled: Bool) {}
}

@MainActor
private final class FrozenFolderOpener: RecordingsFolderOpening {
    func openRecordingsFolder() throws {}
}
