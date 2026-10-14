import Foundation
import XCTest
import EntrevoixCore
@testable import Entrevoix

final class ConnectionTestCoordinatorTests: XCTestCase {
    @MainActor
    func testFrozenFinishCompletesAndRetainsLegacyRequestPrecedence() async throws {
        let invalid = TranscriptionRequest(configuration: .init(name: "Invalid", baseURL: "", path: "", model: ""), apiKey: "", prompt: nil, language: nil)
        for mode in ["frozen", "changed", "invalid", "legacy"] {
            let fixture = try FrozenConnectionFixture()
            defer { fixture.removeFiles() }
            let expected = mode == "legacy" ? fixture.requestB : fixture.requestA
            fixture.coordinator.start(request: mode == "legacy" ? nil : fixture.requestA, trimLeadingAndTrailingSilence: false)
            await appWaitUntil("recording") { fixture.coordinator.state == .recording }
            fixture.clock.advance(by: 1)
            switch mode {
            case "frozen": fixture.coordinator.finish()
            case "invalid": fixture.coordinator.finish(request: invalid)
            default: fixture.coordinator.finish(request: fixture.requestB)
            }
            await fixture.resolveTranscriptionIfTesting()
            XCTAssertEqual(fixture.coordinator.state, .succeeded(characterCount: 2), mode)
            XCTAssertEqual(fixture.events, [.recordingStarted, .recordingStopped, .succeeded], mode)
            let calls = await fixture.transcriber.calls
            XCTAssertEqual(calls.count, 1, mode)
            fixture.assertRequest(calls.first, expected)
            XCTAssertFalse(fixture.exists(fixture.original), mode)
            fixture.assertLeaseAvailable()
        }
    }

    @MainActor
    func testFrozenFinishWithoutRequestCancelsBeforeDurationValidationOnce() async throws {
        for duration in [0.1, 1.0] {
            let fixture = try FrozenConnectionFixture()
            defer { fixture.removeFiles() }
            fixture.coordinator.start()
            await appWaitUntil("recording") { fixture.coordinator.state == .recording }
            fixture.clock.advance(by: duration)
            fixture.coordinator.finish()
            XCTAssertEqual(fixture.coordinator.state, .failed(.invalidConfiguration([.missingCapability])))
            XCTAssertEqual(fixture.recorder.cancelCount, 1)
            XCTAssertEqual(fixture.recorder.stopCount, 0)
            let calls = await fixture.transcriber.calls
            XCTAssertTrue(calls.isEmpty)
            XCTAssertFalse(fixture.exists(fixture.original))
            XCTAssertEqual(fixture.events, [.recordingStarted, .failed])
            let terminalEvents = fixture.events
            fixture.coordinator.finish()
            XCTAssertEqual(fixture.events, terminalEvents)
            XCTAssertEqual(fixture.recorder.cancelCount, 1)
            fixture.assertLeaseAvailable()
        }
    }

    @MainActor
    func testFrozenFinishIgnoresIdleAndPendingPermissionThenCompletesNewRecording() async throws {
        for supplied in [false, true] {
            let permission = PermissionSpy()
            permission.holdMicrophoneRequest = true
            let fixture = try FrozenConnectionFixture(permission: permission)
            defer { fixture.removeFiles(); permission.resolveNextMicrophonePermission(true) }
            var snapshots: [ConnectionTestSnapshot] = []
            fixture.coordinator.onSnapshot = { snapshots.append($0) }
            let initialSnapshots = snapshots
            let stop = {
                if supplied { fixture.coordinator.finish(request: fixture.requestA) }
                else { fixture.coordinator.finish() }
            }
            stop()
            XCTAssertEqual(snapshots, initialSnapshots)
            XCTAssertTrue(fixture.events.isEmpty)
            XCTAssertEqual(fixture.recorder.startCount + fixture.recorder.stopCount + fixture.recorder.cancelCount, 0)
            fixture.coordinator.start(request: fixture.requestA, trimLeadingAndTrailingSilence: false)
            await appWaitUntil("permission suspended") { permission.microphoneRequestCount == 1 }
            let pendingSnapshots = snapshots
            stop()
            XCTAssertEqual(fixture.coordinator.state, .requestingPermission)
            XCTAssertEqual(snapshots, pendingSnapshots)
            XCTAssertTrue(fixture.events.isEmpty)
            XCTAssertEqual(fixture.recorder.startCount + fixture.recorder.stopCount + fixture.recorder.cancelCount, 0)
            fixture.coordinator.cancel()
            permission.resolveNextMicrophonePermission(true)
            XCTAssertEqual(fixture.coordinator.state, .idle)
            XCTAssertEqual(fixture.recorder.startCount, 0)
            permission.holdMicrophoneRequest = true
            fixture.coordinator.start(request: fixture.requestA, trimLeadingAndTrailingSilence: false)
            await appWaitUntil("second permission suspended") { permission.microphoneRequestCount == 2 }
            XCTAssertEqual(fixture.recorder.startCount, 0)
            permission.resolveNextMicrophonePermission(true)
            await appWaitUntil("new recording") { fixture.coordinator.state == .recording }
            fixture.clock.advance(by: 1)
            fixture.coordinator.finish()
            await fixture.resolveTranscriptionIfTesting()
            XCTAssertEqual(fixture.coordinator.state, .succeeded(characterCount: 2))
        }
    }

