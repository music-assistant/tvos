import MusicAssistantKit
import SwiftUI

/// Fullscreen Music Quiz dashboard, designed for TV viewing distance.
///
/// A pure public display: it renders the current game phase (lobby, answering,
/// reveal, finished) from the guest-safe public state — question and answer
/// options, the round countdown, who has answered, the reveal and the
/// leaderboard/podium — and never exposes any protected answer data.
struct MusicQuizDashboardView: View {
    let model: MusicQuizDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @State private var revealArtwork: UIImage?
    @State private var revealArtworkURL: URL?

    var body: some View {
        ZStack {
            background
            VStack(spacing: 54) {
                header
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, 120)
            .padding(.vertical, 90)
        }
        .ignoresSafeArea()
        .task(id: revealImageURL) {
            await loadRevealArtwork()
        }
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Color.black
            if let revealArtwork, model.phase == .reveal || model.phase == .finished {
                Image(uiImage: revealArtwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 100)
                    .opacity(0.35)
                    .transition(.opacity)
            }
            LinearGradient(
                colors: [.black.opacity(0.35), .black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(.easeInOut(duration: 1.0), value: revealArtwork)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.gameName ?? "Music Quiz")
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(phaseLabel)
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(2)
                    .foregroundStyle(.white.opacity(0.45))
            }
            Spacer()
            if let roundLabel = model.roundLabel {
                Text(roundLabel)
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 30)
                    .padding(.vertical, 14)
                    .background(.white.opacity(0.08), in: Capsule())
            }
        }
    }

    private var phaseLabel: String {
        switch model.phase {
        case .lobby: "LOBBY"
        case .answering: "GUESS NOW"
        case .reveal: "REVEAL"
        case .finished: "FINAL SCORES"
        case .unknown: "MUSIC QUIZ"
        }
    }

    // MARK: - Phase content

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .lobby:
            lobby
        case .answering:
            answering
        case .reveal:
            reveal
        case .finished:
            finished
        case .unknown:
            waiting
        }
    }

    // MARK: Lobby

    private var lobby: some View {
        VStack(spacing: 40) {
            Spacer()
            Image(systemName: "person.3.fill")
                .font(.system(size: 96, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
            Text(model.playerCount == 0 ? "Waiting for players" : "Get ready!")
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
            Text(playerCountLabel)
                .font(.system(size: 34))
                .foregroundStyle(.white.opacity(0.6))
            if let deadline = model.state?.autoStartAt ?? model.info?.autoStartAt {
                countdownPill(deadline: deadline, label: "Starts in")
            }
            if !model.leaderboard.isEmpty {
                lobbyPlayers
            }
            Spacer()
        }
    }

    private var playerCountLabel: String {
        let count = model.playerCount
        return count == 1 ? "1 player joined" : "\(count) players joined"
    }

    private var lobbyPlayers: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: 20), count: 4),
            spacing: 20
        ) {
            ForEach(model.leaderboard) { player in
                Text(player.name)
                    .font(.system(size: 26, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity)
                    .background(.white.opacity(0.08), in: Capsule())
            }
        }
        .frame(maxWidth: 1200)
    }

    // MARK: Answering

    private var answering: some View {
        HStack(alignment: .top, spacing: 70) {
            VStack(alignment: .leading, spacing: 40) {
                if let question = model.currentRound?.question, !question.isEmpty {
                    Text(question)
                        .font(.system(size: 52, weight: .bold))
                        .foregroundStyle(.white.opacity(0.95))
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    listeningPrompt
                }
                if let suggestions = model.currentRound?.suggestions, !suggestions.isEmpty {
                    suggestionsGrid(suggestions, correctId: nil)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            answeringSidebar
                .frame(width: 460)
        }
    }

    private var listeningPrompt: some View {
        HStack(spacing: 26) {
            Image(systemName: "waveform")
                .font(.system(size: 60, weight: .light))
                .foregroundStyle(.white.opacity(0.6))
            Text("Name that track")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
        }
    }

    private var answeringSidebar: some View {
        VStack(spacing: 34) {
            if let deadline = model.currentRound?.deadline {
                countdownRing(deadline: deadline)
            }
            answeredProgress
            leaderboardList(maxRows: 6, showRoundPoints: false)
        }
    }

    private var answeredProgress: some View {
        let players = model.leaderboard
        let answered = players.filter { $0.answered == true }.count
        return VStack(spacing: 12) {
            Text("\(answered) / \(players.count) answered")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
            HStack(spacing: 10) {
                ForEach(players) { player in
                    Image(systemName: player.answered == true ? "checkmark.circle.fill" : "clock")
                        .font(.system(size: 24))
                        .foregroundStyle(
                            player.answered == true
                                ? Color.green.opacity(0.8) : .white.opacity(0.3)
                        )
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 20)
        .frame(maxWidth: .infinity)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18))
    }

    // MARK: Reveal

    private var reveal: some View {
        HStack(alignment: .top, spacing: 70) {
            VStack(alignment: .leading, spacing: 34) {
                Text("The answer is")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.5))
                HStack(spacing: 40) {
                    revealArtworkView
                    VStack(alignment: .leading, spacing: 16) {
                        Text(model.currentRound?.answerLabel ?? "—")
                            .font(.system(size: 56, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(3)
                            .minimumScaleFactor(0.6)
                        if let question = model.currentRound?.question, !question.isEmpty {
                            Text(question)
                                .font(.system(size: 30))
                                .foregroundStyle(.white.opacity(0.6))
                                .lineLimit(3)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let suggestions = model.currentRound?.suggestions, !suggestions.isEmpty {
                    suggestionsGrid(
                        suggestions, correctId: model.currentRound?.correctSuggestionId
                    )
                }
                if let deadline = model.currentRound?.autoAdvanceAt {
                    countdownPill(deadline: deadline, label: "Next round in")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            leaderboardList(maxRows: 8, showRoundPoints: true)
                .frame(width: 460)
        }
    }

    private var revealArtworkView: some View {
        Group {
            if let revealArtwork {
                Image(uiImage: revealArtwork)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 20).fill(.white.opacity(0.06))
                    Image(systemName: "music.note")
                        .font(.system(size: 70, weight: .light))
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
        }
        .frame(width: 260, height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.5), radius: 32, y: 14)
    }

    // MARK: Finished

    private var finished: some View {
        VStack(spacing: 50) {
            Text(winnerText)
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(.white.opacity(0.95))
                .multilineTextAlignment(.center)
            podium
            if model.leaderboard.count > 3 {
                leaderboardList(maxRows: 8, showRoundPoints: false)
                    .frame(maxWidth: 900)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var winnerText: String {
        let winners = model.winners
        if winners.isEmpty { return "Game over" }
        if winners.count == 1 { return "\(winners[0].name) wins!" }
        return "It's a tie!"
    }

    private var podium: some View {
        let top = Array(model.leaderboard.prefix(3))
        // Reorder to 2nd, 1st, 3rd so the winner sits centre and tallest.
        let order: [Int] = [1, 0, 2]
        let heights: [CGFloat] = [150, 220, 110]
        let medals: [Color] = [
            Color(white: 0.75), Color(red: 1.0, green: 0.84, blue: 0.0),
            Color(red: 0.8, green: 0.5, blue: 0.2),
        ]
        return HStack(alignment: .bottom, spacing: 30) {
            ForEach(order.indices, id: \.self) { slot in
                let rank = order[slot]
                if rank < top.count {
                    podiumColumn(
                        player: top[rank], rank: rank,
                        height: heights[rank], color: medals[rank]
                    )
                }
            }
        }
    }

    private func podiumColumn(
        player: QuizPlayer, rank: Int, height: CGFloat, color: Color
    ) -> some View {
        VStack(spacing: 16) {
            if rank == 0 {
                Image(systemName: "crown.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(color)
            }
            Text(player.name)
                .font(.system(size: 32, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
            Text("\(player.score)")
                .font(.system(size: 30, weight: .bold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.7))
            RoundedRectangle(cornerRadius: 14)
                .fill(color.opacity(0.35))
                .overlay(
                    Text("\(rank + 1)")
                        .font(.system(size: 60, weight: .heavy))
                        .foregroundStyle(color)
                )
                .frame(width: 200, height: height)
        }
    }

    // MARK: Waiting (no game / unknown)

    private var waiting: some View {
        VStack(spacing: 26) {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 96, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text("Waiting for the quiz to start")
                .font(.title)
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Shared building blocks

    private func suggestionsGrid(_ suggestions: [QuizSuggestion], correctId: String?) -> some View {
        LazyVGrid(
            columns: [
                GridItem(.flexible(), spacing: 28),
                GridItem(.flexible(), spacing: 28),
            ],
            spacing: 28
        ) {
            ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
                suggestionTile(
                    letter: Self.letter(index),
                    label: suggestion.label,
                    isCorrect: correctId != nil && suggestion.suggestionId == correctId,
                    dimmed: correctId != nil && suggestion.suggestionId != correctId
                )
            }
        }
    }

    private func suggestionTile(
        letter: String, label: String, isCorrect: Bool, dimmed: Bool
    ) -> some View {
        HStack(spacing: 22) {
            Text(letter)
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(isCorrect ? .black : .white.opacity(0.8))
                .frame(width: 56, height: 56)
                .background(
                    Circle().fill(isCorrect ? Color.green : Color.white.opacity(0.14))
                )
            Text(label)
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.white.opacity(dimmed ? 0.45 : 0.92))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            if isCorrect {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(.green)
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20)
                .fill(isCorrect ? Color.green.opacity(0.18) : Color.white.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20)
                .strokeBorder(isCorrect ? Color.green.opacity(0.7) : .clear, lineWidth: 3)
        )
    }

    private func leaderboardList(maxRows: Int, showRoundPoints: Bool) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(model.leaderboard.prefix(maxRows).enumerated()), id: \.element.id) {
                index, player in
                HStack(spacing: 18) {
                    Text("\(index + 1)")
                        .font(.system(size: 26, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.5))
                        .frame(width: 40, alignment: .leading)
                    Text(player.name)
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.white.opacity(0.9))
                        .lineLimit(1)
                    Spacer()
                    if showRoundPoints, let points = player.lastAnswer?.points, points > 0 {
                        Text("+\(points)")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.green.opacity(0.85))
                    }
                    Text("\(player.score)")
                        .font(.system(size: 30, weight: .bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 16)
                .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    /// A circular countdown to `deadline` (epoch seconds), sized for the sidebar.
    private func countdownRing(deadline: Double) -> some View {
        let total = Double(model.state?.answerDuration ?? 30)
        return TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = max(0, deadline - context.date.timeIntervalSince1970)
            let fraction = total > 0 ? min(1, max(0, remaining / total)) : 0
            let urgent = fraction <= 0.25
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.12), lineWidth: 14)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(
                        urgent ? Color.red.opacity(0.85) : Color.white.opacity(0.8),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Text("\(Int(remaining.rounded()))")
                    .font(.system(size: 60, weight: .bold).monospacedDigit())
                    .foregroundStyle(urgent ? Color.red.opacity(0.9) : .white.opacity(0.9))
            }
            .frame(width: 180, height: 180)
        }
        .frame(width: 180, height: 180)
    }

    /// A compact pill countdown to `deadline` (epoch seconds) with a label.
    private func countdownPill(deadline: Double, label: String) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let remaining = max(0, deadline - context.date.timeIntervalSince1970)
            Text("\(label) \(Int(remaining.rounded()))s")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white.opacity(0.75))
                .padding(.horizontal, 30)
                .padding(.vertical, 14)
                .background(.white.opacity(0.1), in: Capsule())
        }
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

    private static func letter(_ index: Int) -> String {
        guard index >= 0, index < 26 else { return "?" }
        return String(UnicodeScalar(65 + index)!)
    }
}
