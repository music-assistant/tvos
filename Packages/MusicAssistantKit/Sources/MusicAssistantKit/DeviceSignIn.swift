import Foundation

/// A sign-in that waits until a user approves it on another device.
public struct DeviceSignIn: Decodable, Sendable, Equatable {
    /// Identifies the sign-in when asking for its outcome. A secret: never show or log it.
    public let deviceCode: String
    /// The code to show, which the user types on the other device.
    public let userCode: String
    /// The address to show as a QR code; it opens Music Assistant with the code filled in.
    public let verificationURL: String
    /// Seconds to wait before each time the outcome is asked for.
    public let interval: Double

    enum CodingKeys: String, CodingKey {
        case deviceCode = "device_code"
        case userCode = "user_code"
        case verificationURL = "verification_url"
        case interval
    }

    public init(deviceCode: String, userCode: String, verificationURL: String, interval: Double) {
        self.deviceCode = deviceCode
        self.userCode = userCode
        self.verificationURL = verificationURL
        self.interval = interval
    }
}

/// Sign-in without typing a password: the app shows a code, and a user who is signed
/// in on another device approves it there. For servers from `AppSchema.deviceSignIn`.
public enum DeviceSignInService {
    /// How a sign-in ended.
    public enum Outcome: Sendable {
        case approved(LoginService.Result)
        /// The user refused it, or may not sign in; `reason` is the server's text.
        case denied(reason: String)
        case expired
    }

    /// Start a sign-in over an open, unauthenticated connection.
    ///
    /// - Parameter deviceName: the name the user gets to see, 1 to 64 characters.
    public static func start(
        connection: any MACommandSending, deviceName: String
    ) async throws -> DeviceSignIn {
        try await connection.request(
            "auth/device/start",
            args: ["device_name": .string(deviceName)],
            as: DeviceSignIn.self
        )
    }

    /// Wait until the user has decided or the sign-in has expired. An approved
    /// sign-in comes with a token suitable for durable storage.
    ///
    /// Throws `CancellationError` when the task is cancelled, and asks no more.
    public static func outcome(
        of signIn: DeviceSignIn, connection: any MACommandSending, deviceName: String
    ) async throws -> Outcome {
        while true {
            try await Task.sleep(for: .seconds(signIn.interval))
            let answer = try await connection.rawRequest(
                "auth/device/poll", args: ["device_code": .string(signIn.deviceCode)]
            )
            try Task.checkCancellation()
            switch answer["status"]?.stringValue {
            case "pending":
                continue
            case "approved":
                return .approved(
                    try await LoginService.complete(
                        answer, connection: connection, deviceName: deviceName
                    )
                )
            case "expired":
                return .expired
            default:
                return .denied(reason: answer["error"]?.stringValue ?? "login failed")
            }
        }
    }
}