    @MainActor
    func testFrozenFinishHonorsExactMinimumDuration() async throws {
        for duration in [0.249, 0.250] {
            let fixture = try FrozenConnectionFixture()
            defer { fixture.removeFiles() }
            fixture.coordinator.start(request: fixture.requestA, trimLeadingAndTrailingSilence: false)
            await appWaitUntil("recording") { fixture.coordinator.state == .recording }
            fixture.clock.advance(by: duration)
            fixture.coordinator.finish()
            await fixture.resolveTranscriptionIfTesting()
            XCTAssertEqual(fixture.coordinator.state, duration < 0.25 ? .failed(.insufficientAudio) : .succeeded(characterCount: 2))
            XCTAssertEqual(fixture.recorder.cancelCount, duration < 0.25 ? 1 : 0)
            let calls = await fixture.transcriber.calls
            XCTAssertEqual(calls.count, duration < 0.25 ? 0 : 1)
            XCTAssertFalse(fixture.exists(fixture.original))
        }
    }

    @MainActor
    func testFrozenFinishLateTranscriptionPreservesReplacement() async throws {
        for outcome in ["success", "failure"] { try await assertFrozenReplacement(outcome: outcome) }
    }

    @MainActor
    func testFrozenFinishLateTrimmingPreservesReplacement() async throws {
        for outcome in ["unchanged", "trimmed", "noSpeech"] { try await assertFrozenReplacement(outcome: outcome) }
    }

    @MainActor
    func testFrozenFinishReentrantTerminalCallbacksPreserveReplacement() async throws {
        for boundary in ["snapshot", "event"] {
            for outcome in ["success", "failure", "noSpeech"] {
                try await assertFrozenReplacement(outcome: outcome, boundary: boundary)
            }
        }
    }

