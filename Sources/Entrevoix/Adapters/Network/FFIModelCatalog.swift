import EntrevoixFFI
import EntrevoixKit
import Foundation

/// Lists a remote provider's models through the core's catalogue client.
struct FFIModelCatalog: RemoteModelDiscovering {
    func discoverModels(configuration: ProviderConfiguration, apiKey: String) async throws -> [String] {
        // The core reads the models path from a profile; the compatible kind leaves every field as given.
        let profile = RemoteProviderProfile(
            id: configuration.id,
            kind: .openAICompatible,
            name: configuration.name,
            baseURL: configuration.baseURL,
            authentication: configuration.authentication,
            customHeaderName: configuration.customHeaderName,
            modelsPath: configuration.path,
            timeout: configuration.timeout,
            ttt: TTTCapability()
        )
        let profileJSON = String(decoding: try JSONEncoder().encode(profile), as: UTF8.self)
        return try await remoteProviderDiscoverModels(profileJson: profileJSON, apiKey: apiKey)
    }
}
