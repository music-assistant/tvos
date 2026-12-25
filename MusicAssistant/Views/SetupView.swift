import SwiftUI
import MusicAssistantKit

/// First-run setup: pick a discovered server (Bonjour `_mass._tcp`) or enter an
/// address manually, then sign in to store a durable token.
struct SetupView: View {
    @Environment(AppState.self) private var appState

    @State private var manualAddress = ""
    @State private var username = ""
    @State private var password = ""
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
            // VoiceOver reads the branding first, then the form column.
            branding
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .contain)
                .accessibilitySortPriority(1)
            Group {
                if appState.pendingServer == nil {
                    serverPicker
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

    private var loginForm: some View {
        VStack(alignment: .leading, spacing: 30) {
            Text(
                "Sign in to \(appState.pendingServer?.name ?? "Music Assistant")",
                comment: "Heading of the sign-in form. %@ is the name of the server."
            )
            .font(.title2.bold())
            .foregroundStyle(.white.opacity(0.85))
            .accessibilityAddTraits(.isHeader)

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
