import MusicAssistantKit
import SwiftUI

/// Who has answered this round: a count and one chip per player.
struct QuizPlayerRail: View {
    let players: [QuizPlayerProgress]
    /// What a finished player has done, e.g. "answered".
    let doneLabel: Text

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let done = players.filter { $0.status == .done }.count
        let partial = players.filter { $0.status == .partial }.count
        HStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(done) / \(players.count)")
                    .font(.system(size: 46, weight: .heavy).monospacedDigit())
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                    .accessibilityLabel(
                        Text(
                            "\(done) of \(players.count)",
                            comment: "VoiceOver: progress of a quiz round, e.g. \"3 of 5\". %1$lld is how many people have answered, %2$lld is how many people play."
                        )
                    )
                doneLabel
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
                if partial > 0 {
                    Text(
                        "\(partial) placed",
                        comment: "%lld is how many people have put the song on the timeline of the quiz but are not done with the round yet."
                    )
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(QuizPalette.partial)
                }
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(alignment: .top, spacing: 12) {
                ForEach(players.prefix(Self.maxVisible)) { player in
                    chip(player)
                }
                if players.count > Self.maxVisible {
                    Text("+\(players.count - Self.maxVisible)")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(width: 68, height: 68)
                        .background(Circle().fill(.white.opacity(0.12)))
                        .accessibilityLabel(
                            Text("\(players.count - Self.maxVisible) more players")
                        )
                }
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 14)
        .quizCard()
        .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: players)
    }

    // MARK: - Private

    /// More chips than this would not fit one row of the TV.
    private static let maxVisible = 12

    private func chip(_ player: QuizPlayerProgress) -> some View {
        VStack(spacing: 8) {
            QuizAvatar(name: player.name, size: 64)
                .opacity(player.status == .waiting ? 0.35 : 1)
                .overlay(alignment: .bottomTrailing) {
                    if player.status != .waiting {
                        Image(systemName: player.status == .done ? "checkmark" : "ellipsis")
                            .font(.system(size: 14, weight: .black))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle().fill(
                                    player.status == .done
                                        ? QuizPalette.correct : QuizPalette.partial
                                )
                            )
                            .overlay(Circle().strokeBorder(.black.opacity(0.5), lineWidth: 3))
                            .offset(x: 4, y: 4)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
            Text(player.name)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(player.status == .waiting ? 0.6 : 0.95))
                .lineLimit(1)
        }
        .frame(width: 92)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: player.name))
        .accessibilityValue(status(player.status))
    }

    private func status(_ status: QuizPlayerProgress.Status) -> Text {
        switch status {
        case .done: doneLabel
        case .partial:
            Text(
                "placed",
                comment: "VoiceOver: read after the name of a person who has put the song on the timeline of the quiz but is not done with the round yet."
            )
        case .waiting:
            Text(
                "not yet",
                comment: "VoiceOver: read after the name of a person who has not answered the quiz round yet."
            )
        }
    }
}

/// Ranked standings; at a reveal each row also shows the round's points and
/// the places moved.
struct QuizLeaderboard: View {
    let title: Text
    let standings: [QuizStanding]
    var roundStats = false
    var rowHeight: CGFloat = 66

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let topScore = standings.first?.score ?? 0
        VStack(alignment: .leading, spacing: 6) {
            title
                .quizCaption(size: 22)
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            ForEach(standings) { row in
                HStack(spacing: 16) {
                    Text("\(row.rank)")
                        .font(.system(size: 26, weight: .heavy).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 40)
                        .accessibilityLabel(
                            Text(
                                "Rank \(row.rank)",
                                comment: "VoiceOver: the place of a person in the quiz standings. %lld is the place; 1 is the best."
                            )
                        )
                    QuizAvatar(name: row.name, size: rowHeight * 0.74)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(row.name)
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                        if roundStats, topScore > 0 {
                            GeometryReader { geometry in
                                Capsule()
                                    .fill(QuizPalette.accent.opacity(0.85))
                                    .frame(
                                        width: geometry.size.width
                                            * CGFloat(max(0, row.score)) / CGFloat(topScore)
                                    )
                            }
                            .frame(height: 6)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(row.score)")
                        .font(.system(size: 30, weight: .heavy).monospacedDigit())
                        .foregroundStyle(.white)
                        .accessibilityLabel(
                            Text(
                                "\(row.score) points",
                                comment: "VoiceOver: the score of a person in the quiz. %lld is the number of points."
                            )
                        )
                    if roundStats {
                        roundPoints(row.roundPoints)
                        rankChange(row.rankChange)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: rowHeight)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quizCard()
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.45), value: standings)
        .accessibilityElement(children: .contain)
    }

    // MARK: - Private

    private func roundPoints(_ points: Int?) -> some View {
        (points.map { Text("+\($0)") } ?? Text(verbatim: ""))
            .font(.system(size: 24, weight: .bold).monospacedDigit())
            .foregroundStyle((points ?? 0) > 0 ? QuizPalette.correct : .white.opacity(0.5))
            .frame(width: 86, alignment: .trailing)
            .accessibilityLabel(
                points.map {
                    Text(
                        "\($0) points this round",
                        comment: "VoiceOver: the score of a person in this round of the quiz. %lld is the number of points."
                    )
                } ?? Text(verbatim: "")
            )
    }

    private func rankChange(_ change: Int?) -> some View {
        Group {
            if let change {
                if change > 0 {
                    Text("▲\(change)").foregroundStyle(QuizPalette.correct)
                        .accessibilityLabel(
                            Text(
                                "up \(change) places",
                                comment: "VoiceOver: a person moved up in the quiz standings. %lld is the number of places."
                            )
                        )
                } else if change < 0 {
                    Text("▼\(-change)").foregroundStyle(QuizPalette.wrong)
                        .accessibilityLabel(
                            Text(
                                "down \(-change) places",
                                comment: "VoiceOver: a person moved down in the quiz standings. %lld is the number of places."
                            )
                        )
                } else {
                    Text("–").foregroundStyle(.white.opacity(0.5))
                        .accessibilityLabel(
                            Text(
                                "same place",
                                comment: "VoiceOver: a person kept the same place in the quiz standings."
                            )
                        )
                }
            }
        }
        .font(.system(size: 20, weight: .bold).monospacedDigit())
        .frame(width: 44, alignment: .trailing)
    }
}
