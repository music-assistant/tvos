import SwiftUI
import MusicAssistantKit

/// First-run setup: pick a discovered server (Bonjour `_mass._tcp`) or enter an
/// address manually, then sign in to store a durable token.
struct SetupView: View {
    @Environment(AppState.self) private var appState

    @State private var manualAddress = ""
    @State private var username = ""
    @State private var password = ""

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
            Text("Music Assistant")
                .font(.largeTitle.bold())
                .foregroundStyle(.white.opacity(0.9))
                .accessibilityAddTraits(.isHeader)
            Text("Connect to your Music Assistant server\nto use this Apple TV as a dashboard")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center)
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
                    Text("Searching on your network…")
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

            Text("Or enter an address")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.6))
            TextField("host, host:port or https://…", text: $manualAddress)
                .textContentType(.URL)
                .autocorrectionDisabled()
                .setupFieldOutline()
                .accessibilityLabel(Text("Server address"))
            Button("Connect") {
                let origins = DiscoveryParsing.manualEntryCandidates(manualAddress)
                guard !origins.isEmpty else {
                    appState.setupError = String(
                        localized: "Enter a valid address such as 192.168.1.10:8095"
                    )
                    return
                }
                Task { await appState.selectServer(origins: origins) }
            }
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
            Text("Sign in to \(appState.pendingServer?.name ?? "Music Assistant")")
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

            HStack(spacing: 30) {
                Button("Sign In") {
                    Task { await appState.login(username: username, password: password) }
                }
                .disabled(username.isEmpty || appState.setupBusy)
                Button("Back") {
                    appState.cancelServerSelection()
                }
            }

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
