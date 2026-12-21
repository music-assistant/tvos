import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Auth selection algorithm (contract)")
struct AuthSelectionTests {
    private let serverInfo = ServerInfo(
        serverId: "srv1", serverVersion: "2.14.0",
        schemaVersion: 38, minSupportedSchemaVersion: 28
    )

    private func authOK(user: String = "u") -> JSONValue {
        [
            "authenticated": true,
            "user": ["user_id": "id1", "username": .string(user), "role": "guest"],
        ]
    }

    @Test("stored token that authenticates wins; viewer code stays unused")
    func storedValid() async throws {
        let store = InMemoryTokenStore(tokens: ["srv1": "durable-token"])
        let connection = ScriptedCommandConnection { command, args in
            switch command {
            case "auth":
                #expect(args?["token"]?.stringValue == "durable-token")
                return [
                    "authenticated": true,
                    "user": ["user_id": "id1", "username": "marcel", "role": "admin"],
                ]
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: "CODE1")
        let outcome = try await authenticator.authenticate(
            connection: connection, serverInfo: serverInfo
        )
        #expect(outcome.mode == .durable)
        #expect(outcome.token == "durable-token")
        #expect(outcome.user?.username == "marcel")
        #expect(outcome.user?.canControlPlayers == true)
        #expect(connection.calls(for: "auth/join_code/exchange").isEmpty)
        #expect(store.token(forServer: "srv1") == "durable-token")
    }

    @Test("invalid stored token falls back to guest exchange and is removed")
    func storedInvalidFallsBackToGuest() async throws {
        let store = InMemoryTokenStore(tokens: ["srv1": "expired-token"])
        let connection = ScriptedCommandConnection { command, args in
            switch command {
            case "auth" where args?["token"]?.stringValue == "expired-token":
                throw MAApiError(errorCode: 23, details: "Invalid or expired token")
            case "auth/join_code/exchange":
                #expect(args?["code"]?.stringValue == "CODE1")
                return ["success": true, "access_token": "guest-jwt"]
            case "auth" where args?["token"]?.stringValue == "guest-jwt":
                return [
                    "authenticated": true,
                    "user": ["user_id": "g1", "username": "dashboard_viewer", "role": "guest"],
                ]
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: "CODE1")
        let outcome = try await authenticator.authenticate(
            connection: connection, serverInfo: serverInfo
        )
        #expect(outcome.mode == .guest)
        #expect(outcome.token == "guest-jwt")
        #expect(outcome.user?.canControlPlayers == false)
        #expect(store.token(forServer: "srv1") == nil)
    }

    @Test("only the guest role is denied player control")
    func playerControlByRole() {
        #expect(!MAUser(role: "guest").canControlPlayers)
        #expect(MAUser(role: "user").canControlPlayers)
        #expect(MAUser(role: "admin").canControlPlayers)
        #expect(MAUser().canControlPlayers)
    }

    @Test("no stored token goes straight to guest exchange")
    func noStoredToken() async throws {
        let store = InMemoryTokenStore()
        let connection = ScriptedCommandConnection { command, _ in
            switch command {
            case "auth/join_code/exchange":
                return ["success": true, "access_token": "guest-jwt"]
            case "auth":
                return ["authenticated": true]
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: "CODE1")
        let outcome = try await authenticator.authenticate(
            connection: connection, serverInfo: serverInfo
        )
        #expect(outcome.mode == .guest)
        #expect(connection.calls(for: "auth/join_code/exchange").count == 1)
    }

    @Test("failed exchange is permanent and never retried")
    func exchangeFailureIsPermanent() async throws {
        let store = InMemoryTokenStore()
        let connection = ScriptedCommandConnection { command, _ in
            switch command {
            case "auth/join_code/exchange":
                return ["success": false, "error": "Invalid or expired join code"]
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: "BAD")
        await #expect(throws: MAAuthPermanentError.self) {
            _ = try await authenticator.authenticate(
                connection: connection, serverInfo: serverInfo
            )
        }
        // A second attempt (e.g. a reconnect) must not re-redeem the code.
        await #expect(throws: MAAuthPermanentError.self) {
            _ = try await authenticator.authenticate(
                connection: connection, serverInfo: serverInfo
            )
        }
        #expect(connection.calls(for: "auth/join_code/exchange").count == 1)
    }

    @Test("guest token is reused for reconnects within the session")
    func guestTokenReused() async throws {
        let store = InMemoryTokenStore()
        let connection = ScriptedCommandConnection { command, _ in
            switch command {
            case "auth/join_code/exchange":
                return ["success": true, "access_token": "guest-jwt"]
            case "auth":
                return ["authenticated": true]
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: "CODE1")
        _ = try await authenticator.authenticate(connection: connection, serverInfo: serverInfo)
        let second = try await authenticator.authenticate(
            connection: connection, serverInfo: serverInfo
        )
        #expect(second.mode == .guest)
        #expect(second.token == "guest-jwt")
        #expect(connection.calls(for: "auth/join_code/exchange").count == 1)
    }

    @Test("no credentials at all is a permanent failure")
    func noCredentials() async throws {
        let store = InMemoryTokenStore()
        let connection = ScriptedCommandConnection { command, _ in
            throw MAApiError(errorCode: 12, details: "unexpected \(command)")
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: nil)
        await #expect(throws: MAAuthPermanentError.self) {
            _ = try await authenticator.authenticate(
                connection: connection, serverInfo: serverInfo
            )
        }
        #expect(connection.calls.isEmpty)
    }

    @Test("non-token auth error keeps the stored token")
    func otherAuthErrorKeepsStoredToken() async throws {
        let store = InMemoryTokenStore(tokens: ["srv1": "durable-token"])
        let connection = ScriptedCommandConnection { command, args in
            switch command {
            case "auth" where args?["token"]?.stringValue == "durable-token":
                throw MAApiError(errorCode: 999, details: "temporary hiccup")
            case "auth/join_code/exchange":
                return ["success": true, "access_token": "guest-jwt"]
            case "auth":
                return ["authenticated": true]
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
        let authenticator = DashboardAuthenticator(tokenStore: store, viewerCode: "CODE1")
        let outcome = try await authenticator.authenticate(
            connection: connection, serverInfo: serverInfo
        )
        #expect(outcome.mode == .guest)
        #expect(store.token(forServer: "srv1") == "durable-token")
    }
}

@Suite("Server compatibility gate")
struct ServerCompatibilityTests {
    private func info(schema: Int, minSchema: Int) -> ServerInfo {
        ServerInfo(
            serverId: "s", serverVersion: "x",
            schemaVersion: schema, minSupportedSchemaVersion: minSchema
        )
    }

    @Test func compatible() {
        #expect(ServerCompatibility.check(info(schema: 38, minSchema: 28)) == .compatible)
        #expect(ServerCompatibility.check(info(schema: 99, minSchema: 38)) == .compatible)
    }

    @Test func serverTooOld() {
        #expect(
            ServerCompatibility.check(info(schema: 31, minSchema: 20))
                == .serverTooOld(serverSchema: 31, required: AppSchema.minimumServer)
        )
    }

    @Test func appTooOld() {
        #expect(
            ServerCompatibility.check(info(schema: 99, minSchema: 39))
                == .appTooOld(serverMinimum: 39, appSchema: AppSchema.target)
        )
    }
}
