import Foundation

@testable import MusicAssistant

/// One scripted connection: records what the client sends and lets the test
/// (or an auto-responder) push replies and events, or drop the connection.
final class MockConnection: MATransportConnection, @unchecked Sendable {
    let messages: AsyncThrowingStream<String, Error>
    private let continuation: AsyncThrowingStream<String, Error>.Continuation
    private let lock = NSLock()
    private var sentMessages: [String] = []
    /// Called for every text the client sends; use to script replies.
    private var responder: (@Sendable (String, MockConnection) -> Void)?
    /// Greeting pushed automatically when the pump starts reading.
    init(greeting: String? = nil) {
        var storedContinuation: AsyncThrowingStream<String, Error>.Continuation!
        self.messages = AsyncThrowingStream { storedContinuation = $0 }
        self.continuation = storedContinuation
        if let greeting {
            continuation.yield(greeting)
        }
    }

    var sent: [String] {
        lock.withLock { sentMessages }
    }

    func onSend(_ handler: @escaping @Sendable (String, MockConnection) -> Void) {
        lock.withLock { responder = handler }
    }

    func push(_ text: String) {
        continuation.yield(text)
    }

    func drop(error: Error? = nil) {
        if let error {
            continuation.finish(throwing: error)
        } else {
            continuation.finish()
        }
    }

    func send(text: String) async throws {
        let handler = lock.withLock { () -> (@Sendable (String, MockConnection) -> Void)? in
            sentMessages.append(text)
            return responder
        }
        handler?(text, self)
    }

    func close() async {
        continuation.finish()
    }
}

/// Scripted transport factory: each open() hands out the next connection.
final class MockTransport: MATransportConnecting, @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [MockConnection]
    private var opened = 0

    init(connections: [MockConnection]) {
        self.connections = connections
    }

    var openCount: Int {
        lock.withLock { opened }
    }

    func open(url: URL) async throws -> any MATransportConnection {
        try lock.withLock {
            opened += 1
            guard !connections.isEmpty else {
                throw MATransportError.connectionClosed
            }
            return connections.removeFirst()
        }
    }
}

/// Minimal decode of an outgoing CommandMessage for scripting replies.
struct SentCommand: Decodable {
    let messageId: String
    let command: String
    let args: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case messageId = "message_id"
        case command
        case args
    }

    static func parse(_ text: String) -> SentCommand? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SentCommand.self, from: data)
    }
}

/// Auto-responder helpers shared by client/session tests.
enum Responder {
    static func success(messageId: String, resultJSON: String) -> String {
        "{\"message_id\":\"\(messageId)\",\"result\":\(resultJSON),\"partial\":false}"
    }

    static func error(messageId: String, code: Int, details: String) -> String {
        "{\"message_id\":\"\(messageId)\",\"error_code\":\(code),\"details\":\"\(details)\"}"
    }

    /// Standard handler answering auth and list commands like a healthy server.
    static func healthyServer(
        playersJSON: String = "[\(Fixtures.playerJSON())]",
        queuesJSON: String = "[\(Fixtures.playerQueueJSON())]",
        sessionsJSON: String? = nil
    ) -> @Sendable (String, MockConnection) -> Void {
        { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            switch command.command {
            case "auth":
                connection.push(
                    success(
                        messageId: command.messageId,
                        resultJSON:
                            "{\"authenticated\":true,\"user\":{\"user_id\":\"u1\",\"username\":\"marcel\",\"role\":\"admin\"}}"
                    )
                )
            case "players/all":
                connection.push(success(messageId: command.messageId, resultJSON: playersJSON))
            case "player_queues/all":
                connection.push(success(messageId: command.messageId, resultJSON: queuesJSON))
            case "dashboard/sessions":
                if let sessionsJSON {
                    connection.push(
                        success(messageId: command.messageId, resultJSON: sessionsJSON)
                    )
                } else {
                    connection.push(
                        error(
                            messageId: command.messageId, code: 12,
                            details: "Invalid command: dashboard/sessions"
                        )
                    )
                }
            default:
                connection.push(
                    error(messageId: command.messageId, code: 12, details: "Invalid command")
                )
            }
        }
    }
}

/// In-memory MACommandSending stub for auth-selection tests.
final class ScriptedCommandConnection: MACommandSending, @unchecked Sendable {
    struct Call: Equatable {
        let command: String
        let args: [String: JSONValue]?
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private let handler: @Sendable (String, [String: JSONValue]?) throws -> JSONValue

    init(handler: @escaping @Sendable (String, [String: JSONValue]?) throws -> JSONValue) {
        self.handler = handler
    }

    var calls: [Call] {
        lock.withLock { recorded }
    }

    func calls(for command: String) -> [Call] {
        calls.filter { $0.command == command }
    }

    func rawRequest(_ command: String, args: [String: JSONValue]?) async throws -> JSONValue {
        lock.withLock { recorded.append(Call(command: command, args: args)) }
        return try handler(command, args)
    }
}
