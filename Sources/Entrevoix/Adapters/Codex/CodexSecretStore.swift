import Foundation
import EntrevoixFFI

/// The core's Codex vault store: one Keychain item holding the credentials JSON, exactly
/// as earlier releases wrote it. The core calls it synchronously from its own threads.
final class CodexSecretStore: EntrevoixFFI.SecretStore {
    static let service = "com.d9beuD.Entrevoix"
    static let account = "codex-oauth"

    private let access: any CodexKeychainAccessing
    private let id = codexCredentialsSecretId()

    init(access: any CodexKeychainAccessing = SystemCodexKeychainAccess()) {
        self.access = access
    }

    func read(ids: [String]) throws -> [String: String] {
        guard ids.contains(id) else { return [:] }
        let data = try keychain { try access.read(service: Self.service, account: Self.account) }
        guard let data else { return [:] }
        return [id: String(decoding: data, as: UTF8.self)]
    }

    /// The vault saves the whole store: no credentials means the item is deleted.
    func save(secrets: [String: String]) throws {
        try keychain {
            if let json = secrets[id] {
                try access.upsert(Data(json.utf8), service: Self.service, account: Self.account)
            } else {
                try access.delete(service: Self.service, account: Self.account)
            }
        }
    }

    private func keychain<T>(_ body: () throws -> T) throws -> T {
        do { return try body() } catch {
            throw EntrevoixFFI.EntrevoixError.Failed(
                message: .codexConnectionFailed,
                logMessage: (error as? CodexKeychainError)?.errorDescription ?? "Keychain error."
            )
        }
    }
}
