import Foundation

/// A single established message-oriented connection (one websocket).
public protocol MATransportConnection: Sendable {
    /// Incoming text messages; finishes on clean close, throws on failure.
    /// Must only be consumed once.
    var messages: AsyncThrowingStream<String, Error> { get }
    func send(text: String) async throws
    func close() async
}

/// Opens transport connections; abstracted so tests can script a connection.
public protocol MATransportConnecting: Sendable {
    func open(url: URL) async throws -> any MATransportConnection
}

/// Transport-level connection errors.
public enum MATransportError: Error, Sendable, Equatable {
    case invalidURL
    case connectionClosed
    case timeout
}

/// Production transport over URLSessionWebSocketTask.
public struct URLSessionWebSocketTransport: MATransportConnecting {
    let session: URLSession

    /// Create a transport backed by the given URLSession.
    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// Open a websocket to the given ws(s) URL.
    public func open(url: URL) async throws -> any MATransportConnection {
        let task = session.webSocketTask(with: url)
        task.resume()
        return WebSocketConnection(task: task)
    }
}

final class WebSocketConnection: MATransportConnection, Sendable {
    private let task: URLSessionWebSocketTask
    let messages: AsyncThrowingStream<String, Error>

    init(task: URLSessionWebSocketTask) {
        self.task = task
        self.messages = AsyncThrowingStream { continuation in
            let receiveTask = Task {
                do {
                    while !Task.isCancelled {
                        let message = try await task.receive()
                        switch message {
                        case .string(let text):
                            continuation.yield(text)
                        case .data(let data):
                            if let text = String(data: data, encoding: .utf8) {
                                continuation.yield(text)
                            }
                        @unknown default:
                            break
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                receiveTask.cancel()
                task.cancel(with: .normalClosure, reason: nil)
            }
        }
    }

    func send(text: String) async throws {
        try await task.send(.string(text))
    }

    func close() async {
        task.cancel(with: .normalClosure, reason: nil)
    }
}
