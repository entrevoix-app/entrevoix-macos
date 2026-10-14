import AppKit
import CryptoKit
import Foundation
import Network
import EntrevoixCore
import EntrevoixOpenAIAdapters

/// Constants for the undocumented ChatGPT Codex protocol. Keeping these in one
/// adapter makes changes to the external protocol contained and reviewable.
enum CodexProtocol {
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let issuer = URL(string: "https://auth.openai.com")!
    static let callbackPort: NWEndpoint.Port = 1455
    static let callbackPath = "/auth/callback"
    static let responsesEndpoint = URL(string: "https://chatgpt.com/backend-api/codex/responses")!
    static let keychainService = "com.d9beuD.Entrevoix"
    static let keychainAccount = "codex-oauth"
}

enum CodexAuthenticationError: Error, Equatable, LogSafeError, UserFacingErrorProviding {
    case callbackServerUnavailable
    case callbackTimedOut
    case callbackRejected
    case browserCouldNotOpen
    case tokenExchangeFailed(Int)
    case refreshFailed(Int)
    case malformedTokenResponse

    var logMessage: String {
        switch self {
        case .callbackServerUnavailable: "Codex OAuth callback listener could not start."
        case .callbackTimedOut: "Codex OAuth callback timed out."
        case .callbackRejected: "Codex OAuth callback was rejected."
        case .browserCouldNotOpen: "Codex OAuth browser could not open."
        case .tokenExchangeFailed(let status): "Codex OAuth token exchange failed (HTTP \(status))."
        case .refreshFailed(let status): "Codex OAuth token refresh failed (HTTP \(status))."
        case .malformedTokenResponse: "Codex OAuth returned an invalid token response."
        }
    }

    var userFacingMessage: UserFacingErrorMessage { .codexConnectionFailed }
}

private struct CodexTokenResponse: Decodable {
    let idToken: String?
    let accessToken: String
    let refreshToken: String
    let expiresIn: TimeInterval?

    enum CodingKeys: String, CodingKey {
        case idToken = "id_token"
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case expiresIn = "expires_in"
    }
}

struct CodexOAuthTokenClient: Sendable {
    private let transport: any HTTPTransporting
    private let now: @Sendable () -> Date

    init(transport: any HTTPTransporting = SafeNetworkSession(), now: @escaping @Sendable () -> Date = Date.init) {
        self.transport = transport
        self.now = now
    }

    func authorizationURL(redirectURI: URL, challenge: String, state: String) -> URL {
        var components = URLComponents(url: CodexProtocol.issuer.appending(path: "oauth/authorize"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: CodexProtocol.clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI.absoluteString),
            URLQueryItem(name: "scope", value: "openid profile email offline_access"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "id_token_add_organizations", value: "true"),
            URLQueryItem(name: "codex_cli_simplified_flow", value: "true"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "originator", value: "opencode")
        ]
        return components.url!
    }

    func exchange(code: String, redirectURI: URL, verifier: String) async throws -> CodexCredentials {
        try await requestToken(
            items: [
                ("grant_type", "authorization_code"),
                ("code", code),
                ("redirect_uri", redirectURI.absoluteString),
                ("client_id", CodexProtocol.clientID),
                ("code_verifier", verifier)
            ],
            failure: CodexAuthenticationError.tokenExchangeFailed
        )
    }

    func refresh(_ credentials: CodexCredentials) async throws -> CodexCredentials {
        try await requestToken(
            items: [
                ("grant_type", "refresh_token"),
                ("refresh_token", credentials.refreshToken),
                ("client_id", CodexProtocol.clientID)
            ],
            failure: CodexAuthenticationError.refreshFailed,
            fallbackAccountID: credentials.accountID,
            fallbackResidency: credentials.computeResidency
        )
    }

    private func requestToken(
        items: [(String, String)],
        failure: (Int) -> CodexAuthenticationError,
        fallbackAccountID: String? = nil,
        fallbackResidency: String? = nil
    ) async throws -> CodexCredentials {
        var request = URLRequest(url: CodexProtocol.issuer.appending(path: "oauth/token"))
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = items
            .map { "\(formEncode($0.0))=\(formEncode($0.1))" }
            .joined(separator: "&")
            .data(using: .utf8)

        let (data, response) = try await transport.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw CodexAuthenticationError.malformedTokenResponse }
        guard (200..<300).contains(http.statusCode) else { throw failure(http.statusCode) }
        guard let token = try? JSONDecoder().decode(CodexTokenResponse.self, from: data) else {
            throw CodexAuthenticationError.malformedTokenResponse
        }
        let claims = JWTClaims(token.idToken ?? token.accessToken)
        return CodexCredentials(
            accessToken: token.accessToken,
            refreshToken: token.refreshToken,
            expiresAt: now().addingTimeInterval(token.expiresIn ?? 3_600),
            accountID: claims.accountID ?? fallbackAccountID,
            computeResidency: claims.computeResidency ?? fallbackResidency
        )
    }

    private func formEncode(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }
}

@MainActor
final class CodexBrowserAuthenticator: CodexAuthenticating {
    private let tokenClient: CodexOAuthTokenClient

