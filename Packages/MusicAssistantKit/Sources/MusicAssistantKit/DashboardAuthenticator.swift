import Foundation

/// Implements the contract's credential selection for dashboard sessions:
/// a stored durable token that authenticates wins; otherwise the launch URI's
/// one-time viewer code is exchanged for a guest token. Guest tokens live only
/// in this object's memory, i.e. they are scoped to the dashboard session.
public actor DashboardAuthenticator: MAAuthenticating {
    private let tokenStore: any TokenStore
    private let viewerCode: String?
    private var cachedGuestToken: String?
    /// The exchange is one-time: never retried after a definitive server answer.
    private var exchangeAttempted = false

    /// Create an authenticator for one dashboard session.
    ///
    /// - Parameters:
    ///   - tokenStore: durable token storage keyed by server id.
    ///   - viewerCode: the launch URI's one-time viewer join code, if any.
    public init(tokenStore: any TokenStore, viewerCode: String?) {
        self.tokenStore = tokenStore
        self.viewerCode = viewerCode
    }

    /// Run the credential selection against a freshly connected socket and
    /// authenticate it. Throws `MAAuthPermanentError` when no credential can
    /// ever succeed for this session.
    public func authenticate(
        connection: any MACommandSending, serverInfo: ServerInfo
    ) async throws -> AuthOutcome {
        let serverId = serverInfo.serverId

        // 1) Durable token from the Keychain, validated by actually authenticating.
        if let stored = tokenStore.token(forServer: serverId) {
            do {
                let user = try await sendAuth(connection: connection, token: stored)
                return AuthOutcome(mode: .durable, token: stored, user: user)
            } catch let error as MAApiError {
                if error.errorCode == MAApiError.Code.invalidToken {
                    tokenStore.removeToken(forServer: serverId)
                }
                // fall through to the guest path
            }
        }

        // 2) Guest token from a previous exchange in this dashboard session.
        if let guestToken = cachedGuestToken {
            do {
                let user = try await sendAuth(connection: connection, token: guestToken)
                return AuthOutcome(mode: .guest, token: guestToken, user: user)
            } catch let error as MAApiError {
                cachedGuestToken = nil
                if error.errorCode != MAApiError.Code.invalidToken {
                    throw MAAuthPermanentError(
                        reason: "guest authentication failed: \(error.details ?? "error")"
                    )
                }
                // expired guest token: fall through (the one-time code cannot be
                // redeemed again, so this ends in viewer-session-expired below)
            }
        }

        // 3) One-time viewer code exchange; a definitive failure is never retried.
        if let viewerCode, !exchangeAttempted {
            let token = try await exchangeViewerCode(connection: connection, code: viewerCode)
            cachedGuestToken = token
            let user = try await sendAuth(connection: connection, token: token)
            return AuthOutcome(mode: .guest, token: token, user: user)
        }

        if exchangeAttempted {
            throw MAAuthPermanentError(reason: "viewer session expired")
        }
        throw MAAuthPermanentError(reason: "no credentials available for this server")
    }

    // MARK: - Private

    private func sendAuth(connection: any MACommandSending, token: String) async throws -> MAUser? {
        let result = try await connection.rawRequest("auth", args: ["token": .string(token)])
        guard result["authenticated"]?.boolValue == true else {
            throw MAApiError(
                errorCode: MAApiError.Code.invalidToken, details: "authentication rejected"
            )
        }
        return Self.decodeUser(result["user"])
    }

    private func exchangeViewerCode(
        connection: any MACommandSending, code: String
    ) async throws -> String {
        let result: JSONValue
        do {
            result = try await connection.rawRequest(
                "auth/join_code/exchange", args: ["code": .string(code)]
            )
        } catch let error as MAApiError {
            exchangeAttempted = true
            throw MAAuthPermanentError(
                reason: "viewer code exchange failed: \(error.details ?? "error")"
            )
        }
        exchangeAttempted = true
        guard result["success"]?.boolValue == true,
            let token = result["access_token"]?.stringValue
        else {
            let message = result["error"]?.stringValue ?? "invalid or expired viewer code"
            throw MAAuthPermanentError(reason: "viewer code exchange failed: \(message)")
        }
        return token
    }

    static func decodeUser(_ value: JSONValue?) -> MAUser? {
        guard let value, let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(MAUser.self, from: data)
    }
}

/// Failure of an interactive credential login.
public enum LoginError: Error, Sendable, Equatable {
    case failed(String)
}

/// Interactive login for the setup flow: `auth/login`, then upgrade to a
/// long-lived token via `auth/token/create` for durable Keychain storage.
public enum LoginService {
    /// Outcome of a successful login: the token to store plus the user.
    public struct Result: Sendable {
        public let token: String
        public let user: MAUser?
    }

    /// Log in over an open, unauthenticated connection and return a token
    /// suitable for durable storage.
    public static func login(
        connection: any MACommandSending,
        username: String,
        password: String,
        deviceName: String
    ) async throws -> Result {
        let answer = try await connection.rawRequest(
            "auth/login",
            args: [
                "username": .string(username),
                "password": .string(password),
                "device_name": .string(deviceName),
            ]
        )
        return try await complete(answer, connection: connection, deviceName: deviceName)
    }

    /// Finish a sign-in from the server's answer to it: authenticate the connection
    /// and return a token suitable for durable storage.
    static func complete(
        _ answer: JSONValue, connection: any MACommandSending, deviceName: String
    ) async throws -> Result {
        guard answer["success"]?.boolValue == true,
            let sessionToken = answer["access_token"]?.stringValue
        else {
            let message = answer["error"]?.stringValue ?? "login failed"
            throw LoginError.failed(message)
        }
        let user = DashboardAuthenticator.decodeUser(answer["user"])

        _ = try await connection.rawRequest("auth", args: ["token": .string(sessionToken)])

        // Prefer a long-lived token for durable storage; fall back to the
        // (sliding-expiry) session token when the command is unavailable.
        if let longLived = try? await connection.rawRequest(
            "auth/token/create", args: ["name": .string(deviceName)]
        ), let token = longLived.stringValue {
            return Result(token: token, user: user)
        }
        return Result(token: sessionToken, user: user)
    }
}
