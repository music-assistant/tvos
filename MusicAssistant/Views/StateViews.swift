import SwiftUI

/// Idle screen: app identity, connected server and the "cast to me" hint.
struct IdleView: View {
    @Environment(AppState.self) private var appState

    var body: some View {
        VStack(spacing: 28) {
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: 96, weight: .light))
                .foregroundStyle(.white.opacity(0.5))
            Text("Music Assistant")
                .font(.largeTitle.bold())
                .foregroundStyle(.white.opacity(0.9))
            if let server = appState.configuredServer {
                Text("Connected to \(server.name)")
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Text("Cast a dashboard from Music Assistant to show it here")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.4))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}

/// Fullscreen progress state used while connecting.
struct ConnectingView: View {
    let label: String

    var body: some View {
        VStack(spacing: 30) {
            ProgressView()
                .scaleEffect(1.6)
            Text(label)
                .font(.title2)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}

/// Small overlay badge shown on top of a dashboard while reconnecting.
struct ReconnectingBadge: View {
    var body: some View {
        HStack(spacing: 14) {
            ProgressView()
            Text("Reconnecting")
                .font(.headline)
                .foregroundStyle(.white.opacity(0.8))
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 16)
        .background(.ultraThinMaterial, in: Capsule())
    }
}

/// Error state with retry.
struct ErrorView: View {
    @Environment(AppState.self) private var appState
    let message: String

    var body: some View {
        VStack(spacing: 32) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 80, weight: .light))
                .foregroundStyle(.orange.opacity(0.8))
            Text("Something went wrong")
                .font(.title.bold())
                .foregroundStyle(.white.opacity(0.9))
            Text(message)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            HStack(spacing: 40) {
                Button("Try Again") {
                    appState.retry()
                }
                Button("Dismiss") {
                    appState.dismissToIdle()
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}

/// Unsupported dashboard/URI state.
struct UnsupportedView: View {
    @Environment(AppState.self) private var appState
    let reason: String

    var body: some View {
        VStack(spacing: 32) {
            Image(systemName: "questionmark.app.dashed")
                .font(.system(size: 80, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text("Not supported")
                .font(.title.bold())
                .foregroundStyle(.white.opacity(0.9))
            Text(reason)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            Button("OK") {
                appState.dismissToIdle()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
