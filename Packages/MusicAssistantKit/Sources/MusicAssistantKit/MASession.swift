import Foundation

/// How a session authenticated: with a stored durable token or a
/// session-scoped guest token.
public enum AuthMode: String, Sendable, Equatable {
    case durable
    case guest
}

/// Result of a successful authentication on a connection.
public struct AuthOutcome: Sendable, Equatable {
    public let mode: AuthMode
    /// The token the session authenticated with; needed for same-origin
    /// artwork requests. Never log this.
    public let token: String
    public let user: MAUser?

    public init(mode: AuthMode, token: String, user: MAUser? = nil) {
        self.mode = mode
        self.token = token
        self.user = user
    }
}

/// Thrown by an authenticator when authentication can never succeed for this
/// session (failed guest exchange, no credentials). Stops the reconnect loop.
public struct MAAuthPermanentError: Error, Sendable, Equatable {
    public let reason: String

    public init(reason: String) {
        self.reason = reason
    }
}

/// Authenticates a freshly connected socket (sends `auth` and related commands).
public protocol MAAuthenticating: Sendable {
    func authenticate(
        connection: any MACommandSending, serverInfo: ServerInfo
    ) async throws -> AuthOutcome
}

/// Lifecycle updates emitted by `MASession.statuses()`.
public enum MASessionStatus: Sendable {
    case connecting(attempt: Int)
    case connected(serverInfo: ServerInfo, auth: AuthOutcome)
    case reconnecting(attempt: Int, delay: TimeInterval)
    case stopped(MASessionStopReason)
}

/// Why a session ended: an explicit `stop()` or a permanent auth failure.
public enum MASessionStopReason: Sendable, Equatable {
    case requested
    case authFailed(String)
}

