import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Signing in with approval on another device")
struct DeviceSignInTests {
    private static let deviceName = "Apple TV (Den)"
    private let signIn = DeviceSignIn(
        deviceCode: "device-secret", userCode: "RB4CSU66",
        verificationURL: "http://192.0.2.10:8095/?user_code=RB4CSU66", interval: 0.01
    )

    /// A server that answers the polls with `polls` in turn, and knows
    /// `auth/token/create` when it has a `longLivedToken`.
    private func server(
        polls: [JSONValue], longLivedToken: String? = "long-lived"
    ) -> ScriptedCommandConnection {
        let remaining = Remaining(polls)
        return ScriptedCommandConnection { command, args in
            switch command {
            case "auth/device/poll":
                #expect(args == ["device_code": "device-secret"])
                return try #require(remaining.next())
            case "auth":
                #expect(args == ["token": "session-token"])
                return ["authenticated": true]
            case "auth/token/create" where longLivedToken != nil:
                #expect(args == ["name": .string(Self.deviceName)])
                return .string(longLivedToken ?? "")
            default:
                throw MAApiError(errorCode: 12, details: "unexpected \(command)")
            }
        }
    }

    private static let pending: JSONValue = ["success": false, "status": "pending"]
    private static let approved: JSONValue = [
        "success": true, "status": "approved", "access_token": "session-token",
        "user": ["user_id": "u1", "username": "alex", "role": "user"],
    ]

    // MARK: - Starting

    @Test("starting returns the codes to show and to ask with")
    func start() async throws {
        let connection = ScriptedCommandConnection { command, args in
            #expect(command == "auth/device/start")
            #expect(args == ["device_name": .string(Self.deviceName)])
            return [
                "device_code": "device-secret", "user_code": "RB4CSU66",
                "verification_url": "http://192.0.2.10:8095/?user_code=RB4CSU66",
                "expires_in": 600, "interval": 2,
            ]
        }
        let started = try await DeviceSignInService.start(
            connection: connection, deviceName: Self.deviceName
        )
        #expect(started.deviceCode == signIn.deviceCode)
        #expect(started.userCode == signIn.userCode)
        #expect(started.verificationURL == signIn.verificationURL)
        #expect(started.interval == 2)
    }

    @Test(
        "an error of starting reaches the caller",
        arguments: [
            MAApiError(errorCode: 3, details: "The name is not valid"),
            MAApiError(errorCode: 25, details: "Too many sign-ins of devices are pending"),
            MAApiError(errorCode: MAApiError.Code.invalidCommand, details: "Invalid command"),
        ])
    func startFails(error: MAApiError) async {
        let connection = ScriptedCommandConnection { _, _ in throw error }
        await #expect(throws: error) {
            try await DeviceSignInService.start(
                connection: connection, deviceName: Self.deviceName
            )
        }
    }

    // MARK: - The outcome

    @Test("asks until the user approves and returns a long-lived token")
    func approved() async throws {
        let connection = server(polls: [Self.pending, Self.pending, Self.approved])
        let outcome = try await DeviceSignInService.outcome(
            of: signIn, connection: connection, deviceName: Self.deviceName
        )
        guard case .approved(let result) = outcome else {
            Issue.record("unexpected outcome \(outcome)")
            return
        }
        #expect(result.token == "long-lived")
        #expect(result.user?.username == "alex")
        #expect(
            connection.calls.map(\.command) == [
                "auth/device/poll", "auth/device/poll", "auth/device/poll", "auth",
                "auth/token/create",
            ])
    }

    @Test("keeps the token of the sign-in when the server makes no long-lived one")
    func approvedWithoutLongLivedToken() async throws {
        let connection = server(polls: [Self.approved], longLivedToken: nil)
        let outcome = try await DeviceSignInService.outcome(
            of: signIn, connection: connection, deviceName: Self.deviceName
        )
        guard case .approved(let result) = outcome else {
            Issue.record("unexpected outcome \(outcome)")
            return
        }
        #expect(result.token == "session-token")
    }

    @Test("a refused sign-in ends with the server's reason")
    func denied() async throws {
        let connection = server(polls: [
            Self.pending,
            ["success": false, "status": "denied", "error": "This sign-in was denied"],
        ])
        let outcome = try await DeviceSignInService.outcome(
            of: signIn, connection: connection, deviceName: Self.deviceName
        )
        guard case .denied("This sign-in was denied") = outcome else {
            Issue.record("unexpected outcome \(outcome)")
            return
        }
        #expect(connection.calls.count == 2)
    }

    @Test("an expired sign-in ends as expired")
    func expired() async throws {
        let connection = server(polls: [
            Self.pending,
            [
                "success": false, "status": "expired",
                "error": "This sign-in is invalid or has expired",
            ],
        ])
        let outcome = try await DeviceSignInService.outcome(
            of: signIn, connection: connection, deviceName: Self.deviceName
        )
        guard case .expired = outcome else {
            Issue.record("unexpected outcome \(outcome)")
            return
        }
        #expect(connection.calls.count == 2)
    }

    @Test("waits the server's interval before each time it asks")
    func interval() async throws {
        let slow = DeviceSignIn(
            deviceCode: signIn.deviceCode, userCode: signIn.userCode,
            verificationURL: signIn.verificationURL, interval: 0.1
        )
        let connection = server(polls: [Self.pending, Self.approved])
        let elapsed = try await ContinuousClock().measure {
            _ = try await DeviceSignInService.outcome(
                of: slow, connection: connection, deviceName: Self.deviceName
            )
        }
        #expect(elapsed >= .milliseconds(200))
    }

    // MARK: - Cancellation

    @Test("a cancelled task stops asking")
    func cancelledWhileWaiting() async throws {
        let connection = ScriptedCommandConnection { _, _ in Self.pending }
        let task = Task {
            try await DeviceSignInService.outcome(
                of: signIn, connection: connection, deviceName: Self.deviceName
            )
        }
        while connection.calls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        let asked = connection.calls.count
        try await Task.sleep(for: .milliseconds(100))
        #expect(connection.calls.count == asked)
    }

    @Test("an approval that arrives after the cancellation signs nobody in")
    func cancelledDuringPoll() async throws {
        let connection = ScriptedCommandConnection { command, _ in
            #expect(command == "auth/device/poll")
            withUnsafeCurrentTask { $0?.cancel() }
            return Self.approved
        }
        let task = Task {
            try await DeviceSignInService.outcome(
                of: signIn, connection: connection, deviceName: Self.deviceName
            )
        }
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(connection.calls.map(\.command) == ["auth/device/poll"])
    }
}

/// Hands out its values one by one.
private final class Remaining: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [JSONValue]

    init(_ values: [JSONValue]) {
        self.values = values
    }

    func next() -> JSONValue? {
        lock.withLock { values.isEmpty ? nil : values.removeFirst() }
    }
}
