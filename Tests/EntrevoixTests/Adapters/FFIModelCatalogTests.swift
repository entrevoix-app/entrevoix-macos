import Foundation
import Testing
import EntrevoixKit
@testable import Entrevoix

@Suite("Provider model catalogue")
struct FFIModelCatalogTests {
    @Test("loads, deduplicates, and sorts models from the configured path")
    func loadsModels() async throws {
        let server = try await TranscriptionServerStub.start()
        defer { Task { await server.stop() } }
        let configuration = ProviderConfiguration(
            name: "Remote",
            baseURL: server.profile().baseURL,
            path: "catalogue",
            model: ""
        )

        let discovery = Task { try await FFIModelCatalog().discoverModels(configuration: configuration, apiKey: "token") }
        let deadline = Date().addingTimeInterval(10)
        while await server.calls.isEmpty, Date() < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        await server.succeed(json: Data(#"{"data":[{"id":"zeta"},{"id":"Alpha"},{"id":"zeta"},{"id":""}]}"#.utf8))

        #expect(try await discovery.value == ["Alpha", "zeta"])
        let call = try #require(await server.calls.first)
        #expect(call.target == "/v1/catalogue")
        #expect(call.authorization == "Bearer token")
    }

    @Test("rejects a blank bearer key")
    func rejectsMissingCredentials() async {
        let configuration = ProviderConfiguration(name: "Remote", baseURL: "https://models.example.com", path: "models", model: "")

        await #expect(throws: (any Error).self) {
            try await FFIModelCatalog().discoverModels(configuration: configuration, apiKey: "  ")
        }
    }

    @Test("rejects a non-HTTP endpoint")
    func rejectsInvalidEndpoint() async {
        let configuration = ProviderConfiguration(name: "Invalid", baseURL: "file:///tmp", path: "models", model: "")

        await #expect(throws: (any Error).self) {
            try await FFIModelCatalog().discoverModels(configuration: configuration, apiKey: "token")
        }
    }
}
