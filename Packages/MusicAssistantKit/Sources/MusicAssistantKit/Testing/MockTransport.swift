import Foundation

/// One scripted transport connection for tests and previews: records what the
/// client sends and lets the test (or an auto-responder) push replies and
/// events, or drop the connection to exercise reconnect paths.
public final class MockConnection: MATransportConnection, @unchecked Sendable {
    public let messages: AsyncThrowingStream<String, Error>
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private let lock = NSLock()
    private var sentMessages: [String] = []
    private var closed = false
    private var responder: (@Sendable (String, MockConnection) -> Void)?

    /// Create a connection; `greeting` (typically a server-info JSON payload)
    /// is queued for delivery as the first incoming message.
    public init(greeting: String? = nil) {
        var storedContinuation: AsyncThrowingStream<String, Error>.Continuation!
        self.messages = AsyncThrowingStream { storedContinuation = $0 }
        self.continuation = storedContinuation
        if let greeting {
            continuation.yield(greeting)
        }
    }

    /// Everything the client has sent over this connection, in order.
    public var sent: [String] {
        lock.withLock { sentMessages }
    }

    /// Whether the client closed this connection.
    public var isClosed: Bool {
        lock.withLock { closed }
    }

    /// Install a handler invoked for every text the client sends; use it to
    /// script replies (push results/events back through the connection).
    public func onSend(_ handler: @escaping @Sendable (String, MockConnection) -> Void) {
        lock.withLock { responder = handler }
    }

    /// Deliver a raw incoming message to the client.
    public func push(_ text: String) {
        continuation.yield(text)
    }

    /// Terminate the connection, optionally with a transport error.
    public func drop(error: Error? = nil) {
        if let error {
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
    }

    public func send(text: String) async throws {
        let handler = lock.withLock { () -> (@Sendable (String, MockConnection) -> Void)? in
            sentMessages.append(text)
            return responder
        }
        handler?(text, self)
    }

    public func close() async {
        lock.withLock { closed = true }
        continuation.finish()
    }
}

/// Scripted transport factory: each `open` hands out the next queued
/// connection; opening beyond the script fails like an unreachable server.
public final class MockTransport: MATransportConnecting, @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [MockConnection]
    private var opened = 0

    public init(connections: [MockConnection]) {
        self.connections = connections
    }

    /// Number of connection attempts made so far.
    public var openCount: Int {
        lock.withLock { opened }
    }

    public func open(url: URL) async throws -> any MATransportConnection {
        try lock.withLock {
            opened += 1
            guard !connections.isEmpty else {
                throw MATransportError.connectionClosed
            }
            return connections.removeFirst()
        }
    }
}

/// Decoded view of an outgoing CommandMessage, for scripting mock replies.
public struct SentCommand: Decodable, Sendable {
    public let messageId: String
    public let command: String
    public let args: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case messageId = "message_id"
        case command
        case args
    }

    /// Parse a sent wire payload; nil when it is not a command message.
    public static func parse(_ text: String) -> SentCommand? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SentCommand.self, from: data)
    }
}

/// Builders for wire-shaped mock replies.
public enum MockReplies {
    /// A SuccessResultMessage payload for the given correlation id.
    public static func success(messageId: String, resultJSON: String) -> String {
        "{\"message_id\":\"\(messageId)\",\"result\":\(resultJSON),\"partial\":false}"
    }

    /// An ErrorResultMessage payload for the given correlation id.
    public static func error(messageId: String, code: Int, details: String) -> String {
        "{\"message_id\":\"\(messageId)\",\"error_code\":\(code),\"details\":\"\(details)\"}"
    }
}
