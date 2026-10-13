import EntrevoixCore
import Foundation

@MainActor
protocol CleanupLibraryCloudStoring {
    func bootstrap(localLibrary: CleanupLibrary, seedLocalLibrary: Bool) async throws -> CleanupLibrary
    func fetchLibrary() async throws -> CleanupLibrary?
    func saveLibrary(_ library: CleanupLibrary, replacing previousLibrary: CleanupLibrary?) async throws
    func ensureSubscription(id: String) async throws
}

@MainActor
protocol DictationDictionaryCloudStoring {
    func bootstrap(localTerms: [String], seedLocalTerms: Bool) async throws -> [String]
    func fetchTerms() async throws -> [String]?
    func saveTerms(_ terms: [String], replacing previousTerms: [String]?) async throws
    func ensureSubscription(id: String) async throws
}
