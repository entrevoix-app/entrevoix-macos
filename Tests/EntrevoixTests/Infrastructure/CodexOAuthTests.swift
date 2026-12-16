import Foundation
import Network
import XCTest
import EntrevoixFFI
@testable import Entrevoix

final class CodexOAuthTests: XCTestCase {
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
        await assertLoginError(rejectedLogin, expected: .CallbackRejected)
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
        await assertLoginError(failedLogin, expected: .CallbackServerUnavailable)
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
            case .timeout: await assertLoginError(login, expected: .CallbackTimedOut)
            case .listener: await assertLoginError(login, expected: .CallbackServerUnavailable)
            case .browser: await assertLoginError(login, expected: .BrowserCouldNotOpen)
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
            if timeout { await assertLoginError(login, expected: .CallbackTimedOut) }
            else { await assertLoginCancellation(login) }
            connection.completeSend()
            await fulfillment(of: [connection.closed], timeout: 2)
            await Task.yield()
            XCTAssertEqual(connection.cancelCount, 1)
            XCTAssertEqual(harness.completionCount, 1)
        }
    }
}

private func callbackHeader(
    target: String = "/auth/callback?state=s&code=c",
    method: String = "GET", version: String = "HTTP/1.1", fields: String = "Host: localhost\r\n"
) -> Data {
    Data("\(method) \(target) \(version)\r\n\(fields)\r\n".utf8)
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
private func assertLoginError(_ task: Task<String, any Error>, expected: CodexAuthorizationFailure, file: StaticString = #filePath, line: UInt = #line) async {
    switch await task.result {
    case .success: XCTFail("Expected \(expected)", file: file, line: line)
    case .failure(let error): XCTAssertEqual(error as? CodexAuthorizationFailure, expected, file: file, line: line)
    }
}

@MainActor
private func assertLoginCancellation(_ task: Task<String, any Error>, file: StaticString = #filePath, line: UInt = #line) async {
    switch await task.result {
    case .success: XCTFail("Expected cancellation", file: file, line: line)
    case .failure(let error): XCTAssertEqual(error as? CodexAuthorizationFailure, .Cancelled, file: file, line: line)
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