    @MainActor
    private func assertFrozenReplacement(outcome: String, boundary: String? = nil) async throws {
        let fixture = try FrozenConnectionFixture()
        defer { fixture.removeFiles() }
        let coordinator = fixture.coordinator
        let trimming = !["success", "failure"].contains(outcome)
        var restarted = false
        let restart = {
            guard !restarted else { return }
            restarted = true
            coordinator.cancel()
            fixture.recorder.stopURL = fixture.replacement
            coordinator.start(request: fixture.requestB, trimLeadingAndTrailingSilence: false)
        }
        coordinator.onSnapshot = { snapshot in
            let terminal: ConnectionTestState
            switch outcome {
            case "success": terminal = .succeeded(characterCount: 2)
            case "failure": terminal = .failed(.transcriptionFailed(message: "Visible app failure"))
            default: terminal = .failed(.noSpeechDetected)
            }
            if boundary == "snapshot", snapshot.state == terminal { restart() }
        }
        coordinator.onEvent = { event in
            fixture.events.append(event)
            if boundary == "event", event == (outcome == "success" ? .succeeded : .failed) { restart() }
        }
        coordinator.start(request: fixture.requestA, trimLeadingAndTrailingSilence: trimming)
        await appWaitUntil("A recording") { coordinator.state == .recording }
        fixture.clock.advance(by: 1)
        coordinator.finish()
        XCTAssertEqual(coordinator.state, .testing)
        guard coordinator.state == .testing else { return }
        await appWaitUntil("A suspended") {
            if trimming { return await fixture.trimmer.callCount == 1 }
            return await fixture.transcriber.calls.count == 1
        }
        if boundary == nil { restart() }
        if boundary == nil { await appWaitUntil("B recording") { coordinator.state == .recording } }
        let snapshotB = coordinator.snapshot
        let eventsBefore = fixture.events
        switch outcome {
        case "success": await fixture.transcriber.resolve(.success("ok"))
        case "failure": await fixture.transcriber.resolve(.failure(.failure))
        case "unchanged": await fixture.trimmer.resolve(.unchanged(fixture.original))
        case "trimmed": await fixture.trimmer.resolve(.trimmed(fixture.trimmed))
        default: await fixture.trimmer.resolve(.noSpeechDetected)
        }
        await appWaitUntil("A cleanup") { !fixture.exists(fixture.original) }
        if boundary == nil {
            XCTAssertEqual(coordinator.snapshot, snapshotB)
            XCTAssertEqual(fixture.events, eventsBefore)
        } else {
            await appWaitUntil("reentrant B recording") { restarted && coordinator.state == .recording }
        }
        XCTAssertFalse(fixture.exists(fixture.original))
        if outcome == "trimmed" { XCTAssertFalse(fixture.exists(fixture.trimmed)) }
        XCTAssertTrue(fixture.exists(fixture.replacement))
        let competing = fixture.arbiter.acquire(.dictation)
        XCTAssertNil(competing)
        if let competing { fixture.arbiter.release(competing) }
        coordinator.onSnapshot = nil
        let successesBefore = fixture.events.filter { $0 == .succeeded }.count
        fixture.clock.advance(by: 1)
        coordinator.finish()
        await fixture.resolveTranscriptionIfTesting(capture: fixture.replacement)
        XCTAssertEqual(coordinator.state, .succeeded(characterCount: 2))
        let calls = await fixture.transcriber.calls
        fixture.assertRequest(calls.last, fixture.requestB)
        XCTAssertEqual(calls.last?.audioURL, fixture.replacement)
        XCTAssertFalse(fixture.exists(fixture.replacement))
        XCTAssertEqual(fixture.events.filter { $0 == .succeeded }.count, successesBefore + 1)
        fixture.assertLeaseAvailable()
    }

    @MainActor
    func testInvalidConfigurationFailsBeforePermissionOrCapture() async {
        let recorder = AppRecorderSpy()
        let model = ConnectionTestCoordinator(
            audioRecorder: recorder, microphonePermission: PermissionSpy(),
            transcriber: AppTranscriberSpy(), logger: AppLogStore(), now: Date.init
        )
        let request = TranscriptionRequest(
            configuration: ProviderConfiguration(name: "Invalid", baseURL: "", path: "responses", model: ""),
            apiKey: "", prompt: nil, language: nil
        )

        model.start(request: request)

        XCTAssertEqual(model.state, .failed(.invalidConfiguration([.invalidEndpoint, .missingModel, .missingAPIKey])))
        XCTAssertEqual(recorder.startCount, 0)
        XCTAssertEqual(recorder.cancelCount, 0)
    }

    @MainActor
    func testPermissionDeniedProducesTypedFailureAndEvent() async {
        let recorder = AppRecorderSpy()
        let permissions = PermissionSpy()
        permissions.microphoneResult = false
        let logStore = AppLogStore()
        let model = ConnectionTestCoordinator(
            audioRecorder: recorder,
            microphonePermission: permissions,
            transcriber: AppTranscriberSpy(),
            logger: logStore,
            now: Date.init
        )
        var events: [ConnectionTestEvent] = []
        model.onEvent = { events.append($0) }

        model.start()
        await appWaitUntil("permission failure") { model.state.isInactive }

        XCTAssertEqual(model.state, .failed(.microphonePermissionDenied))
        XCTAssertEqual(events, [.failed])
        XCTAssertTrue(logStore.entries.contains { $0.message.contains("Microphone access was denied") })
    }

    @MainActor
    func testConnectionTestForwardsSelectedAudioInputAndLogsFallback() async {
        let recorder = AppRecorderSpy()
        recorder.startResult = .fellBackToSystemDefault
        let logStore = AppLogStore()
        let model = ConnectionTestCoordinator(
            audioRecorder: recorder,
            microphonePermission: PermissionSpy(),
            transcriber: AppTranscriberSpy(),
            logger: logStore,
            now: Date.init
        )
        let input = AudioInputSelection.device(.init(uid: "usb-mic", name: "USB Microphone"))

        model.start(audioInput: input)
        await appWaitUntil("recording") { model.state == .recording }

        XCTAssertEqual(recorder.startedInputs, [input])
        XCTAssertTrue(logStore.entries.contains { $0.message == "Selected microphone unavailable; using the macOS default input." })
        model.cancel()
    }

