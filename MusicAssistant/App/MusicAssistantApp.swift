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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch appState.phase {
            case .setup:
                SetupView()
            case .home:
                HomeView()
            case .connecting:
                ConnectingView(label: "Connecting")
            case .reconnecting:
                reconnecting
            case .showingDashboard(let type):
                dashboardScreen(type: type, reconnecting: homeIsReconnecting)
            case .error(let message):
                ErrorView(message: message)
            case .unsupported(let reason, let savedServer):
                UnsupportedView(reason: reason, offersSignOut: savedServer)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: appState.phase)
    }

    @ViewBuilder
    private var reconnecting: some View {
        if let type = appState.openDashboardType {
            dashboardScreen(type: type, reconnecting: true)
        } else {
            ConnectingView(label: "Reconnecting")
        }
    }

    /// Whether the home session behind a dashboard opened from home is down.
    private var homeIsReconnecting: Bool {
        guard let connection = appState.home?.connection else { return false }
        return connection == .reconnecting || connection == .unreachable
    }

    /// A dashboard with the Menu button wired to leave it, and the reconnecting
    /// badge while its session is down.
    private func dashboardScreen(type: DashboardType, reconnecting: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            if type != .nowPlaying {
                // These dashboards have nothing focusable; without a focused view
                // the Menu button would leave the app instead of the dashboard.
                Color.clear.focusable()
                    .accessibilityLabel(type == .party ? Text("Party") : Text("Music Quiz"))
            }
            dashboard(type: type)
            if reconnecting {
                ReconnectingBadge()
                    .padding(60)
            }
        }
        .onExitCommand {
            appState.closeDashboard()
        }
        // Now Playing handles the button itself; Music Quiz has no transport. A
        // viewer who may not control players leaves the button to the system.
        .onPlayPauseCommand(
            perform: type == .party && appState.canControlPlayers
                ? { appState.sendPartyPlayPause() } : nil
        )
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
            UnsupportedView(
                reason: String(localized: "The \(type.rawValue) dashboard is not available yet")
            )
        }
    }
}
