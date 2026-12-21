import Foundation

/// Command sent from the app to the server over the websocket.
public struct CommandMessage: Encodable, Sendable {
    public let messageId: String
    public let command: String
    public let args: [String: JSONValue]?

    enum CodingKeys: String, CodingKey {
        case messageId = "message_id"
        case command
        case args
    }

    public init(messageId: String, command: String, args: [String: JSONValue]? = nil) {
        self.messageId = messageId
        self.command = command
        self.args = args
    }
}

/// Server greeting, also served by `GET /info`.
public struct ServerInfo: Decodable, Sendable, Equatable {
    public let serverId: String
    public let serverVersion: String
    public let schemaVersion: Int
    public let minSupportedSchemaVersion: Int
    public let name: String?
    public let internalURL: String?
    public let baseURL: String?
    public let onboardDone: Bool?

    enum CodingKeys: String, CodingKey {
        case serverId = "server_id"
        case serverVersion = "server_version"
        case schemaVersion = "schema_version"
        case minSupportedSchemaVersion = "min_supported_schema_version"
        case name
        case internalURL = "internal_url"
        case baseURL = "base_url"
        case onboardDone = "onboard_done"
    }

    public init(
        serverId: String,
        serverVersion: String,
        schemaVersion: Int,
        minSupportedSchemaVersion: Int,
        name: String? = nil,
        internalURL: String? = nil,
        baseURL: String? = nil,
        onboardDone: Bool? = nil
    ) {
        self.serverId = serverId
        self.serverVersion = serverVersion
        self.schemaVersion = schemaVersion
        self.minSupportedSchemaVersion = minSupportedSchemaVersion
        self.name = name
        self.internalURL = internalURL
        self.baseURL = baseURL
        self.onboardDone = onboardDone
    }
}

/// Event types the app reacts to; unknown values decode to `.unknown`.
public enum MAEventType: String, Sendable, Equatable {
    case playerAdded = "player_added"
    case playerUpdated = "player_updated"
    case playerRemoved = "player_removed"
    case queueAdded = "queue_added"
    case queueUpdated = "queue_updated"
    case queueItemsUpdated = "queue_items_updated"
    case queueTimeUpdated = "queue_time_updated"
    case dashboardSessionsUpdated = "dashboard_sessions_updated"
    case coreStateUpdated = "core_state_updated"
    /// The set of loaded providers changed; `data` carries the new list.
    case providersUpdated = "providers_updated"
    /// Custom event from a provider (party/quiz game state, etc.); the concrete
    /// payload is provider-defined and carried in `data`.
    case providerEvent = "provider_event"
    case unknown
}

extension MAEventType: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = MAEventType(rawValue: raw) ?? .unknown
    }
}

/// Event pushed by the server: `{"event": ..., "object_id": ..., "data": ...}`.
public struct EventMessage: Decodable, Sendable {
    public let event: MAEventType
    public let objectId: String?
    public let data: JSONValue?

    enum CodingKeys: String, CodingKey {
        case event
        case objectId = "object_id"
        case data
    }

    public init(event: MAEventType, objectId: String? = nil, data: JSONValue? = nil) {
        self.event = event
        self.objectId = objectId
        self.data = data
    }
}

/// Error result for a command (`error_code` + optional human readable details).
public struct MAApiError: Error, Sendable, Equatable {
    /// Well-known server error codes (music_assistant_models.errors).
    public enum Code {
        public static let invalidCommand = 12
        public static let authenticationRequired = 20
        public static let insufficientPermissions = 22
        public static let invalidToken = 23
    }

    public let errorCode: Int
    public let details: String?

    public init(errorCode: Int, details: String?) {
        self.errorCode = errorCode
        self.details = details
    }
}

/// A message received from the server, classified per the envelope contract.
public enum IncomingMessage: Sendable {
    case serverInfo(ServerInfo)
    case event(EventMessage)
    case success(messageId: String, result: JSONValue, partial: Bool, raw: Data)
    case error(messageId: String, error: MAApiError)
    /// Anything unclassifiable — ignored for forward compatibility.
    case unknown

    /// Classify raw wire text the same way the reference client does:
    /// `event` key → event; `server_id`+`server_version` → greeting;
    /// `error_code` → error result; `message_id` → success result.
    public static func parse(_ text: String) -> IncomingMessage {
        guard let data = text.data(using: .utf8) else { return .unknown }
        let decoder = JSONDecoder()
        guard let probe = try? decoder.decode(ProbeKeys.self, from: data) else {
            return .unknown
        }
        if probe.event != nil {
            guard let event = try? decoder.decode(EventMessage.self, from: data) else {
                return .unknown
            }
            return .event(event)
        }
        if probe.serverId != nil, probe.serverVersion != nil {
            guard let info = try? decoder.decode(ServerInfo.self, from: data) else {
                return .unknown
            }
            return .serverInfo(info)
        }
        guard let messageId = probe.messageId?.stringified else { return .unknown }
        if let errorCode = probe.errorCode {
            return .error(
                messageId: messageId,
                error: MAApiError(errorCode: errorCode, details: probe.details)
            )
        }
        let result = (try? decoder.decode(ResultOnly.self, from: data))?.result ?? .null
        return .success(
            messageId: messageId,
            result: result,
            partial: probe.partial ?? false,
            raw: data
        )
    }

    private struct ProbeKeys: Decodable {
        let event: String?
        let serverId: String?
        let serverVersion: String?
        let messageId: StringOrInt?
        let errorCode: Int?
        let details: String?
        let partial: Bool?

        enum CodingKeys: String, CodingKey {
            case event
            case serverId = "server_id"
            case serverVersion = "server_version"
            case messageId = "message_id"
            case errorCode = "error_code"
            case details
            case partial
        }
    }

    private struct ResultOnly: Decodable {
        let result: JSONValue?
    }
}

/// `message_id` is a string on the wire, but tolerate integer ids.
struct StringOrInt: Decodable {
    let stringified: String

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            stringified = string
        } else if let int = try? container.decode(Int.self) {
            stringified = String(int)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container, debugDescription: "message_id must be string or int"
            )
        }
    }
}

/// Decodes just the `result` field of a success message into a typed model.
public struct ResultEnvelope<T: Decodable>: Decodable {
    public let result: T
}

extension EventMessage {
    /// Decode the event payload into a typed model via a tolerant JSON round-trip.
    public func decodeData<T: Decodable>() -> T? {
        guard let data else { return nil }
        guard let encoded = try? JSONEncoder().encode(data) else { return nil }
        return try? JSONDecoder().decode(T.self, from: encoded)
    }
}