    @MainActor
    func testSuccessfulConnectionForwardsRequestAndCleansCapture() async throws {
        let recorder = AppRecorderSpy()
        let audioURL = try appTemporaryFile()
        defer { try? FileManager.default.removeItem(at: audioURL) }
        recorder.stopURL = audioURL
        let transcriber = AppTranscriberSpy(result: .success("verified"))
        let permissions = PermissionSpy()
        let clock = AppDate()
        let model = ConnectionTestCoordinator(
            audioRecorder: recorder,
            microphonePermission: permissions,
            transcriber: transcriber,
            logger: AppLogStore(),
            now: { clock.value }
        )
        var events: [ConnectionTestEvent] = []
        model.onEvent = { events.append($0) }
        let request = TranscriptionRequest(
            configuration: .openAITranscription,
            apiKey: "secret",
            prompt: "prompt",
            language: "fr"
        )

        model.start()
        await appWaitUntil("recording") { model.state == .recording }
        clock.advance(by: 1)
        model.finish(request: request)
        await appWaitUntil("connection success") { model.state.isInactive }

        XCTAssertEqual(model.state, .succeeded(characterCount: 8))
        let calls = await transcriber.calls
        XCTAssertEqual(calls.first?.apiKey, "secret")
        XCTAssertEqual(calls.first?.prompt, "prompt")
        XCTAssertEqual(calls.first?.language, "fr")
        XCTAssertEqual(recorder.deleteCount, 1)
        XCTAssertEqual(events, [.recordingStarted, .recordingStopped, .succeeded])
    }

    @MainActor
    func testNoSpeechCaptureDoesNotReachTheConnectionTestTranscriber() async throws {
        let recorder = AppRecorderSpy()
        recorder.stopURL = try appTemporaryFile()
        let trimmer = AppAudioCaptureTrimmerSpy(result: .noSpeechDetected)
        let transcriber = AppTranscriberSpy()
        let clock = AppDate()
        let model = ConnectionTestCoordinator(
            audioRecorder: recorder,
            audioCaptureTrimmer: trimmer,
            microphonePermission: PermissionSpy(),
            transcriber: transcriber,
            logger: AppLogStore(),
            now: { clock.value }
        )

        model.start()
        await appWaitUntil("recording") { model.state == .recording }
        clock.advance(by: 1)
        model.finish(request: TranscriptionRequest(configuration: .openAITranscription, apiKey: "secret", prompt: nil, language: "fr"))
        await appWaitUntil("no speech") { model.state == .failed(.noSpeechDetected) }

        let trimCallCount = await trimmer.calls.count
        let transcriptionCalls = await transcriber.calls
        XCTAssertEqual(trimCallCount, 1)
        XCTAssertTrue(transcriptionCalls.isEmpty)
        XCTAssertEqual(recorder.deleteCount, 1)
    }

    @MainActor
    func testTranscriptionFailureIsTypedAndSafe() async throws {
        let recorder = AppRecorderSpy()
        recorder.stopURL = try appTemporaryFile()
        let clock = AppDate()
        let model = ConnectionTestCoordinator(
            audioRecorder: recorder,
            microphonePermission: PermissionSpy(),
            transcriber: AppTranscriberSpy(result: .failure(.failure)),
            logger: AppLogStore(),
            now: { clock.value }
        )

        model.start()
        await appWaitUntil("recording") { model.state == .recording }
        clock.advance(by: 1)
        model.finish(request: TranscriptionRequest(configuration: .openAITranscription, apiKey: "", prompt: nil, language: nil))
        await appWaitUntil("connection failure") { model.state.isInactive }

        XCTAssertEqual(model.state, .failed(.transcriptionFailed(message: "Visible app failure")))
    }
}

