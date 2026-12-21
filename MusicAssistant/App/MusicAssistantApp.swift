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
        if let type = activeDashboardType {
            ZStack(alignment: .topTrailing) {
                dashboard(type: type)
                ReconnectingBadge()
                    .padding(60)
            }
        } else {
            ConnectingView(label: "Reconnecting")
        }
    }

    /// The dashboard type currently backed by a live state source.
    private var activeDashboardType: DashboardType? {
        if appState.nowPlaying != nil { return .nowPlaying }
        if appState.partyDashboard != nil { return .party }
        if appState.musicQuiz != nil { return .musicQuiz }
        return nil
    }

    @ViewBuilder
    private func dashboard(type: DashboardType) -> some View {
        if let origin = appState.activeServerOrigin {
            switch type {
            case .nowPlaying:
                if let model = appState.nowPlaying {
                    NowPlayingView(
                        model: model,
                        serverOrigin: origin,
                        artworkLoader: appState.artworkLoader,
                        pickerEntries: appState.playerPickerEntries,
                        onSelectPlayer: { appState.selectPlayer($0) },
                        canControl: appState.canControlPlayers,
                        onTransport: { appState.sendTransport($0) },
                        onSeekRelative: { appState.sendSeekRelative($0) }
                    )
                } else {
                    ConnectingView(label: "Connecting")
                }
            case .party:
                if let model = appState.partyDashboard {
                    PartyDashboardView(
                        model: model,
                        serverOrigin: origin,
                        artworkLoader: appState.artworkLoader
                    )
                } else {
                    ConnectingView(label: "Connecting")
                }
            case .musicQuiz:
                if let model = appState.musicQuiz {
                    MusicQuizDashboardView(
                        model: model,
                        serverOrigin: origin,
                        artworkLoader: appState.artworkLoader
                    )
                } else {
                    ConnectingView(label: "Connecting")
                }
            }
        } else {
            UnsupportedView(reason: "The \(type.rawValue) dashboard is not available yet")
        }
    }
}