    init(tokenClient: CodexOAuthTokenClient = CodexOAuthTokenClient()) {
        self.tokenClient = tokenClient
    }

    func connect() async throws -> CodexCredentials {
        let verifier = PKCE.verifier()
        let state = PKCE.randomValue()
        let callback = try CodexLoopbackCallbackServer()
        let redirectURI = callback.redirectURI
        let url = tokenClient.authorizationURL(redirectURI: redirectURI, challenge: PKCE.challenge(for: verifier), state: state)
        let code = try await callback.waitForCode(expectedState: state, openBrowser: { NSWorkspace.shared.open(url) })
        return try await tokenClient.exchange(code: code, redirectURI: redirectURI, verifier: verifier)
    }
}

actor CodexCredentialVault: CodexCredentialsStoring, CodexAccessTokenProviding {
    private let access: any CodexKeychainAccessing
    private let tokenClient: CodexOAuthTokenClient
    private var cachedCredentials: CodexCredentials?
    private var refreshTask: Task<CodexCredentials, any Error>?
    private var credentialsGeneration = 0

    init(access: any CodexKeychainAccessing = SystemCodexKeychainAccess(), tokenClient: CodexOAuthTokenClient = CodexOAuthTokenClient()) {
        self.access = access
        self.tokenClient = tokenClient
    }

    func readCodexCredentials() async throws -> CodexCredentials? {
        if let cachedCredentials { return cachedCredentials }
        guard let data = try access.read(service: CodexProtocol.keychainService, account: CodexProtocol.keychainAccount) else { return nil }
        let credentials = try JSONDecoder().decode(CodexCredentials.self, from: data)
        cachedCredentials = credentials
        return credentials
    }

    func saveCodexCredentials(_ credentials: CodexCredentials?) async throws {
        credentialsGeneration &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        cachedCredentials = credentials
        guard let credentials else {
            try access.delete(service: CodexProtocol.keychainService, account: CodexProtocol.keychainAccount)
            return
        }
        try access.upsert(
            JSONEncoder().encode(credentials),
            service: CodexProtocol.keychainService,
            account: CodexProtocol.keychainAccount
        )
    }

    func validCredentials() async throws -> CodexCredentials {
        guard let credentials = try await readCodexCredentials() else { throw CodexCleanupError.notConnected }
        guard credentials.isExpired else { return credentials }
        if let refreshTask { return try await refreshTask.value }

        let generation = credentialsGeneration
        let task = Task { [tokenClient] in try await tokenClient.refresh(credentials) }
        refreshTask = task
        do {
            let refreshed = try await task.value
            guard credentialsGeneration == generation else { throw CancellationError() }
            refreshTask = nil
            cachedCredentials = refreshed
            try access.upsert(
                JSONEncoder().encode(refreshed),
                service: CodexProtocol.keychainService,
                account: CodexProtocol.keychainAccount
            )
            return refreshed
        } catch {
            if credentialsGeneration == generation { refreshTask = nil }
            throw error
        }
    }
}

private enum PKCE {
    static func verifier() -> String { randomValue(length: 64) }
    static func randomValue(length: Int = 43) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<length).compactMap { _ in alphabet.randomElement() })
    }
    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private struct JWTClaims {
    let accountID: String?
    let computeResidency: String?

    init(_ token: String) {
        let parts = token.split(separator: ".")
        guard parts.count == 3,
              let data = Data(base64URLEncoded: String(parts[1])),
              let value = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            accountID = nil; computeResidency = nil; return
        }
        let namespaced = value["https://api.openai.com/auth"] as? [String: Any]
        accountID = value["chatgpt_account_id"] as? String
            ?? namespaced?["chatgpt_account_id"] as? String
            ?? ((value["organizations"] as? [[String: Any]])?.first?["id"] as? String)
        let residency = namespaced?["chatgpt_compute_residency"] as? String
            ?? value["chatgpt_compute_residency"] as? String
        computeResidency = residency == "no_constraint" ? nil : residency
    }
}

enum CodexCallbackHeaderResult {
    case pending, rejected, complete(Data)
}

struct CodexCallbackHeaders {
    private var data = Data()

    mutating func append(_ chunk: Data, eof: Bool) -> CodexCallbackHeaderResult {
        let searchStart = max(0, data.count - 3)
        data.append(chunk.prefix(max(0, 65_537 - data.count)))
        if let terminator = data.range(of: Data("\r\n\r\n".utf8), in: searchStart..<data.count) {
            guard terminator.upperBound <= 65_536 else { return .rejected }
            return .complete(Data(data.prefix(terminator.upperBound)))
        }
        return data.count > 65_536 || eof ? .rejected : .pending
    }
}

enum CodexCallbackDecision {
    case reject(Int), code(String), providerError
}

