import MusicAssistantKit
import SwiftUI

/// Top bar of the quiz display: game name and phase, round progress, the
/// countdown, and a small join code while late joiners are welcome.
struct MusicQuizHeader: View {
    let model: MusicQuizDashboardModel

    var body: some View {
        HStack(alignment: .center, spacing: 44) {
            HStack(spacing: 24) {
                Image(systemName: model.game.symbol)
                    .font(.system(size: 38, weight: .semibold))
                    .foregroundStyle(QuizPalette.accent)
                    .frame(width: 84, height: 84)
                    .background(
                        QuizPalette.accent.opacity(0.16),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous)
                    )
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Group {
                        if let name = model.gameName, !name.isEmpty {
                            Text(name)
                        } else {
                            Text("Music Quiz")
                        }
                    }
                    .font(.system(size: 46, weight: .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    phaseLabel
                        .quizCaption(size: 22)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let round = model.currentRound, model.roundCount > 0 {
                roundProgress(index: round.roundIndex)
            }
            if let clock {
                QuizHeaderClock(kind: clock)
            }
            if let joinURL = model.lateJoinURL {
                HStack(spacing: 16) {
                    QuizQRCode(content: joinURL, side: 108)
                    Text(
                        "Join anytime",
                        comment: "Next to the QR code while the quiz is running: people can still join."
                    )
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 150, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                // The address, for who cannot scan the code.
                .accessibilityValue(Text(verbatim: joinURL))
            }
        }
        .frame(height: 112)
    }

    // MARK: - Private

    /// More rounds than this show as one bar: separate segments would not fit.
    private static let maxRoundSegments = 20

    private var phaseLabel: Text {
        switch model.screen {
        case .waiting, .unknownPhase: Text("Music Quiz")
        case .preparing:
            Text(
                "Getting the next game ready",
                comment: "Shown at the top of the screen while a new quiz is made ready. A game is one complete quiz, from the first round to the final results."
            )
        case .lobby:
            Text(
                "Waiting for players to join",
                comment: "Shown before the quiz starts. Players are the people who will play the quiz."
            )
        case .answering:
            Text(
                "Answers are open!",
                comment: "Shown in the quiz from the moment people can answer."
            )
        case .reveal:
            model.game == .trivia
                ? Text(
                    "Answer revealed!",
                    comment: "Shown in the quiz when the correct answer is on the screen."
                )
                : Text(
                    "Enjoy the track!",
                    comment: "Shown in the quiz when the correct answer is on the screen. The track is the song of this round."
                )
        case .finished: Text("Quiz finished")
        }
    }

    private var clock: QuizHeaderClock.Kind? {
        switch model.screen {
        case .answering:
            guard let deadline = model.answerDeadline else { return nil }
            let total = Double(model.state?.answerDuration ?? 0)
            return .answer(deadline: deadline, total: total)
        case .reveal:
            guard let deadline = model.autoAdvanceAt else { return nil }
            return .nextRound(deadline: deadline, isFinal: model.isFinalRound)
        default:
            return nil
        }
    }

    private func roundProgress(index: Int) -> some View {
        let count = model.roundCount
        let finished = model.screen == .finished
        return VStack(alignment: .trailing, spacing: 12) {
            if count <= Self.maxRoundSegments {
                HStack(spacing: 8) {
                    ForEach(0..<count, id: \.self) { segment in
                        Capsule()
                            .fill(segmentColor(segment, current: index, finished: finished))
                            .frame(width: min(40, 520 / CGFloat(count)), height: 12)
                    }
                }
            } else {
                Capsule()
                    .fill(.white.opacity(0.12))
                    .frame(width: 400, height: 12)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(QuizPalette.accent)
                            .frame(
                                width: 400 * (finished ? 1 : CGFloat(index + 1) / CGFloat(count))
                            )
                    }
            }
            Group {
                if finished {
                    Text(
                        "\(count) rounds played",
                        comment: "Shown when the quiz is finished. %lld is the number of rounds."
                    )
                } else {
                    Text(
                        "Round \(index + 1) / \(count)",
                        comment: "Progress of the quiz. %1$lld is the current round, %2$lld is the number of rounds."
                    )
                    .accessibilityLabel(
                        Text(
                            "Round \(index + 1) of \(count)",
                            comment: "VoiceOver: progress of the quiz. %1$lld is the current round, %2$lld is the number of rounds."
                        )
                    )
                }
            }
            .font(.system(size: 26, weight: .semibold).monospacedDigit())
            .foregroundStyle(.white.opacity(0.7))
        }
        .accessibilityElement(children: .combine)
    }

    private func segmentColor(_ segment: Int, current: Int, finished: Bool) -> Color {
        if finished || segment < current { return QuizPalette.accent.opacity(0.55) }
        return segment == current ? QuizPalette.accent : .white.opacity(0.12)
    }
}
