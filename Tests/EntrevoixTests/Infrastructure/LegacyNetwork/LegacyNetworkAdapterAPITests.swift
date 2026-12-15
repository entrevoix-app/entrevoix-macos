import Foundation
import Testing
import EntrevoixKit
@testable import Entrevoix

// Network half of the vendored AdapterPublicAPITests; the Apple half lives in entrevoix-core.
@Test
func legacyNetworkAdaptersExposeConsumerConstructors() {
    let remoteTranscriber: any SpeechTranscribing = OpenAITranscriptionService()
    let remoteCleaner: any TextCleaning = OpenAITextCleanupService()
    let anthropicCleaner: any TextCleaning = AnthropicTextCleanupService()
    let modelCatalog: any RemoteModelDiscovering = RemoteModelCatalogClient()

    withExtendedLifetime((remoteTranscriber, remoteCleaner, anthropicCleaner, modelCatalog)) {}
}