/// A managed connection to one MA server: connects, authenticates, runs the
/// snapshot hook, then delivers events — and repeats with bounded exponential
/// backoff whenever the socket drops. Events observed while a snapshot is in
/// progress are dropped; the snapshot itself is authoritative.
public actor MASession: MACommandSending {
    /// The server's clock, estimated while connected and kept across reconnects.
    public nonisolated let clock = ServerClock()

    private let origin: URL
    private let transport: any MATransportConnecting
    private let authenticator: any MAAuthenticating
    private let backoff: BackoffPolicy
    /// Injected for tests; production sleeps with Task.sleep.
    private let sleeper: @Sendable (TimeInterval) async throws -> Void
    private let backoffDelay: @Sendable (Int) -> TimeInterval
    /// Runs after every successful (re)connect+auth, before events are delivered.
    private let snapshotHook: @Sendable (any MACommandSending, ServerInfo) async -> Void

    private var client: MAWebSocketClient?
    private var runTask: Task<Void, Never>?
    private var stopped = false

    private var statusContinuations: [UUID: AsyncStream<MASessionStatus>.Continuation] = [:]
    private var eventContinuations: [UUID: AsyncStream<EventMessage>.Continuation] = [:]

    /// Create a managed session.
    ///
    /// - Parameters:
    ///   - origin: the server origin (http/https base URL).
    ///   - transport: connection factory; tests inject a mock.
    ///   - authenticator: credential selection run after every (re)connect.
    ///   - backoff: reconnect delay policy.
    ///   - sleeper: delay primitive, injectable for tests.
    ///   - backoffDelay: delay function override, injectable for tests.
    ///   - snapshotHook: runs after auth, before events are delivered.
    public init(
        origin: URL,
        transport: any MATransportConnecting = URLSessionWebSocketTransport(),
        authenticator: any MAAuthenticating,
        backoff: BackoffPolicy = .reconnect,
        sleeper: @escaping @Sendable (TimeInterval) async throws -> Void = {
            try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000))
        },
        backoffDelay: (@Sendable (Int) -> TimeInterval)? = nil,
        snapshotHook: @escaping @Sendable (any MACommandSending, ServerInfo) async -> Void = {
            _, _ in
        }
    ) {
        self.origin = origin
        self.transport = transport
        self.authenticator = authenticator
        self.backoff = backoff
        self.sleeper = sleeper
        self.backoffDelay = backoffDelay ?? { backoff.delay(forAttempt: $0) }
        self.snapshotHook = snapshotHook
    }

    /// Start the connect/reconnect loop (idempotent).
    public func start() {
        guard runTask == nil, !stopped else { return }
        runTask = Task { await run() }
    }

    /// Stop permanently: closes the connection and finishes all streams.
    public func stop() async {
        guard !stopped else { return }
        stopped = true
        let client = self.client
        self.client = nil
        await client?.close()
        emit(status: .stopped(.requested))
        finishStreams()
    }

    /// Send a command over the current connection.
    /// Throws `MAClientError.notConnected` while disconnected.
    public func rawRequest(_ command: String, args: [String: JSONValue]? = nil) async throws
        -> JSONValue
    {
        guard let client else { throw MAClientError.notConnected }
        return try await client.rawRequest(command, args: args)
    }

    /// Subscribe to session lifecycle updates.
    public func statuses() -> AsyncStream<MASessionStatus> {
        let id = UUID()
        return AsyncStream { continuation in
            if stopped {
                continuation.finish()
                return
            }
            statusContinuations[id] = continuation
            continuation.onTermination = { _ in
                Task { await self.removeStatusContinuation(id) }
            }
        }
    }

    /// Events forwarded from the live connection. Delivery starts only after
    /// the post-connect snapshot hook has completed.
    public func events() -> AsyncStream<EventMessage> {
        let id = UUID()
        return AsyncStream { continuation in
            if stopped {
                continuation.finish()
                return
            }
            eventContinuations[id] = continuation
            continuation.onTermination = { _ in
                Task { await self.removeEventContinuation(id) }
            }
        }
    }

    // MARK: - Private

    private func run() async {
        defer { clock.stop() }
        var attempt = 0
        while !stopped {
            emit(status: .connecting(attempt: attempt))
            let client = MAWebSocketClient(transport: transport)
            do {
                let info = try await client.connect(origin: origin)
                // `time` needs no sign-in, so the first estimate usually lands before the snapshot.
                clock.start { try await client.request("time", as: Double.self) }
                let auth = try await authenticator.authenticate(
                    connection: client, serverInfo: info
                )
                // A stop during authentication must not reach the snapshot hook.
                if stopped {
                    await client.close()
                    return
                }
                self.client = client
                await snapshotHook(client, info)
                if stopped {
                    await client.close()
                    return
                }
                // Subscribing after the snapshot hook intentionally drops events
                // that raced the snapshot; the snapshot supersedes them. The
                // subscription exists before .connected is emitted so nothing
                // sent after that status can be missed.
                let events = await client.events()
                emit(status: .connected(serverInfo: info, auth: auth))
                attempt = 0
                let forwardTask = Task {
                    for await event in events {
                        self.forward(event: event)
                    }
                }
                await client.waitUntilClosed()
                forwardTask.cancel()
                self.client = nil
            } catch let error as MAAuthPermanentError {
                await client.close()
                self.client = nil
                stopped = true
                emit(status: .stopped(.authFailed(error.reason)))
                finishStreams()
                return
            } catch {
                await client.close()
                self.client = nil
            }
            clock.stop()
            if stopped { return }
            let delay = backoffDelay(attempt)
            emit(status: .reconnecting(attempt: attempt, delay: delay))
            attempt += 1
            do {
                try await sleeper(delay)
            } catch {
                return
            }
        }
    }

    private func forward(event: EventMessage) {
        for continuation in eventContinuations.values {
            continuation.yield(event)
        }
    }

    private func emit(status: MASessionStatus) {
        for continuation in statusContinuations.values {
            continuation.yield(status)
        }
    }

    private func finishStreams() {
        for continuation in statusContinuations.values {
            continuation.finish()
        }
        statusContinuations.removeAll()
        for continuation in eventContinuations.values {
            continuation.finish()
        }
        eventContinuations.removeAll()
        runTask?.cancel()
        runTask = nil
    }

    private func removeStatusContinuation(_ id: UUID) {
        statusContinuations.removeValue(forKey: id)
    }

    private func removeEventContinuation(_ id: UUID) {
        eventContinuations.removeValue(forKey: id)
    }
}
