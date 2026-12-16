import AppKit
import Foundation
import Network
import EntrevoixFFI

@MainActor
protocol CodexCallbackListener {
    func start(onReady: @escaping @MainActor () -> Void, onFailure: @escaping @MainActor () -> Void,
               onConnection: @escaping @MainActor (any CodexCallbackConnection) -> Void)
    func cancel()
}

@MainActor
protocol CodexCallbackConnection {
    func receive() async throws -> Data?
    func send(_ response: Data) async throws
    func cancel()
}

@MainActor
private final class NetworkCodexCallbackListener: CodexCallbackListener {
    private let listener: NWListener

    init(parameters: NWParameters, port: NWEndpoint.Port) throws {
        listener = try NWListener(using: parameters, on: port)
    }

    deinit { listener.cancel() }

    func start(onReady: @escaping @MainActor () -> Void, onFailure: @escaping @MainActor () -> Void,
               onConnection: @escaping @MainActor (any CodexCallbackConnection) -> Void) {
        listener.stateUpdateHandler = { state in
            Task { @MainActor in
                switch state {
                case .ready: onReady()
                case .failed: onFailure()
                default: break
                }
            }
        }
        listener.newConnectionHandler = { connection in
            Task { @MainActor in
                connection.start(queue: .main)
                onConnection(NetworkCodexCallbackConnection(connection))
            }
        }
        listener.start(queue: .main)
    }

    func cancel() { listener.cancel() }
}

@MainActor
private final class NetworkCodexCallbackConnection: CodexCallbackConnection {
    private let connection: NWConnection
    private var eof = false

    init(_ connection: NWConnection) { self.connection = connection }

    func receive() async throws -> Data? {
        if eof { return nil }
        let (data, complete): (Data?, Bool) = try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, complete, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: (data, complete)) }
            }
        }
        eof = complete
        return data ?? (complete ? nil : Data())
    }

    func send(_ response: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            connection.send(content: response, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume() }
            })
        }
    }

    func cancel() { connection.cancel() }
}

/// The native half of the ChatGPT login: the core builds the authorization URL, exchanges
/// the code and stores the credentials; this opens the browser and runs the loopback listener.
final class CodexBrowserAuthorization: CodexAuthorizationBrowser {
    func authorize(authorizationUrl: String, expectedState: String) async throws -> String {
        try await Self.authorize(url: URL(string: authorizationUrl), expectedState: expectedState)
    }

    @MainActor
    private static func authorize(url: URL?, expectedState: String) async throws -> String {
        guard let url else { throw CodexAuthorizationFailure.BrowserCouldNotOpen }
        return try await CodexLoopbackCallbackServer().waitForCode(
            expectedState: expectedState,
            openBrowser: { NSWorkspace.shared.open(url) }
        )
    }
}

/// Listens on `127.0.0.1:<codexCallbackPort()>` and lets `CodexCallbackRequest` answer each
/// connection. It fails only with `CodexAuthorizationFailure`, cancellation included.
@MainActor
final class CodexLoopbackCallbackServer {
    private let listener: any CodexCallbackListener
    private let sleep: @Sendable (Duration) async throws -> Void
    private var continuation: CheckedContinuation<String, any Error>?
    private var timeoutTask: Task<Void, Never>?
    private var connections: [UUID: any CodexCallbackConnection] = [:]
    private var connectionTasks: [UUID: Task<Void, Never>] = [:]
    private var started = false
    private var opened = false
    private var accepted = false

    init(makeListener: @escaping @MainActor (NWParameters, NWEndpoint.Port) throws -> any CodexCallbackListener = {
        try NetworkCodexCallbackListener(parameters: $0, port: $1)
    }, sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) throws {
        let port = NWEndpoint.Port(rawValue: codexCallbackPort())!
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: port)
        do { listener = try makeListener(parameters, port) }
        catch { throw CodexAuthorizationFailure.CallbackServerUnavailable }
        self.sleep = sleep
    }

    func waitForCode(expectedState: String, openBrowser: @escaping @MainActor () -> Bool) async throws -> String {
        guard !started else { throw CodexAuthorizationFailure.CallbackServerUnavailable }
        started = true
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                guard !Task.isCancelled else { finish(.failure(CodexAuthorizationFailure.Cancelled)); return }
                timeoutTask = Task { [weak self, sleep] in
                    do { try await sleep(.seconds(300)); try Task.checkCancellation() } catch { return }
                    self?.finish(.failure(CodexAuthorizationFailure.CallbackTimedOut))
                }
                listener.start(onReady: { [weak self] in
                    guard let self, self.continuation != nil, !self.opened else { return }
                    self.opened = true
                    if !openBrowser() { self.finish(.failure(CodexAuthorizationFailure.BrowserCouldNotOpen)) }
                }, onFailure: { [weak self] in
                    self?.finish(.failure(CodexAuthorizationFailure.CallbackServerUnavailable))
                }, onConnection: { [weak self] connection in
                    guard let self, self.continuation != nil, !self.accepted else { connection.cancel(); return }
                    let id = UUID()
                    self.connections[id] = connection
                    self.connectionTasks[id] = Task { await self.handle(connection, id: id, expectedState: expectedState) }
                })
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.finish(.failure(CodexAuthorizationFailure.Cancelled)) }
        }
    }

    private func handle(_ connection: any CodexCallbackConnection, id: UUID, expectedState: String) async {
        defer { close(id) }
        let request = CodexCallbackRequest(expectedState: expectedState, appReturnUrl: nil)
        var step = CodexCallbackStep.readMore
        while case .readMore = step, continuation != nil, !Task.isCancelled {
            do {
                let chunk = try await connection.receive()
                step = request.append(chunk: chunk ?? Data(), eof: chunk == nil)
            } catch {
                // A broken connection is answered like a truncated request.
                step = request.append(chunk: Data(), eof: true)
            }
        }
        guard continuation != nil, !Task.isCancelled,
              case .respond(let response, let code, let rejected) = step else { return }
        let outcome: Result<String, any Error>? = if let code { .success(code) }
            else if rejected { .failure(CodexAuthorizationFailure.CallbackRejected) }
            else { nil }
        if outcome != nil {
            guard !accepted else { return }
            accepted = true
        }
        do { try await connection.send(response) } catch { /* Response failure does not change the accepted OAuth outcome. */ }
        close(id)
        if let outcome { finish(outcome) }
    }

    private func close(_ id: UUID) {
        connections.removeValue(forKey: id)?.cancel()
        connectionTasks.removeValue(forKey: id)?.cancel()
    }

    private func finish(_ result: Result<String, any Error>) {
        guard let continuation else { return }
        self.continuation = nil
        timeoutTask?.cancel(); timeoutTask = nil
        listener.cancel()
        for id in Array(connections.keys) { close(id) }
        continuation.resume(with: result)
    }
}