enum CodexCallbackParser {
    static func parse(_ header: Data, expectedState: String) -> CodexCallbackDecision {
        guard header.count <= 65_536, header.suffix(4) == Data("\r\n\r\n".utf8),
              let text = String(data: header.dropLast(4), encoding: .utf8) else { return .reject(400) }
        let lines = text.components(separatedBy: "\r\n")
        let request = lines[0].components(separatedBy: " ")
        guard request.count == 3, request[0] == "GET",
              ["HTTP/1.0", "HTTP/1.1"].contains(request[2]) else { return .reject(400) }
        let token = Set("!#$%&'*+-.^_`|~0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz".utf8)
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex,
                  line[..<colon].utf8.allSatisfy({ token.contains($0) }),
                  line[line.index(after: colon)...].unicodeScalars.allSatisfy({ $0.value == 9 || ($0.value >= 32 && $0.value != 127) })
            else { return .reject(400) }
        }
        let target = request[1]
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~!$&'()*+,;=:@/?%".utf8)
        guard target.hasPrefix("/"), !target.hasPrefix("//"),
              target.utf8.allSatisfy({ allowed.contains($0) }),
              target.removingPercentEncoding != nil else { return .reject(400) }
        let parts = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts[0] == CodexProtocol.callbackPath else { return .reject(404) }
        var items: [String: String] = [:]
        if parts.count == 2 {
            for pair in parts[1].split(separator: "&", omittingEmptySubsequences: false) {
                let fields = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                guard let name = String(fields[0]).removingPercentEncoding, !name.isEmpty,
                      let value = (fields.count == 2 ? String(fields[1]) : "").removingPercentEncoding,
                      items[name] == nil else { return .reject(400) }
                items[name] = value
            }
        }
        guard let state = items["state"], !state.isEmpty, state == expectedState else { return .reject(400) }
        if let error = items["error"] {
            guard !error.isEmpty, items["code"] == nil else { return .reject(400) }
            return .providerError
        }
        guard let code = items["code"], !code.isEmpty else { return .reject(400) }
        return .code(code)
    }
}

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
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: CodexProtocol.callbackPort)
        do { listener = try makeListener(parameters, CodexProtocol.callbackPort) }
        catch { throw CodexAuthenticationError.callbackServerUnavailable }
        self.sleep = sleep
    }

    var redirectURI: URL {
        URL(string: "http://localhost:\(CodexProtocol.callbackPort.rawValue)\(CodexProtocol.callbackPath)")!
    }

    func waitForCode(expectedState: String, openBrowser: @escaping @MainActor () -> Bool) async throws -> String {
        guard !started else { throw CodexAuthenticationError.callbackServerUnavailable }
        started = true
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                self.continuation = continuation
                guard !Task.isCancelled else { finish(.failure(CancellationError())); return }
                timeoutTask = Task { [weak self, sleep] in
                    do { try await sleep(.seconds(300)); try Task.checkCancellation() } catch { return }
                    self?.finish(.failure(CodexAuthenticationError.callbackTimedOut))
                }
                listener.start(onReady: { [weak self] in
                    guard let self, self.continuation != nil, !self.opened else { return }
                    self.opened = true
                    if !openBrowser() { self.finish(.failure(CodexAuthenticationError.browserCouldNotOpen)) }
                }, onFailure: { [weak self] in
                    self?.finish(.failure(CodexAuthenticationError.callbackServerUnavailable))
                }, onConnection: { [weak self] connection in
                    guard let self, self.continuation != nil, !self.accepted else { connection.cancel(); return }
                    let id = UUID()
                    self.connections[id] = connection
                    self.connectionTasks[id] = Task { await self.handle(connection, id: id, expectedState: expectedState) }
                })
            }
        } onCancel: { [weak self] in
            Task { @MainActor in self?.finish(.failure(CancellationError())) }
        }
    }

    private func handle(_ connection: any CodexCallbackConnection, id: UUID, expectedState: String) async {
        defer { close(id) }
        var headers = CodexCallbackHeaders()
        var decision: CodexCallbackDecision = .reject(400)
        do {
            receive: while continuation != nil && !Task.isCancelled {
                let chunk = try await connection.receive()
                switch headers.append(chunk ?? Data(), eof: chunk == nil) {
                case .pending: continue
                case .rejected: break receive
                case .complete(let header):
                    decision = CodexCallbackParser.parse(header, expectedState: expectedState)
                    break receive
                }
            }
        } catch { decision = .reject(400) }
        guard continuation != nil, !Task.isCancelled else { return }
        var outcome: Result<String, any Error>?
        let status: Int
        switch decision {
        case .reject(let value): status = value
        case .code(let code): status = 200; outcome = .success(code)
        case .providerError: status = 400; outcome = .failure(CodexAuthenticationError.callbackRejected)
        }
        if outcome != nil {
            guard !accepted else { return }
            accepted = true
        }
        let message = status == 200 ? "You can return to Entrevoix." : "Authorization failed."
        let body = "<html><body><p>\(message)</p></body></html>"
        let reason = status == 200 ? "OK" : (status == 404 ? "Not Found" : "Bad Request")
        let response = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        do { try await connection.send(Data(response.utf8)) } catch { /* Response failure does not change the accepted OAuth outcome. */ }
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

private extension Data {
    init?(base64URLEncoded value: String) {
        var normalized = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        normalized.append(String(repeating: "=", count: (4 - normalized.count % 4) % 4))
        self.init(base64Encoded: normalized)
    }
}