@MainActor
private final class FrozenConnectionFixture {
    let original: URL
    let replacement: URL
    let trimmed: URL
    let recorder = FrozenConnectionRecorder()
    let transcriber = FrozenConnectionTranscriber()
    let trimmer = FrozenConnectionTrimmer()
    let arbiter = SessionArbiter()
    let clock = AppDate()
    let coordinator: ConnectionTestCoordinator
    var events: [ConnectionTestEvent] = []
    let requestA = TranscriptionRequest(configuration: .openAITranscription, apiKey: "r-test-credential", prompt: "R prompt", language: "fr")
    let requestB = TranscriptionRequest(configuration: .init(name: "B", baseURL: "https://b.example.com/v1", path: "transcribe", model: "b"), apiKey: "b-test-credential", prompt: "B prompt", language: "en")

    init(permission: any MicrophonePermissionRequesting = PermissionSpy()) throws {
        original = try appTemporaryFile()
        replacement = try appTemporaryFile()
        trimmed = try appTemporaryFile()
        recorder.stopURL = original
        let clock = self.clock
        coordinator = ConnectionTestCoordinator(
            audioRecorder: recorder, audioCaptureTrimmer: trimmer, microphonePermission: permission,
            transcriber: transcriber, logger: AppLogStore(), now: { clock.value }, sessionArbiter: arbiter
        )
        coordinator.onEvent = { [weak self] in self?.events.append($0) }
    }
    func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
    func removeFiles() {
        coordinator.onSnapshot = nil
        coordinator.onEvent = nil
        coordinator.cancel()
        for url in [original, replacement, trimmed] { try? FileManager.default.removeItem(at: url) }
    }
    func resolveTranscriptionIfTesting(capture: URL? = nil) async {
        guard coordinator.state == .testing else { return }
        await appWaitUntil("transcription suspended") { await self.transcriber.isPending }
        await transcriber.resolve(.success("ok"))
        let url = capture ?? original
        await appWaitUntil("capture cleanup") { !self.exists(url) }
    }
    func assertRequest(_ call: AppTranscriberSpy.Call?, _ request: TranscriptionRequest) {
        XCTAssertEqual(call?.configuration, request.configuration)
        XCTAssertEqual(call?.apiKey, request.apiKey)
        XCTAssertEqual(call?.prompt, request.prompt)
        XCTAssertEqual(call?.language, request.language)
    }
    func assertLeaseAvailable() {
        let lease = arbiter.acquire(.dictation)
        XCTAssertNotNil(lease)
        if let lease { arbiter.release(lease) }
    }
}

@MainActor
private final class FrozenConnectionRecorder: AudioRecording {
    var stopURL: URL?
    private var recordingURL: URL?
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var cancelCount = 0

    func start(input: AudioInputSelection) throws -> AudioInputStartResult {
        startCount += 1
        recordingURL = stopURL
        return .requestedInput
    }
    func stop() -> URL? {
        stopCount += 1
        recordingURL = nil
        return stopURL
    }
    func cancel() {
        cancelCount += 1
        if let recordingURL { try? FileManager.default.removeItem(at: recordingURL) }
        recordingURL = nil
    }
    func deleteLastCapture() { if let stopURL { deleteCapture(at: stopURL) } }
    func captureSize(at url: URL) -> Int { 0 }
    func deleteCapture(at url: URL) {
        try? FileManager.default.removeItem(at: url)
        if stopURL == url { stopURL = nil }
    }
}

private actor FrozenConnectionTranscriber: SpeechTranscribing {
    private var continuation: CheckedContinuation<String, any Error>?
    private(set) var calls: [AppTranscriberSpy.Call] = []
    var isPending: Bool { continuation != nil }

    func transcribe(audioURL: URL, configuration: ProviderConfiguration, apiKey: String, prompt: String?, language: String?) async throws -> String {
        calls.append(.init(audioURL: audioURL, configuration: configuration, apiKey: apiKey, prompt: prompt, language: language))
        return try await withCheckedThrowingContinuation { continuation = $0 }
    }
    func resolve(_ result: Result<String, AppStubError>) {
        continuation?.resume(with: result.mapError { $0 as any Error })
        continuation = nil
    }
}

private actor FrozenConnectionTrimmer: AudioCaptureTrimming {
    private var continuation: CheckedContinuation<AudioCaptureTrimResult, Never>?
    private(set) var callCount = 0

    func processCapture(in audioURL: URL, language: String?, removeEdgeSilence: Bool, reduceInternalPauses: Bool) async -> AudioCaptureTrimResult {
        callCount += 1
        return await withCheckedContinuation { continuation = $0 }
    }
    func resolve(_ result: AudioCaptureTrimResult) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
