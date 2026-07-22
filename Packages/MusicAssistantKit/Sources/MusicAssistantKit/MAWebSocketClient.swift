import Foundation

/// Sends correlated commands over an established connection.
public protocol MACommandSending: Sendable {
    func rawRequest(_ command: String, args: [String: JSONValue]?) async throws -> JSONValue
}

extension MACommandSending {
    /// Typed request: decodes the success result into a Decodable model.
    public func request<T: Decodable & Sendable>(
        _ command: String, args: [String: JSONValue]? = nil, as type: T.Type
    ) async throws -> T {
        let result = try await rawRequest(command, args: args)
        let data = try JSONEncoder().encode(result)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Client-side connection errors.
public enum MAClientError: Error, Sendable, Equatable {
    case notConnected
    case greetingTimeout
    case invalidGreeting
}

/// One live websocket connection to a Music Assistant server:
/// greeting, correlated command/result exchange and event delivery.
/// A client handles a single physical connection; reconnects create a new client.
public actor MAWebSocketClient: MACommandSending {
    private let transport: any MATransportConnecting
    private let greetingTimeout: TimeInterval

    private var connection: (any MATransportConnection)?
    private var pumpTask: Task<Void, Never>?
    private var serverInfo: ServerInfo?

    private var nextMessageId = 1
    private var pending: [String: CheckedContinuation<JSONValue, Error>] = [:]
    /// Accumulated chunks for partial (chunked) list results, keyed by message id.
    private var partialResults: [String: [JSONValue]] = [:]

    private var eventContinuations: [UUID: AsyncStream<EventMessage>.Continuation] = [:]
    private var closeContinuations: [CheckedContinuation<Void, Never>] = []
    private var isClosed = false
    private var greetingContinuation: CheckedContinuation<ServerInfo, Error>?

    /// Create a client for a single connection attempt.
    public init(
        transport: any MATransportConnecting = URLSessionWebSocketTransport(),
        greetingTimeout: TimeInterval = 10
    ) {
        self.transport = transport
        self.greetingTimeout = greetingTimeout
    }

    /// Connect to `<origin>/ws` and wait for the server info greeting.
    @discardableResult
    public func connect(origin: URL) async throws -> ServerInfo {
        precondition(connection == nil, "client instances are single-use")
        guard let wsURL = Self.websocketURL(origin: origin) else {
            throw MATransportError.invalidURL
        }
        let connection = try await transport.open(url: wsURL)
        self.connection = connection
        startPump(connection: connection)

        let timeout = greetingTimeout
        do {
            return try await withThrowingTaskGroup(of: ServerInfo.self) { group in
                group.addTask {
                    try await withCheckedThrowingContinuation { continuation in
                        Task { await self.storeGreetingContinuation(continuation) }
                    }
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                    throw MAClientError.greetingTimeout
                }
                guard let first = try await group.next() else {
                    throw MAClientError.greetingTimeout
                }
                group.cancelAll()
                return first
            }
        } catch {
            abortGreetingWait(with: error)
            await close()
            throw error
        }
    }

    /// The greeting received on connect, if any.
    public func currentServerInfo() -> ServerInfo? {
        serverInfo
    }

    /// Send a command and await its (correlated) result.
    public func rawRequest(_ command: String, args: [String: JSONValue]? = nil) async throws
        -> JSONValue
    {
        guard let connection, !isClosed else { throw MAClientError.notConnected }
        let messageId = String(nextMessageId)
        nextMessageId += 1
        let message = CommandMessage(messageId: messageId, command: command, args: args)
        let payload = try JSONEncoder().encode(message)
        guard let text = String(data: payload, encoding: .utf8) else {
            throw MATransportError.invalidURL
        }
        return try await withCheckedThrowingContinuation { continuation in
            pending[messageId] = continuation
            Task {
                do {
                    try await connection.send(text: text)
                } catch {
                    self.failPending(messageId: messageId, error: error)
                }
            }
        }
    }

    /// Subscribe to server events. Multiple subscribers are supported; each
    /// receives every event from subscription time onward.
    public func events() -> AsyncStream<EventMessage> {
        let id = UUID()
        return AsyncStream { continuation in
            if isClosed {
                continuation.finish()
                return
            }
            eventContinuations[id] = continuation
            continuation.onTermination = { _ in
                Task { await self.removeEventContinuation(id) }
            }
        }
    }

    /// Suspends until the connection is closed (cleanly or with a failure).
    public func waitUntilClosed() async {
        if isClosed { return }
        await withCheckedContinuation { continuation in
            if isClosed {
                continuation.resume()
            } else {
                closeContinuations.append(continuation)
            }
        }
    }

    /// Close the connection; pending requests fail, event streams finish.
    public func close() async {
        let connection = self.connection
        handleClosed()
        await connection?.close()
    }

    static func websocketURL(origin: URL) -> URL? {
        guard var components = URLComponents(url: origin, resolvingAgainstBaseURL: false) else {
            return nil
        }
        switch components.scheme?.lowercased() {
        case "http": components.scheme = "ws"
        case "https": components.scheme = "wss"
        case "ws", "wss": break
        default: return nil
        }
        var path = components.path
        if path.hasSuffix("/") { path.removeLast() }
        components.path = path + "/ws"
        return components.url
    }

    // MARK: - Private

    private func startPump(connection: any MATransportConnection) {
        pumpTask = Task {
            do {
                for try await text in connection.messages {
                    self.handleIncoming(text)
                }
            } catch {
                // stream failure falls through to closure handling below
            }
            self.handleClosed()
        }
    }

    private func storeGreetingContinuation(
        _ continuation: CheckedContinuation<ServerInfo, Error>
    ) {
        if let serverInfo {
            continuation.resume(returning: serverInfo)
            return
        }
        if isClosed {
            continuation.resume(throwing: MATransportError.connectionClosed)
            return
        }
        greetingContinuation = continuation
    }

    private func handleIncoming(_ text: String) {
        switch IncomingMessage.parse(text) {
        case .serverInfo(let info):
            serverInfo = info
            if let continuation = greetingContinuation {
                greetingContinuation = nil
                continuation.resume(returning: info)
            }
        case .event(let event):
            for continuation in eventContinuations.values {
                continuation.yield(event)
            }
        case .success(let messageId, let result, let partial, _):
            if partial {
                partialResults[messageId, default: []].append(result)
                return
            }
            guard let continuation = pending.removeValue(forKey: messageId) else { return }
            if let chunks = partialResults.removeValue(forKey: messageId) {
                continuation.resume(returning: Self.combine(chunks: chunks, final: result))
            } else {
                continuation.resume(returning: result)
            }
        case .error(let messageId, let error):
            partialResults.removeValue(forKey: messageId)
            guard let continuation = pending.removeValue(forKey: messageId) else { return }
            continuation.resume(throwing: error)
        case .unknown:
            break
        }
    }

    /// Merge chunked array results with the final chunk into one array.
    private static func combine(chunks: [JSONValue], final: JSONValue) -> JSONValue {
        var items: [JSONValue] = []
        for chunk in chunks {
            items.append(contentsOf: chunk.arrayValue ?? [chunk])
        }
        items.append(contentsOf: final.arrayValue ?? [final])
        return .array(items)
    }

    private func failPending(messageId: String, error: Error) {
        guard let continuation = pending.removeValue(forKey: messageId) else { return }
        partialResults.removeValue(forKey: messageId)
        continuation.resume(throwing: error)
    }

    private func handleClosed() {
        guard !isClosed else { return }
        isClosed = true
        pumpTask?.cancel()
        pumpTask = nil
        if let continuation = greetingContinuation {
            greetingContinuation = nil
            continuation.resume(throwing: MATransportError.connectionClosed)
        }
        for continuation in pending.values {
            continuation.resume(throwing: MATransportError.connectionClosed)
        }
        pending.removeAll()
        partialResults.removeAll()
        for continuation in eventContinuations.values {
            continuation.finish()
        }
        eventContinuations.removeAll()
        for continuation in closeContinuations {
            continuation.resume()
        }
        closeContinuations.removeAll()
    }

    private func removeEventContinuation(_ id: UUID) {
        eventContinuations.removeValue(forKey: id)
    }

    private func abortGreetingWait(with error: Error) {
        guard let continuation = greetingContinuation else { return }
        greetingContinuation = nil
        continuation.resume(throwing: error)
    }
}
