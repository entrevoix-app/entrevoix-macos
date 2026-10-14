import Foundation
import Network
import XCTest
import EntrevoixCore
@testable import Entrevoix

final class CodexOAuthTests: XCTestCase {
    func testTokenExchangeUsesInjectedTransportAndExactEncodedForm() async throws {
        let transport = HTTPStub { request in
            response(url: request.url!, data: Data(#"{"access_token":"a","refresh_token":"r","expires_in":60}"#.utf8))
        }
        let client = CodexOAuthTokenClient(transport: transport, now: { Date(timeIntervalSince1970: 1000) })
        let redirect = URL(string: "http://localhost:1455/auth/callback")!

        let credentials = try await client.exchange(code: "a+b &=%", redirectURI: redirect, verifier: "v+/=")

        XCTAssertEqual(credentials.accessToken, "a")
        XCTAssertEqual(credentials.refreshToken, "r")
        XCTAssertEqual(credentials.expiresAt, Date(timeIntervalSince1970: 1060))
        let requests = await transport.requests
        XCTAssertEqual(requests.count, 1)
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.url?.absoluteString, "https://auth.openai.com/oauth/token")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/x-www-form-urlencoded")
        XCTAssertEqual(
            request.httpBody,
            Data("grant_type=authorization_code&code=a%2Bb%20%26%3D%25&redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback&client_id=app_EMoamEEZ73f0CkXaXp7hrann&code_verifier=v%2B%2F%3D".utf8)
        )
    }

    func testTokenRefreshUsesInjectedTransportPreservesMetadataAndDefaultsExpiry() async throws {
        let transport = HTTPStub { request in
            response(url: request.url!, data: Data(#"{"access_token":"a","refresh_token":"r"}"#.utf8))
        }
        let client = CodexOAuthTokenClient(transport: transport, now: { Date(timeIntervalSince1970: 1000) })

        let credentials = try await client.refresh(oldTokenCredentials())

        XCTAssertEqual(credentials.accessToken, "a")
        XCTAssertEqual(credentials.refreshToken, "r")
        XCTAssertEqual(credentials.expiresAt, Date(timeIntervalSince1970: 4600))
        XCTAssertEqual(credentials.accountID, "old")
        XCTAssertEqual(credentials.computeResidency, "us")
        let requests = await transport.requests
        let request = try XCTUnwrap(requests.first)
        XCTAssertEqual(
            request.httpBody,
            Data("grant_type=refresh_token&refresh_token=r%2B%2F%3D&client_id=app_EMoamEEZ73f0CkXaXp7hrann".utf8)
        )
    }

    func testTokenExchangeAndRefreshExtractMetadataFromIDOrAccessJWT() async throws {
        let payload = Data(#"{"chatgpt_account_id":"account","chatgpt_compute_residency":"eu"}"#.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let jwt = "e30.\(payload).sig"
        for refreshing in [false, true] {
            for useIDToken in [true, false] {
                var body: [String: Any] = ["access_token": "a", "refresh_token": "r", "expires_in": 60]
                body[useIDToken ? "id_token" : "access_token"] = jwt
                let data = try JSONSerialization.data(withJSONObject: body)
                let transport = HTTPStub { request in response(url: request.url!, data: data) }
                let client = CodexOAuthTokenClient(transport: transport, now: { Date(timeIntervalSince1970: 1000) })

                let credentials = try await requestToken(client, refreshing: refreshing)

                XCTAssertEqual(credentials.accountID, "account")
                XCTAssertEqual(credentials.computeResidency, "eu")
            }
        }
    }

    func testTokenExchangeAndRefreshHTTPFailuresExposeOnlySafeStatus() async throws {
        for refreshing in [false, true] {
            let transport = HTTPStub { request in
                response(url: request.url!, status: 401, data: Data("PRIVATE_PROVIDER_BODY".utf8))
            }
            let client = CodexOAuthTokenClient(transport: transport, now: { Date(timeIntervalSince1970: 1000) })
            do {
                _ = try await requestToken(client, refreshing: refreshing)
                XCTFail("HTTP 401 must reject token request")
            } catch {
                let oauthError = try XCTUnwrap(error as? CodexAuthenticationError)
                XCTAssertEqual(oauthError, refreshing ? .refreshFailed(401) : .tokenExchangeFailed(401))
                XCTAssertEqual(oauthError.logMessage, refreshing
                    ? "Codex OAuth token refresh failed (HTTP 401)."
                    : "Codex OAuth token exchange failed (HTTP 401).")
                XCTAssertEqual(oauthError.userFacingMessage, .codexConnectionFailed)
            }
        }
    }

    func testTokenExchangeAndRefreshRejectMalformedJSONAndNonHTTPResponsesSafely() async throws {
        for refreshing in [false, true] {
            for nonHTTP in [false, true] {
                let transport = HTTPStub { request in
                    if nonHTTP {
                        return (
                            Data(#"{"access_token":"a","refresh_token":"r","expires_in":60}"#.utf8),
                            URLResponse(url: request.url!, mimeType: "application/json", expectedContentLength: 0, textEncodingName: nil)
                        )
                    }
                    return response(url: request.url!, data: Data("PRIVATE_PROVIDER_BODY".utf8))
                }
                let client = CodexOAuthTokenClient(transport: transport, now: { Date(timeIntervalSince1970: 1000) })
                do {
                    _ = try await requestToken(client, refreshing: refreshing)
                    XCTFail("Invalid token response must reject token request")
                } catch {
                    let oauthError = try XCTUnwrap(error as? CodexAuthenticationError)
                    XCTAssertEqual(oauthError, .malformedTokenResponse)
                    XCTAssertEqual(oauthError.logMessage, "Codex OAuth returned an invalid token response.")
                }
            }
        }
    }

    func testAuthorizationURLUsesPKCELoopbackAndCSRFState() throws {
        let client = CodexOAuthTokenClient()
        let redirectURI = URL(string: "http://localhost:1455/auth/callback")!
        let url = client.authorizationURL(redirectURI: redirectURI, challenge: "challenge-value", state: "state-value")
        let items = Dictionary(uniqueKeysWithValues: try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems).map { ($0.name, $0.value) })

        XCTAssertEqual(url.host, "auth.openai.com")
        XCTAssertEqual(items["redirect_uri"], redirectURI.absoluteString)
        XCTAssertEqual(items["code_challenge"], "challenge-value")
        XCTAssertEqual(items["code_challenge_method"], "S256")
        XCTAssertEqual(items["state"], "state-value")
        XCTAssertEqual(items["scope"], "openid profile email offline_access")
    }

    func testCallbackParserValidatesCompleteHTTPHeadersAndRawTargets() {
        for version in ["HTTP/1.0", "HTTP/1.1"] {
            assertCallbackDecision(callbackHeader(version: version), code: "c")
            assertCallbackDecision(callbackHeader(version: version, fields: ""), code: "c")
        }
        assertCallbackDecision(callbackHeader(target: "/auth/callback?state=%73&code=%63&extra=value"), code: "c")
        let invalidTargets = [
            "/auth/callback?state=s&state=s&code=c",
            "/auth/callback?state=s&%73tate=s&code=c",
            "/auth/callback?state=s&code=c&code=c",
            "/auth/callback?state=s&code=c&%63ode=c",
            "/auth/callback?state=s&code=c&other=a&other=b",
            "/auth/callback?state=s&code=c&other=a&%6Fther=b",
            "/auth/callback?state=s&error=denied&error=denied",
            "/auth/callback?state=s&error=denied&%65rror=denied",
            "/auth/callback?state=s&code=%ZZ",
            "/auth/callback?state=s&code=c&%ZZ=value",
            "/auth/callback?code=c", "/auth/callback?state=&code=c",
            "/auth/callback?state&code=c", "/auth/callback?state=s",
            "/auth/callback?state=s&code=", "/auth/callback?state=s&code",
            "/auth/callback?state=s&error=", "/auth/callback?state=s&error",
            "/auth/callback?state=wrong&code=c",
            "/auth/callback?state=s&code=c&error=denied",
            "/auth/callback?state=s&code=c#fragment",
            "http://localhost:1455/auth/callback?state=s&code=c",
            "//localhost/auth/callback?state=s&code=c", "*",
            "/auth/callback?state=s&code=c bad"
        ]
        for target in invalidTargets { assertCallbackDecision(callbackHeader(target: target), status: 400) }
        for path in ["/favicon.ico", "/auth/%63allback"] {
            assertCallbackDecision(callbackHeader(target: "\(path)?state=s&code=c"), status: 404)
        }
        let invalidHeaders = [
            callbackHeader(method: "POST"), callbackHeader(version: "HTTP/2.0"),
            callbackHeader(version: "HTTP/1.2"),
            Data("GET  /auth/callback?state=s&code=c HTTP/1.1\r\n\r\n".utf8),
            Data("GET\t/auth/callback?state=s&code=c HTTP/1.1\r\n\r\n".utf8),
            Data("GET /auth/callback?state=s&code=c HTTP/1.1 extra\r\n\r\n".utf8),
            Data("GET /auth/callback?state=s&code=c HTTP/1.1\nHost: localhost\n\n".utf8),
            callbackHeader(fields: "Missing-Colon\r\n"),
            callbackHeader(fields: "Bad Name: value\r\n"),
            callbackHeader(fields: "Host : localhost\r\n"),
            callbackHeader(fields: "Host: localhost\r\n folded\r\n"),
            callbackHeader(fields: "Host: local\u{0}host\r\n"),
            callbackHeader(fields: "Host: local\u{7F}host\r\n"),
            callbackHeader(fields: "Host: local\u{01}host\r\n"),
            callbackHeader(fields: "X: \u{0}\r\n"),
            callbackHeader(fields: "X: \u{01}\r\n"),
            callbackHeader(fields: "X: \u{1F}\r\n"),
            callbackHeader(fields: "X: \u{7F}\r\n")
        ]
        for header in invalidHeaders { assertCallbackDecision(header, status: 400) }
        var invalidUTF8 = callbackHeader()
        invalidUTF8.insert(0xFF, at: 0)
        assertCallbackDecision(invalidUTF8, status: 400)
        if case .providerError = CodexCallbackParser.parse(
            callbackHeader(target: "/auth/callback?state=s&error=denied"), expectedState: "s"
        ) {} else { XCTFail("Matching-state provider error must be recognized") }
    }

    func testCallbackHeadersAccumulateEverySplitAndEnforceInclusiveSizeLimit() {
        let header = callbackHeader()
        for split in 0..<header.count {
            var buffer = CodexCallbackHeaders()
            if case .pending = buffer.append(Data(header.prefix(split)), eof: false) {} else {
                XCTFail("Incomplete header at split \(split) must remain pending")
            }
            assertCompleteHeader(buffer.append(Data(header.dropFirst(split)), eof: false), expected: header)
        }
        var byteBuffer = CodexCallbackHeaders()
        for byte in header.dropLast() {
            if case .pending = byteBuffer.append(Data([byte]), eof: false) {} else {
                XCTFail("Bytewise incomplete header must remain pending")
            }
        }
        assertCompleteHeader(byteBuffer.append(Data(header.suffix(1)), eof: true), expected: header)
        let base = callbackHeader(fields: "X-Padding: \r\n")
        let maximum = callbackHeader(fields: "X-Padding: \(String(repeating: "a", count: 65_536 - base.count))\r\n")
        XCTAssertEqual(maximum.count, 65_536)
        var atLimit = CodexCallbackHeaders()
        assertCompleteHeader(atLimit.append(maximum, eof: false), expected: maximum)
        var overLimit = CodexCallbackHeaders()
        assertRejectedHeader(overLimit.append(callbackHeader(fields: "X-Padding: \(String(repeating: "a", count: 65_537 - base.count))\r\n"), eof: false))
        var fragmentedOverflow = CodexCallbackHeaders()
        if case .pending = fragmentedOverflow.append(Data(repeating: 65, count: 65_536), eof: false) {} else {
            XCTFail("At-limit incomplete header must remain pending until EOF or overflow")
        }
        assertRejectedHeader(fragmentedOverflow.append(Data([65]), eof: false))
        var incomplete = CodexCallbackHeaders()
        assertRejectedHeader(incomplete.append(Data(header.dropLast()), eof: true))
        var empty = CodexCallbackHeaders()
        assertRejectedHeader(empty.append(Data(), eof: true))
    }

    @MainActor
    func testCallbackRejectedTrafficKeepsLoginPendingAndProviderErrorIsSafe() async throws {
        let harness = try CallbackHarness()
        let login = harness.begin()
        defer { login.cancel() }
        await fulfillment(of: [harness.listener.started, harness.timer.started], timeout: 2)
        harness.listener.ready()
        for (target, status) in [
            ("/favicon.ico?private=unrelated-value", 404),
            ("/auth/callback?state=wrong-state&code=private-code", 400),
            ("/auth/callback?state=s&state=s&code=private-code", 400)
        ] {
            let connection = CallbackConnectionFake(chunks: [callbackHeader(target: target)])
            harness.listener.accept(connection)
            await fulfillment(of: [connection.sent], timeout: 2)
            assertSafeResponse(connection, status: status, excluded: ["unrelated-value", "wrong-state", "private-code"])
            connection.completeSend()
            await fulfillment(of: [connection.closed], timeout: 2)
            await Task.yield()
            XCTAssertNil(harness.result)
            XCTAssertEqual(harness.listener.cancelCount, 0)
        }
        let valid = CallbackConnectionFake(chunks: [callbackHeader()])
        harness.listener.accept(valid)
        await fulfillment(of: [valid.sent], timeout: 2)
        assertSafeResponse(valid, status: 200, excluded: ["state=s", "code=c"])
        valid.completeSend()
        let code = try await login.value
        XCTAssertEqual(code, "c")
        XCTAssertEqual(harness.completionCount, 1)

        let rejected = try CallbackHarness()
        let rejectedLogin = rejected.begin()
        defer { rejectedLogin.cancel() }
        await fulfillment(of: [rejected.listener.started, rejected.timer.started], timeout: 2)
        rejected.listener.ready()
        let error = CallbackConnectionFake(chunks: [callbackHeader(target: "/auth/callback?state=s&error=denied&error_description=private-description")])
        rejected.listener.accept(error)
        await fulfillment(of: [error.sent], timeout: 2)
        assertSafeResponse(error, status: 400, excluded: ["denied", "private-description", "state=s"])
        error.completeSend()
        await assertLoginError(rejectedLogin, expected: .callbackRejected)
        XCTAssertEqual(rejected.completionCount, 1)
    }

    @MainActor
    func testCallbackListenerBindsLoopbackAndBrowserWaitsForReady() async throws {
        let harness = try CallbackHarness()
        let login = harness.begin()
        defer { login.cancel() }
        await fulfillment(of: [harness.listener.started, harness.timer.started], timeout: 2)
        XCTAssertEqual(harness.port?.rawValue, 1455)
        let endpoint = try XCTUnwrap(harness.parameters?.requiredLocalEndpoint)
        guard case .hostPort(let host, let port) = endpoint else {
            XCTFail("Listener must bind an explicit loopback host and port")
            return
        }
        XCTAssertEqual(host, NWEndpoint.Host("127.0.0.1"))
        XCTAssertEqual(port.rawValue, 1455)
        XCTAssertEqual(harness.openerCount, 0)
        harness.listener.ready()
        await fulfillment(of: [harness.opened], timeout: 2)
        XCTAssertEqual(harness.openerCount, 1)
        harness.listener.ready()
        XCTAssertEqual(harness.openerCount, 1)
        login.cancel()
        await assertLoginCancellation(login)

        let failed = try CallbackHarness()
        let failedLogin = failed.begin()
        defer { failedLogin.cancel() }
        await fulfillment(of: [failed.listener.started, failed.timer.started], timeout: 2)
        failed.listener.fail()
        await assertLoginError(failedLogin, expected: .callbackServerUnavailable)
        XCTAssertEqual(failed.openerCount, 0)
        failed.listener.ready()
        XCTAssertEqual(failed.openerCount, 0)
    }

    @MainActor
    func testCallbackTerminationCleansListenerConnectionsAndTimerIdempotently() async throws {
        for termination in CallbackTermination.allCases {
            let harness = try CallbackHarness()
            let login = harness.begin(openBrowser: termination != .browser)
            defer { login.cancel() }
            await fulfillment(of: [harness.listener.started, harness.timer.started], timeout: 2)
            if termination != .browser { harness.listener.ready() }
            let connection = CallbackConnectionFake(chunks: [])
            harness.listener.accept(connection)
            await fulfillment(of: [connection.receiving], timeout: 2)
            switch termination {
            case .cancellation: login.cancel()
            case .timeout: await harness.timer.expire()
            case .listener: harness.listener.fail()
            case .browser: harness.listener.ready()
            }
            switch termination {
            case .cancellation: await assertLoginCancellation(login)
            case .timeout: await assertLoginError(login, expected: .callbackTimedOut)
            case .listener: await assertLoginError(login, expected: .callbackServerUnavailable)
            case .browser: await assertLoginError(login, expected: .browserCouldNotOpen)
            }
            await fulfillment(of: [connection.closed], timeout: 2)
            if termination != .timeout {
                await fulfillment(of: [harness.timer.cancelled], timeout: 2)
            }
            let durations = await harness.timer.durations
            XCTAssertFalse(durations.isEmpty)
            XCTAssertTrue(durations.allSatisfy { $0 == .seconds(300) })
            harness.listener.fail()
            harness.listener.ready()
            login.cancel()
            await harness.timer.expire()
            let late = CallbackConnectionFake(chunks: [callbackHeader()])
            harness.listener.accept(late)
            await fulfillment(of: [late.closed], timeout: 2)
            XCTAssertEqual(harness.listener.cancelCount, 1)
            XCTAssertEqual(connection.cancelCount, 1)
            XCTAssertEqual(late.cancelCount, 1)
            XCTAssertEqual(harness.completionCount, 1)
        }
    }

    @MainActor
    func testCallbackConnectionClosesAfterSendAndAcceptedOutcomeCompletesOnce() async throws {
        for accepted in [false, true] {
            for sendFails in [false, true] {
                let harness = try CallbackHarness()
                let login = harness.begin()
                defer { login.cancel() }
                await fulfillment(of: [harness.listener.started, harness.timer.started], timeout: 2)
                harness.listener.ready()
                let connection = CallbackConnectionFake(chunks: [callbackHeader(target: accepted ? "/auth/callback?state=s&code=c" : "/favicon.ico")])
                harness.listener.accept(connection)
                await fulfillment(of: [connection.sent], timeout: 2)
                XCTAssertEqual(connection.cancelCount, 0)
                XCTAssertNil(harness.result)
                connection.completeSend(failing: sendFails)
                await fulfillment(of: [connection.closed], timeout: 2)
                XCTAssertEqual(connection.cancelCount, 1)
                if accepted {
                    let code = try await login.value
                    XCTAssertEqual(code, "c")
                    let late = CallbackConnectionFake(chunks: [callbackHeader(target: "/auth/callback?state=s&code=late")])
                    harness.listener.accept(late)
                    await fulfillment(of: [late.closed], timeout: 2)
                    harness.listener.fail()
                    await harness.timer.expire()
                    XCTAssertEqual(harness.completionCount, 1)
                    if case .success(let result) = harness.result { XCTAssertEqual(result, "c") }
                    else { XCTFail("Late callback changed accepted result") }
                } else {
                    XCTAssertNil(harness.result)
                    login.cancel()
                    await assertLoginCancellation(login)
                }
            }
        }
        for timeout in [false, true] {
            let harness = try CallbackHarness()
            let login = harness.begin()
            defer { login.cancel() }
            await fulfillment(of: [harness.listener.started, harness.timer.started], timeout: 2)
            harness.listener.ready()
            let connection = CallbackConnectionFake(chunks: [callbackHeader()])
            harness.listener.accept(connection)
            await fulfillment(of: [connection.sent], timeout: 2)
            if timeout { await harness.timer.expire() } else { login.cancel() }
            if timeout { await assertLoginError(login, expected: .callbackTimedOut) }
            else { await assertLoginCancellation(login) }
            connection.completeSend()
            await fulfillment(of: [connection.closed], timeout: 2)
            await Task.yield()
            XCTAssertEqual(connection.cancelCount, 1)
            XCTAssertEqual(harness.completionCount, 1)
        }
    }
}

private func oldTokenCredentials() -> CodexCredentials {
    CodexCredentials(
        accessToken: "old-access", refreshToken: "r+/=", expiresAt: Date(timeIntervalSince1970: 900),
        accountID: "old", computeResidency: "us"
    )
}

private func requestToken(_ client: CodexOAuthTokenClient, refreshing: Bool) async throws -> CodexCredentials {
    if refreshing { return try await client.refresh(oldTokenCredentials()) }
    return try await client.exchange(
        code: "a+b &=%", redirectURI: URL(string: "http://localhost:1455/auth/callback")!, verifier: "v+/="
    )
}

private func callbackHeader(
    target: String = "/auth/callback?state=s&code=c",
    method: String = "GET", version: String = "HTTP/1.1", fields: String = "Host: localhost\r\n"
) -> Data {
    Data("\(method) \(target) \(version)\r\n\(fields)\r\n".utf8)
}

private func assertCallbackDecision(_ header: Data, code: String? = nil, status: Int? = nil, file: StaticString = #filePath, line: UInt = #line) {
    switch CodexCallbackParser.parse(header, expectedState: "s") {
    case .code(let value):
        XCTAssertNotNil(code, file: file, line: line)
        XCTAssertEqual(value, code, file: file, line: line)
    case .reject(let value):
        XCTAssertNotNil(status, file: file, line: line)
        XCTAssertEqual(value, status, file: file, line: line)
    case .providerError: XCTFail("Unexpected provider error", file: file, line: line)
    }
}

private func assertCompleteHeader(_ result: CodexCallbackHeaderResult, expected: Data, file: StaticString = #filePath, line: UInt = #line) {
    guard case .complete(let data) = result else {
        XCTFail("Expected complete header", file: file, line: line)
        return
    }
    XCTAssertEqual(data, expected, file: file, line: line)
}

private func assertRejectedHeader(_ result: CodexCallbackHeaderResult, file: StaticString = #filePath, line: UInt = #line) {
    if case .rejected = result {} else { XCTFail("Expected rejected header", file: file, line: line) }
}

@MainActor
private func assertSafeResponse(_ connection: CallbackConnectionFake, status: Int, excluded: [String], file: StaticString = #filePath, line: UInt = #line) {
    guard let response = connection.response, let text = String(data: response, encoding: .utf8) else {
        XCTFail("Expected UTF-8 HTTP response", file: file, line: line)
        return
    }
    XCTAssertTrue(text.hasPrefix("HTTP/1.1 \(status) "), file: file, line: line)
    XCTAssertTrue(text.contains("\r\n\r\n"), file: file, line: line)
    for value in excluded { XCTAssertFalse(text.contains(value), file: file, line: line) }
}

@MainActor
private func assertLoginError(_ task: Task<String, any Error>, expected: CodexAuthenticationError, file: StaticString = #filePath, line: UInt = #line) async {
    switch await task.result {
    case .success: XCTFail("Expected \(expected)", file: file, line: line)
    case .failure(let error): XCTAssertEqual(error as? CodexAuthenticationError, expected, file: file, line: line)
    }
}

@MainActor
private func assertLoginCancellation(_ task: Task<String, any Error>, file: StaticString = #filePath, line: UInt = #line) async {
    switch await task.result {
    case .success: XCTFail("Expected cancellation", file: file, line: line)
    case .failure(let error): XCTAssertTrue(error is CancellationError, file: file, line: line)
    }
}

private enum CallbackTermination: CaseIterable { case cancellation, timeout, listener, browser }
private enum CallbackFakeError: Error { case sendFailed }

@MainActor
private final class CallbackHarness {
    let listener = CallbackListenerFake()
    let timer = CallbackTimerFake()
    let opened = XCTestExpectation(description: "Browser opener invoked")
    private(set) var parameters: NWParameters?
    private(set) var port: NWEndpoint.Port?
    private(set) var openerCount = 0
    private(set) var completionCount = 0
    private(set) var result: Result<String, any Error>?
    private var server: CodexLoopbackCallbackServer!

    init() throws {
        server = try CodexLoopbackCallbackServer(makeListener: { [self] parameters, port in
            self.parameters = parameters
            self.port = port
            return listener
        }, sleep: { [timer] duration in try await timer.sleep(duration) })
    }

    func begin(openBrowser: Bool = true) -> Task<String, any Error> {
        Task { @MainActor in
            do {
                let code = try await server.waitForCode(expectedState: "s", openBrowser: {
                    self.openerCount += 1
                    if self.openerCount == 1 { self.opened.fulfill() }
                    return openBrowser
                })
                result = .success(code)
                completionCount += 1
                return code
            } catch {
                result = .failure(error)
                completionCount += 1
                throw error
            }
        }
    }
}

@MainActor
private final class CallbackListenerFake: CodexCallbackListener {
    let started = XCTestExpectation(description: "Listener started")
    private(set) var cancelCount = 0
    private var onReady: (@MainActor () -> Void)?
    private var onFailure: (@MainActor () -> Void)?
    private var onConnection: (@MainActor (any CodexCallbackConnection) -> Void)?

    func start(onReady: @escaping @MainActor () -> Void, onFailure: @escaping @MainActor () -> Void, onConnection: @escaping @MainActor (any CodexCallbackConnection) -> Void) {
        self.onReady = onReady
        self.onFailure = onFailure
        self.onConnection = onConnection
        started.fulfill()
    }
    func ready() { onReady?() }
    func fail() { onFailure?() }
    func accept(_ connection: CallbackConnectionFake) { onConnection?(connection) }
    func cancel() { cancelCount += 1 }
}

@MainActor
private final class CallbackConnectionFake: CodexCallbackConnection {
    let receiving = XCTestExpectation(description: "Connection receiving")
    let sent = XCTestExpectation(description: "Response send suspended")
    let closed = XCTestExpectation(description: "Connection closed")
    private(set) var response: Data?
    private(set) var cancelCount = 0
    private var chunks: [Data]
    private var didReceive = false
    private var receiveContinuation: CheckedContinuation<Data?, any Error>?
    private var sendContinuation: CheckedContinuation<Void, any Error>?

    init(chunks: [Data]) { self.chunks = chunks }

    func receive() async throws -> Data? {
        if !didReceive { didReceive = true; receiving.fulfill() }
        if !chunks.isEmpty { return chunks.removeFirst() }
        return try await withCheckedThrowingContinuation { receiveContinuation = $0 }
    }

    func send(_ response: Data) async throws {
        self.response = response
        try await withCheckedThrowingContinuation {
            sendContinuation = $0
            sent.fulfill()
        }
    }

    func completeSend(failing: Bool = false) {
        let continuation = sendContinuation
        sendContinuation = nil
        if failing { continuation?.resume(throwing: CallbackFakeError.sendFailed) }
        else { continuation?.resume() }
    }

    func cancel() {
        cancelCount += 1
        if cancelCount == 1 { closed.fulfill() }
        let continuation = receiveContinuation
        receiveContinuation = nil
        continuation?.resume(throwing: CancellationError())
    }
}

private actor CallbackTimerFake {
    nonisolated let started = XCTestExpectation(description: "Timeout armed")
    nonisolated let cancelled = XCTestExpectation(description: "Timeout cancelled")
    private(set) var durations: [Duration] = []
    private var waits: [UUID: CheckedContinuation<Void, any Error>] = [:]
    private var didCancel = false

    func sleep(_ duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { continuation in
                waits[id] = continuation
                durations.append(duration)
                if durations.count == 1 { started.fulfill() }
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    func expire() {
        let pending = Array(waits.values)
        waits.removeAll()
        for continuation in pending { continuation.resume() }
    }

    private func cancel(_ id: UUID) {
        waits.removeValue(forKey: id)?.resume(throwing: CancellationError())
        if !didCancel { didCancel = true; cancelled.fulfill() }
    }
}
