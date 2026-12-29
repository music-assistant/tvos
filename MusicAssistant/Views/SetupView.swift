import SwiftUI
import MusicAssistantKit

/// First-run setup: pick a discovered server (Bonjour `_mass._tcp`) or enter an
/// address manually, then sign in to store a durable token: with a code that is
/// approved on another device where the server has that, or with a password.
struct SetupView: View {
    @Environment(AppState.self) private var appState
    @Environment(\.scenePhase) private var scenePhase

    @State private var manualAddress = ""
    @State private var username = ""
    @State private var password = ""
    /// Counts the times the user asked for a new code after a problem.
    @State private var codeRetries = 0
    @FocusState private var signInFocused: Bool

    /// True in the unit-test host (XCTest env), the UI-test app process
    /// (`--uitest-reset`) or a gallery scene, where network discovery must stay off.
    private static var isOfflineRun: Bool {
        #if DEBUG
        let info = ProcessInfo.processInfo
        return info.environment["XCTestConfigurationFilePath"] != nil
            || info.arguments.contains("--uitest-reset")
            || GalleryScene.launched != nil
        #else
        return false
        #endif
    }

    var body: some View {
        // Both columns start at the same height; the pair is centered on screen.
        HStack(alignment: .top, spacing: 0) {
            // VoiceOver reads this column first, then the form column.
            Group {
                if showsCode, !codeFailed {
                    signInQRCode
                } else {
                    branding
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilitySortPriority(1)
            Group {
                if appState.pendingServer == nil {
                    serverPicker
                } else if showsCode {
                    codeSignIn
                } else {
                    loginForm
                }
            }
            .frame(width: 760, alignment: .leading)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
        .onAppear {
            // Never browse the LAN under automated tests (unit-test host or the
            // UI-test app process) or in a gallery scene: verification stays fully
            // offline and cannot disturb other devices on the network.
            if !Self.isOfflineRun {
                appState.discovery.start()
            }
        }
        .onDisappear { appState.discovery.stop() }
    }

    private var showsCode: Bool {
        appState.pendingServer != nil && appState.signInMethod == .code
    }

    /// Whether there is no code to show because of a problem.
    private var codeFailed: Bool {
        appState.deviceSignIn == nil && appState.setupError != nil
    }

    private var branding: some View {
        VStack(spacing: 26) {
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: 110, weight: .light))
                .foregroundStyle(.white.opacity(0.5))
                .accessibilityHidden(true)
            Text("Music Assistant", comment: "The name of the product; keep it as it is.")
                .font(.largeTitle.bold())
                .foregroundStyle(.white.opacity(0.9))
                .accessibilityAddTraits(.isHeader)
            Text(
                "Connect to your Music Assistant server\nto use this Apple TV as a dashboard",
                comment: "A dashboard is a full-screen display, e.g. of the song that is playing. Keep the line break."
            )
            .font(.title3)
            .foregroundStyle(.white.opacity(0.45))
            .multilineTextAlignment(.center)
            // A longer translation shrinks to keep its two lines.
            .lineLimit(2)
            .minimumScaleFactor(0.7)
        }
    }

    private var serverPicker: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text("Choose a server")
                .font(.title2.bold())
                .foregroundStyle(.white.opacity(0.85))
                .accessibilityAddTraits(.isHeader)

            if appState.discovery.servers.isEmpty {
                HStack(spacing: 14) {
                    ProgressView()
                        .accessibilityHidden(true)
                    Text(
                        "Searching on your network…",
                        comment: "Shown while the app looks for Music Assistant servers."
                    )
                    .foregroundStyle(.white.opacity(0.5))
                }
            }

            ForEach(appState.discovery.servers) { server in
                Button {
                    guard let url = server.url else { return }
                    Task { await appState.selectServer(origins: [url]) }
                } label: {
                    VStack(alignment: .leading) {
                        Text(server.name)
                        if let url = server.url {
                            Text(url.absoluteString)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .disabled(server.url == nil || appState.setupBusy)
            }

            Text(
                "Or enter an address",
                comment: "Below the list of servers that were found. The address is the network address of a server."
            )
            .font(.headline)
            .foregroundStyle(.white.opacity(0.6))
            TextField("host, host:port or https://…", text: $manualAddress)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .setupFieldOutline()
                .accessibilityLabel(
                    Text(
                        "Server address",
                        comment: "VoiceOver: name of the text field for the network address of the server."
                    )
                )
                .onSubmit(connect)
            Button("Connect", action: connect)
                .disabled(manualAddress.isEmpty || appState.setupBusy)

            if appState.setupBusy {
                ProgressView()
            }
            if let error = appState.setupError {
                Text(error)
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
        }
    }

    private var signInHeading: some View {
        Text(
            "Sign in to \(appState.pendingServer?.name ?? "Music Assistant")",
            comment: "Heading of the sign-in form. %@ is the name of the server."
        )
        .font(.title2.bold())
        .foregroundStyle(.white.opacity(0.85))
        .accessibilityAddTraits(.isHeader)
    }

    /// The QR code of the sign-in, or progress in its place while there is none.
    private var signInQRCode: some View {
        let side: CGFloat = 460
        return ZStack {
            if let url = appState.deviceSignIn?.verificationURL,
                let image = QRCodeGenerator.image(from: url)
            {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .padding(28)
                    .background(.white, in: RoundedRectangle(cornerRadius: 28))
                    .accessibilityLabel(
                        Text(
                            "QR code to sign in with your phone",
                            comment: "VoiceOver: describes the QR code on the screen."
                        )
                    )
            } else {
                ProgressView()
            }
        }
        .frame(width: side, height: side)
    }

    /// The code to approve on another device. Asks the server for the outcome for as
    /// long as it is on screen.
    private var codeSignIn: some View {
        VStack(alignment: .leading, spacing: 30) {
            signInHeading
            if !codeFailed {
                Text(
                    "Scan the QR code with your phone. Or open Music Assistant on a device where you are signed in, go to your profile, choose “Sign in a device” and enter this code:",
                    comment: "On the sign-in screen, next to a QR code and above a code of 8 characters. “Sign in a device” is the name of a card in the profile of the Music Assistant web app: use its translation there."
                )
                .foregroundStyle(.white.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            }
            if let signIn = appState.deviceSignIn {
                Text(verbatim: Self.grouped(signIn.userCode))
                    .font(.system(size: 84, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.95))
                    .speechSpellsOutCharacters()
            }
            if let error = appState.setupError {
                Text(error)
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
            HStack(spacing: 30) {
                if codeFailed {
                    Button("Try Again") { codeRetries += 1 }
                }
                Button {
                    appState.usePassword()
                } label: {
                    Text(
                        "Use Password",
                        comment: "Button on the sign-in screen with a QR code: sign in with a username and password instead."
                    )
                }
                Button("Back") {
                    appState.cancelServerSelection()
                }
            }
        }
        // Another id, or leaving this screen, cancels the running sign-in.
        .task(id: scenePhase == .background ? nil : codeRetries) {
            guard scenePhase != .background else { return }
            await appState.signInWithCode()
        }
    }

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 30) {
            signInHeading

            TextField("Username", text: $username)
                .textContentType(.username)
                .autocorrectionDisabled()
                .setupFieldOutline()
                .accessibilityLabel(Text("Username"))
            SecureField("Password", text: $password)
                .textContentType(.password)
                .setupFieldOutline()
                .accessibilityLabel(Text("Password"))
                .onSubmit(signIn)

            HStack(spacing: 30) {
                Button("Sign In", action: signIn)
                    .disabled(username.isEmpty || appState.setupBusy)
                    .focused($signInFocused)
                Button("Back") {
                    appState.cancelServerSelection()
                }
            }
            // Moving down from the wide password field lands on Sign In, not on the nearer Back.
            .defaultFocus($signInFocused, true, priority: .userInitiated)

            if appState.setupBusy {
                ProgressView()
            }
            if let error = appState.setupError {
                Text(error)
                    .foregroundStyle(.orange)
                    .font(.callout)
            }
        }
    }

    /// A code in two halves, e.g. "RB4C-SU66", which are easier to read and type over.
    static func grouped(_ code: String) -> String {
        guard code.count == 8 else { return code }
        return "\(code.prefix(4))-\(code.suffix(4))"
    }

    /// Look for a server at the typed address.
    private func connect() {
        guard !manualAddress.isEmpty, !appState.setupBusy else { return }
        let origins = DiscoveryParsing.manualEntryCandidates(manualAddress)
        guard !origins.isEmpty else {
            appState.setupError = String(
                localized: "Enter a valid address such as 192.168.1.10:8095"
            )
            return
        }
        Task { await appState.selectServer(origins: origins) }
    }

    /// Sign in to the chosen server with the typed user name and password.
    private func signIn() {
        guard !username.isEmpty, !appState.setupBusy else { return }
        Task { await appState.login(username: username, password: password) }
    }
}

extension View {
    /// A faint field shape behind a text field, so it reads as a field on the
    /// black setup screen when not focused (the focused field draws its own).
    fileprivate func setupFieldOutline() -> some View {
        background {
            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(.white.opacity(0.08))
                RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.22), lineWidth: 2)
            }
        }
    }
}
