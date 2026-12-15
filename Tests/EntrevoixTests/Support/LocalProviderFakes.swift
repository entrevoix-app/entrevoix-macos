import EntrevoixFFI
import Foundation
@testable import EntrevoixKit

// Fakes for the core's local provider ports. Dictation tests select the Apple providers, so the
// core routes transcription and cleanup here. Only this file imports EntrevoixFFI: its value
// names collide with EntrevoixKit's. Test files name the ports through these aliases.

typealias LocalSpeechFake = any LocalSpeechProvider
typealias LocalCleanupFake = any LocalCleanupProvider

actor AppTranscriberSpy: LocalSpeechProvider {
    struct Call: Sendable {
        let audioURL: URL
        let language: String?
        let dictionaryTerms: [String]
    }

    var result: Result<String, AppStubError>
    private(set) var calls: [Call] = []

    init(result: Result<String, AppStubError> = .success("connection transcript")) {
        self.result = result
    }

    func preflight(localeIdentifier: String?) async throws {}

    func transcribe(audioPath: String, localeIdentifier: String?, dictionaryTerms: [String]) async throws -> String {
        calls.append(Call(audioURL: URL(fileURLWithPath: audioPath), language: localeIdentifier, dictionaryTerms: dictionaryTerms))
        do { return try result.get() } catch { throw error.bridgedFFIError }
    }
}

actor AppControlledTranscriber: LocalSpeechProvider {
    private var continuation: CheckedContinuation<String, Never>?
    private(set) var callCount = 0

    func preflight(localeIdentifier: String?) async throws {}

    func transcribe(audioPath: String, localeIdentifier: String?, dictionaryTerms: [String]) async throws -> String {
        callCount += 1
        return await withCheckedContinuation { continuation = $0 }
    }

    func succeed(with text: String) {
        continuation?.resume(returning: text)
        continuation = nil
    }
}

/// One cleanup request, read back from the input the core builds with
/// `CleanupTransformationPolicy`.
struct AppCleanupCall: Sendable {
    let text: String
    let prompt: String

    init(input: String) {
        func tagged(_ tag: String) -> String {
            input.components(separatedBy: "<\(tag)>\n").last?.components(separatedBy: "\n</\(tag)>").first ?? ""
        }
        text = tagged("transcription")
        prompt = tagged("instructions")
    }
}

actor AppControlledCleaner: LocalCleanupProvider {
    private var continuation: CheckedContinuation<String, Never>?
    private(set) var callCount = 0

    func preflight(localeIdentifier: String?) async throws {}

    func respond(instructions: String, input: String) async throws -> String {
        callCount += 1
        return await withCheckedContinuation { continuation = $0 }
    }

    func succeed(with text: String) {
        continuation?.resume(returning: text)
        continuation = nil
    }
}

actor AppSequencedCleaner: LocalCleanupProvider {
    private var results: [Result<String, AppStubError>]
    private(set) var calls: [AppCleanupCall] = []

    init(results: [Result<String, AppStubError>]) {
        self.results = results
    }

    func preflight(localeIdentifier: String?) async throws {}

    func respond(instructions: String, input: String) async throws -> String {
        calls.append(AppCleanupCall(input: input))
        guard !results.isEmpty else { throw AppStubError.failure.bridgedFFIError }
        do { return try results.removeFirst().get() } catch { throw error.bridgedFFIError }
    }
}

/// Returns the transcript unchanged.
final class AppCleanerStub: LocalCleanupProvider {
    func preflight(localeIdentifier: String?) async throws {}

    func respond(instructions: String, input: String) async throws -> String {
        AppCleanupCall(input: input).text
    }
}
