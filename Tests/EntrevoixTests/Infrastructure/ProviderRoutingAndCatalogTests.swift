import Foundation
import Testing
import EntrevoixAppleKit
import EntrevoixKit
@testable import Entrevoix

@Suite("Provider model catalogue")
struct RemoteModelCatalogClientTests {
    @Test("loads, deduplicates, and sorts bearer-authenticated models")
    func loadsBearerModels() async throws {
        let payload = Data(#"{"data":[{"id":"zeta"},{"id":"Alpha"},{"id":"zeta"},{"id":""}]}"#.utf8)
        let transport = HTTPStub { request in response(url: request.url!, data: payload) }
        let client = RemoteModelCatalogClient(transport: transport)
        let configuration = ProviderConfiguration(
            name: "Remote",
            baseURL: "https://models.example.com/v1",
            path: "",
            model: "",
            timeout: 12
        )

        let models = try await client.discoverModels(configuration: configuration, apiKey: "token")

        #expect(models == ["Alpha", "zeta"])
        let request = try #require(await transport.requests.first)
        #expect(request.url?.absoluteString == "https://models.example.com/v1/models")
        #expect(request.httpMethod == "GET")
        #expect(request.timeoutInterval == 12)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer token")
    }

    @Test("uses a custom API-key header")
    func usesCustomAPIKeyHeader() async throws {
        let payload = Data(#"{"data":[]}"#.utf8)
        let transport = HTTPStub { request in response(url: request.url!, data: payload) }
        let client = RemoteModelCatalogClient(transport: transport)
        let configuration = ProviderConfiguration(
            name: "Compatible",
            baseURL: "https://models.example.com",
            path: "catalogue",
            model: "",
            authentication: .apiKey,
            customHeaderName: "X-Provider-Key"
        )

        _ = try await client.discoverModels(configuration: configuration, apiKey: "secret")

        let request = try #require(await transport.requests.first)
        #expect(request.value(forHTTPHeaderField: "X-Provider-Key") == "secret")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("rejects missing credentials before sending a request")
    func rejectsMissingCredentials() async {
        let transport = HTTPStub { request in response(url: request.url!) }
        let client = RemoteModelCatalogClient(transport: transport)
        let configuration = ProviderConfiguration(
            name: "Remote",
            baseURL: "https://models.example.com",
            path: "models",
            model: ""
        )

        do {
            _ = try await client.discoverModels(configuration: configuration, apiKey: "  ")
            Issue.record("Expected missingAPIKey")
        } catch ModelCatalogError.missingAPIKey {
            #expect(await transport.requests.isEmpty)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test("rejects invalid endpoints and HTTP failures")
    func rejectsInvalidResponses() async {
        let unusedTransport = HTTPStub { request in response(url: request.url!) }
        let client = RemoteModelCatalogClient(transport: unusedTransport)
        let invalid = ProviderConfiguration(name: "Invalid", baseURL: "file:///tmp", path: "models", model: "")

        do {
            _ = try await client.discoverModels(configuration: invalid, apiKey: "token")
            Issue.record("Expected invalidEndpoint")
        } catch ModelCatalogError.invalidEndpoint {
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        let failingTransport = HTTPStub { request in response(url: request.url!, status: 503) }
        let failingClient = RemoteModelCatalogClient(transport: failingTransport)
        let valid = ProviderConfiguration(name: "Remote", baseURL: "https://models.example.com", path: "models", model: "")
        do {
            _ = try await failingClient.discoverModels(configuration: valid, apiKey: "token")
            Issue.record("Expected HTTP failure")
        } catch ModelCatalogError.http(let status) {
            #expect(status == 503)
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }
}
