import Foundation
import os

/// Structured logger with the contract's redaction rules applied to every
/// message: viewer codes, tokens and full target URLs never reach the log.
public struct Log: Sendable {
    public static let app = Log(category: "app")
    public static let network = Log(category: "network")
    public static let auth = Log(category: "auth")
    public static let dashboard = Log(category: "dashboard")
    public static let discovery = Log(category: "discovery")

    private let logger: Logger

    public init(subsystem: String = "io.music-assistant.tvos", category: String) {
        self.logger = Logger(subsystem: subsystem, category: category)
    }

    public func debug(_ message: String) {
        logger.debug("\(Self.sanitize(message), privacy: .public)")
    }

    public func info(_ message: String) {
        logger.info("\(Self.sanitize(message), privacy: .public)")
    }

    public func warning(_ message: String) {
        logger.warning("\(Self.sanitize(message), privacy: .public)")
    }

    public func error(_ message: String) {
        logger.error("\(Self.sanitize(message), privacy: .public)")
    }

    /// Redaction applied to every logged line, defense in depth against
    /// accidentally interpolated secrets.
    static func sanitize(_ message: String) -> String {
        LaunchIntentRedaction.redact(message)
    }
}
