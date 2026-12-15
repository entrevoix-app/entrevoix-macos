import Foundation

enum CodexConnectionState: Equatable {
    case disconnected
    case connecting
    /// Disconnect or removal; the core cannot abort it, so it offers no Cancel.
    case disconnecting
    case connected
    case failed
}
