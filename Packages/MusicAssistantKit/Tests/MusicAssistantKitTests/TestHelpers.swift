import Foundation

@testable import MusicAssistantKit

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
