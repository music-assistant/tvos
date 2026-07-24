import SwiftUI

@main
struct MusicAssistantApp: App {
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appState)
                .onOpenURL { url in
                    appState.handleOpenURL(url)
                }
                .preferredColorScheme(.dark)
        }
    }
}

/// Switches the visible screen on the app phase.
struct RootView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        switch appState.phase {
        case .setup:
            SetupView()
        case .idle:
            IdleView()
        case .connecting:
            ConnectingView(label: "Connecting")
        case .reconnecting:
            reconnecting
        case .showingDashboard(let type):
            dashboard(type: type)
        case .error(let message):
            ErrorView(message: message)
        case .unsupported(let reason):
            UnsupportedView(reason: reason)
        }
    }

    @ViewBuilder
    private var reconnecting: some View {
        if appState.nowPlaying != nil {
            ZStack(alignment: .topTrailing) {
                dashboard(type: .nowPlaying)
                ReconnectingBadge()
                    .padding(60)
            }
        } else {
            ConnectingView(label: "Reconnecting")
        }
    }

    @ViewBuilder
    private func dashboard(type: DashboardType) -> some View {
        if type == .nowPlaying, let model = appState.nowPlaying,
            let origin = appState.activeServerOrigin
        {
            NowPlayingView(
                model: model,
                serverOrigin: origin,
                artworkLoader: appState.artworkLoader,
                pickerEntries: appState.playerPickerEntries,
                onSelectPlayer: { appState.selectPlayer($0) },
                onTransport: { appState.sendTransport($0) },
                onSeekRelative: { appState.sendSeekRelative($0) }
            )
        } else {
            UnsupportedView(reason: "The \(type.rawValue) dashboard is not available yet")
        }
    }
}
