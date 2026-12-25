import SwiftUI

/// Fullscreen progress state used while connecting.
struct ConnectingView: View {
    let label: LocalizedStringKey

    var body: some View {
        VStack(spacing: 30) {
            ProgressView()
                .scaleEffect(1.6)
                .accessibilityHidden(true)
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
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Reconnecting"))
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
                .accessibilityHidden(true)
            Text("Something went wrong")
                .font(.title.bold())
                .foregroundStyle(.white.opacity(0.9))
                .accessibilityAddTraits(.isHeader)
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
                    appState.dismissToHome()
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
    /// Offer signing out, so another server can be chosen.
    var offersSignOut = false

    var body: some View {
        VStack(spacing: 32) {
            Image(systemName: "questionmark.app.dashed")
                .font(.system(size: 80, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
                .accessibilityHidden(true)
            Text(
                "Not supported",
                comment: "Heading of a message: the app cannot show this screen or cannot work with this server."
            )
            .font(.title.bold())
            .foregroundStyle(.white.opacity(0.9))
            .accessibilityAddTraits(.isHeader)
            Text(reason)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            HStack(spacing: 40) {
                Button("OK") {
                    appState.dismissToHome()
                }
                if offersSignOut {
                    Button("Sign Out") {
                        appState.signOut()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }
}
