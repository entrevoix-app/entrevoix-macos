import Foundation
import Observation
import EntrevoixCore

@MainActor
@Observable
final class AppLogStore: LogWriting {
    static let maximumEntries = 1_000

    private(set) var entries: [AppLogEntry] = []

    func log(_ message: String) {
        entries.append(AppLogEntry(message: message))
        if entries.count > Self.maximumEntries {
            entries.removeFirst(entries.count - Self.maximumEntries)
        }
    }

    func clear() {
        entries.removeAll()
    }
}

struct AppLogEntry: Identifiable, Equatable, Sendable {
    let id: UUID
    let date: Date
    let message: String

    init(id: UUID = UUID(), date: Date = Date(), message: String) {
        self.id = id
        self.date = date
        self.message = message
    }
}
