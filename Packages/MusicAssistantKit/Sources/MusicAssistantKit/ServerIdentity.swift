import Foundation

/// Minimal HTTP GET abstraction so the /info probe is testable offline.
public protocol HTTPGetting: Sendable {
    func get(_ url: URL) async throws -> Data
}

/// Production `HTTPGetting` over URLSession.
public struct URLSessionHTTPGetter: HTTPGetting {
    let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 10
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw MAServerProbeError.httpStatus(http.statusCode)
        }
        return data
    }
}

/// Failures of the `GET /info` server identity probe.
public enum MAServerProbeError: Error, Sendable, Equatable {
    case httpStatus(Int)
    case invalidResponse
}

/// Schema versions this app implements and requires.
public enum AppSchema {
    /// The API schema version this app was developed against.
    public static let target = 38
    /// Oldest server schema the app supports (needs the full auth/join-code
    /// system and internal_url in server info; MA 2.10).
    public static let minimumServer = 32
    /// Oldest server schema with the sign-in that a user approves on another device.
    public static let deviceSignIn = 147
}

/// Outcome of gating a server's schema range against this package's.
public enum ServerCompatibility: Sendable, Equatable {
    case compatible
    case serverTooOld(serverSchema: Int, required: Int)
    case appTooOld(serverMinimum: Int, appSchema: Int)

    /// Gate a server against the schema range this package implements.
    public static func check(_ info: ServerInfo) -> ServerCompatibility {
        if info.schemaVersion < AppSchema.minimumServer {
            return .serverTooOld(serverSchema: info.schemaVersion, required: AppSchema.minimumServer)
        }
        if info.minSupportedSchemaVersion > AppSchema.target {
            return .appTooOld(
                serverMinimum: info.minSupportedSchemaVersion, appSchema: AppSchema.target
            )
        }
        return .compatible
    }
}

/// Resolves a server's identity via the unauthenticated `GET <origin>/info` probe.
public struct ServerIdentityProbe: Sendable {
    let http: any HTTPGetting

    /// Create a probe; tests inject a scripted `HTTPGetting`.
    public init(http: any HTTPGetting = URLSessionHTTPGetter()) {
        self.http = http
    }

    /// Fetch and decode `GET <origin>/info`.
    public func probe(origin: URL) async throws -> ServerInfo {
        let infoURL = origin.appendingPathComponent("info")
        let data = try await http.get(infoURL)
        do {
            return try JSONDecoder().decode(ServerInfo.self, from: data)
        } catch {
            throw MAServerProbeError.invalidResponse
        }
    }
}
