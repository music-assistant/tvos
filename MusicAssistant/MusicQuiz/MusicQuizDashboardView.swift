import MusicAssistantKit
import SwiftUI

/// Fullscreen Music Quiz dashboard, designed for TV viewing distance.
///
/// A pure public display: it renders the current game phase (lobby, answering,
/// reveal, finished) from the guest-safe public state — how to join, the
/// question and answer options, the round countdown, who has answered, the
/// reveal with round results and the podium — and never exposes any protected
/// answer data.
struct MusicQuizDashboardView: View {
    let model: MusicQuizDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealArtwork: UIImage?
    @State private var revealArtworkURL: URL?

    var body: some View {
        VStack(spacing: 32) {
            if model.screen != .waiting {
                MusicQuizHeader(model: model)
            }
            content
                .id(contentKey)
                .transition(
                    reduceMotion
                        ? .opacity : .opacity.combined(with: .scale(scale: 0.97))
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dashboardContentPadding()
        .overlay(alignment: .top) {
            if model.screen == .answering, let deadline = model.currentRound?.deadline {
                QuizTimerBar(
                    deadline: deadline, total: Double(model.state?.answerDuration ?? 0)
                )
                .ignoresSafeArea()
            }
        }
        .dashboardBackground { background }
        .environment(
            \.quizArtworkSource, QuizArtworkSource(origin: serverOrigin, loader: artworkLoader)
        )
        .animation(.easeInOut(duration: 0.5), value: contentKey)
        .task(id: revealImageURL) {
            await loadRevealArtwork()
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        switch model.screen {
        case .waiting, .unknownPhase:
            MusicQuizWaitingView()
        case .preparing:
            MusicQuizPreparingView()
        case .lobby:
            MusicQuizLobbyView(model: model)
        case .answering, .reveal:
            if let round = model.currentRound {
                MusicQuizRoundView(model: model, round: round)
            } else {
                MusicQuizWaitingView()
            }
        case .finished:
            MusicQuizFinaleView(model: model)
        }
    }

    /// Changes when the screen or the round does, so each one fades in fresh.
    private var contentKey: String {
        "\(model.screen)-\(model.currentRound?.roundIndex ?? -1)"
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Color(red: 0.03, green: 0.04, blue: 0.07)
            // Soft brand glows, so the room never looks at a flat black screen.
            RadialGradient(
                colors: [QuizPalette.accent.opacity(0.28), .clear],
                center: .topLeading, startRadius: 0, endRadius: 1100
            )
            RadialGradient(
                colors: [QuizPalette.glow.opacity(0.24), .clear],
                center: .bottomTrailing, startRadius: 0, endRadius: 1200
            )
            if let revealArtwork, model.screen == .reveal || model.screen == .finished {
                Image(uiImage: revealArtwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 90)
                    .opacity(0.5)
                    .transition(.opacity)
            }
            LinearGradient(
                colors: [.black.opacity(0.2), .black.opacity(0.6)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(.easeInOut(duration: 1.0), value: revealArtwork)
    }

    // MARK: - Reveal artwork loading

    private var revealImageURL: URL? {
        guard model.phase == .reveal || model.phase == .finished,
            let path = model.currentRound?.imageUrl
        else { return nil }
        return ImageURLBuilder.url(forRawPath: path, origin: serverOrigin)
    }

    private func loadRevealArtwork() async {
        let url = revealImageURL
        guard url != revealArtworkURL else { return }
        revealArtworkURL = url
        guard let url else {
            revealArtwork = nil
            return
        }
        let image = await artworkLoader.image(for: url)
        if !Task.isCancelled, revealArtworkURL == url {
            revealArtwork = image
        }
    }
}
