import MusicAssistantKit
import SwiftUI
import UIKit

/// The end of the game: the podium steps up from third place to the winner,
/// then the winner line, a short celebration, the awards and everyone else.
struct MusicQuizFinaleView: View {
    let model: MusicQuizDashboardModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Podium spots at this rank or a lower one are on show.
    @State private var revealedFromRank = Int.max
    @State private var celebrating = false

    var body: some View {
        let standings = model.standings
        let hasWinner = !model.winners.isEmpty
        let podium = hasWinner ? Array(standings.prefix(3)) : []
        let others = Array(standings.dropFirst(podium.count).prefix(Self.visibleStandings - podium.count))
        let winnerShown = !hasWinner || revealedFromRank <= 1
        HStack(alignment: .center, spacing: 64) {
            VStack(spacing: 40) {
                winnerLine
                    .opacity(winnerShown ? 1 : 0)
                    .scaleEffect(winnerShown || reduceMotion ? 1 : 0.85)
                if !podium.isEmpty {
                    podiumView(podium)
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .contain)
            if !model.awards.isEmpty || !others.isEmpty {
                VStack(spacing: 26) {
                    if !model.awards.isEmpty {
                        QuizAwardsCard(awards: model.awards)
                    }
                    if !others.isEmpty {
                        QuizLeaderboard(
                            title: hasWinner
                                ? Text(
                                    "Other players",
                                    comment: "Heading in the final results of the quiz: the people below the top three. Here a player is a person."
                                )
                                : Text("Leaderboard"),
                            standings: others, rowHeight: hasWinner ? 58 : 66
                        )
                    }
                }
                .frame(width: hasWinner ? 680 : 900)
                .accessibilityElement(children: .contain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            if celebrating {
                QuizConfetti().allowsHitTesting(false).ignoresSafeArea().accessibilityHidden(true)
            }
        }
        .task {
            await stagePodium(ranks: podium.map(\.rank))
        }
    }

    // MARK: - Private

    /// A TV is read from across the room: only the head of the board stays legible.
    private static let visibleStandings = 8
    /// Pause before each podium step (third, then second, then the winner).
    private static let podiumStep: Duration = .seconds(1.2)

    private var winnerLine: some View {
        let winners = model.winners
        let names = quizNameList(winners.map(\.name))
        let score = winners.first?.score ?? 0
        return Group {
            if winners.isEmpty {
                Text("No winner this time")
            } else if winners.count == 1 {
                Text(
                    "\(names) wins with \(score) points",
                    comment: "%1$@ is the name of the person who won the quiz. %#@points@ stands for the number with its noun, e.g. \"30 points\", and must be kept as it is."
                )
            } else {
                Text(
                    "\(names) tie for the win with \(score) points",
                    comment: "%1$@ stands for the names of the people who won the quiz together, e.g. \"Alice and Bob\". %#@points@ stands for the number with its noun, e.g. \"30 points\", and must be kept as it is."
                )
            }
        }
        .font(.system(size: 56, weight: .heavy))
        .foregroundStyle(.white)
        .multilineTextAlignment(.center)
        .lineLimit(2)
        .minimumScaleFactor(0.6)
        .accessibilityAddTraits(.isHeader)
    }

    private func podiumView(_ podium: [QuizStanding]) -> some View {
        // Second left, winner centre, third right.
        let order = [1, 0, 2].filter { podium.indices.contains($0) }
        return HStack(alignment: .bottom, spacing: 26) {
            ForEach(order, id: \.self) { index in
                let row = podium[index]
                podiumSpot(row)
                    .opacity(row.rank >= revealedFromRank ? 1 : 0)
                    .offset(y: row.rank >= revealedFromRank || reduceMotion ? 0 : 60)
                    // VoiceOver reads the winner first.
                    .accessibilitySortPriority(Double(-row.rank))
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func podiumSpot(_ row: QuizStanding) -> some View {
        let style = PodiumStyle(rank: row.rank)
        return VStack(spacing: 14) {
            if row.rank == 1 {
                Image(systemName: "crown.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(QuizPalette.gold)
                    .shadow(color: QuizPalette.gold.opacity(0.6), radius: 18)
                    .accessibilityHidden(true)
            }
            QuizAvatar(name: row.name, size: style.avatar)
                .overlay(Circle().strokeBorder(style.color, lineWidth: row.rank == 1 ? 6 : 0))
            Text(row.name)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text("\(row.score)")
                .font(.system(size: 32, weight: .heavy).monospacedDigit())
                .foregroundStyle(QuizPalette.accent)
            Text("\(row.rank)")
                .font(.system(size: 64, weight: .black).monospacedDigit())
                .foregroundStyle(style.color)
                .frame(maxWidth: .infinity)
                .frame(height: style.block, alignment: .top)
                .padding(.top, 10)
                .background(
                    UnevenRoundedRectangle(topLeadingRadius: 18, topTrailingRadius: 18)
                        .fill(
                            LinearGradient(
                                colors: [style.color.opacity(0.4), style.color.opacity(0.08)],
                                startPoint: .top, endPoint: .bottom
                            )
                        )
                )
        }
        .frame(width: 250)
        // Rank first, as in the leaderboard rows.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text("Rank \(row.rank)") + Text(verbatim: ", \(row.name), ")
                + Text("\(row.score) points")
        )
    }

    /// Reveal the podium one rank at a time, worst first; tied players step up together.
    private func stagePodium(ranks: [Int]) async {
        guard !ranks.isEmpty else { return }
        if reduceMotion {
            revealedFromRank = 1
            return
        }
        for rank in Set(ranks).sorted(by: >) {
            try? await Task.sleep(for: Self.podiumStep)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(duration: 0.7, bounce: 0.3)) {
                revealedFromRank = rank
            }
        }
        celebrating = true
    }
}

/// The end-of-game awards, one row each.
struct QuizAwardsCard: View {
    let awards: [QuizAward]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 18) {
            ForEach(awards, id: \.kind) { award in
                GridRow {
                    HStack(spacing: 12) {
                        Image(systemName: Self.symbol(award.kind))
                            .font(.system(size: 26, weight: .semibold))
                            .foregroundStyle(Self.tone(award.kind))
                            .frame(width: 34)
                            .accessibilityHidden(true)
                        Self.label(award.kind)
                            .quizCaption(size: 18)
                            .fixedSize()
                    }
                    Text(quizNameList(award.names))
                        .font(.system(size: 30, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Self.value(award)
                        .font(.system(size: 26, weight: .bold).monospacedDigit())
                        .foregroundStyle(QuizPalette.accent)
                        .fixedSize()
                        .gridColumnAlignment(.trailing)
                        .accessibilityLabel(Self.spokenValue(award))
                }
            }
        }
        .padding(.horizontal, 30)
        .padding(.vertical, 26)
        .quizCard()
    }

    // MARK: - Private

    private static func symbol(_ kind: QuizAwardKind) -> String {
        switch kind {
        case .fastest: "bolt.fill"
        case .mostCorrect: "target"
        case .streak: "flame.fill"
        case .closestCall, .unknown: "hourglass"
        }
    }

    private static func tone(_ kind: QuizAwardKind) -> Color {
        switch kind {
        case .fastest: QuizPalette.gold
        case .mostCorrect: QuizPalette.correct
        case .streak: Color.orange
        case .closestCall, .unknown: QuizPalette.accent
        }
    }

    private static func label(_ kind: QuizAwardKind) -> Text {
        switch kind {
        case .fastest: Text("Fastest answer", comment: "Quiz award: the fastest correct answer.")
        case .mostCorrect: Text("Most correct", comment: "Quiz award: the most correct answers.")
        case .streak:
            Text("Longest streak", comment: "Quiz award: the most correct answers in a row.")
        case .closestCall, .unknown:
            Text(
                "Closest call",
                comment: "Quiz award: the correct answer that came in just before time ran out."
            )
        }
    }

    private static func value(_ award: QuizAward) -> Text {
        let seconds = award.value.formatted(.number.precision(.fractionLength(1)))
        let count = Int(award.value)
        switch award.kind {
        case .fastest: return Text("\(seconds)s")
        case .mostCorrect:
            return Text(
                "\(count) correct",
                comment: "Shown with the quiz award \"Most correct\". %lld is the number of correct answers."
            )
        case .streak:
            return Text(
                "\(count) in a row",
                comment: "Shown with the quiz award \"Longest streak\". %lld is the number of correct answers in a row."
            )
        case .closestCall, .unknown:
            return Text(
                "\(seconds)s to spare",
                comment: "The time that was left when a quiz answer came in, e.g. 0.4s to spare. %@ is the number of seconds."
            )
        }
    }

    /// The award's value as VoiceOver says it, with the unit in full.
    private static func spokenValue(_ award: QuizAward) -> Text {
        let seconds = award.value.formatted(.number.precision(.fractionLength(1)))
        switch award.kind {
        case .fastest: return Text("\(seconds) seconds")
        case .closestCall, .unknown:
            return Text(
                "\(seconds) seconds to spare",
                comment: "VoiceOver: the time that was left when a quiz answer came in. %@ is the number of seconds, e.g. 0.4."
            )
        case .mostCorrect, .streak: return value(award)
        }
    }
}

/// A short confetti burst from both sides and the middle of the screen.
struct QuizConfetti: UIViewRepresentable {
    func makeUIView(context: Context) -> ConfettiView {
        ConfettiView()
    }

    func updateUIView(_ uiView: ConfettiView, context: Context) {}

    /// Hosts the emitters; they stop emitting after a moment and the pieces fall out.
    final class ConfettiView: UIView {
        private static let colors: [UIColor] = [
            UIColor(red: 0.01, green: 0.66, blue: 0.96, alpha: 1),
            UIColor(red: 1.0, green: 0.84, blue: 0.31, alpha: 1),
            UIColor(red: 0.30, green: 0.69, blue: 0.31, alpha: 1),
            UIColor(red: 1.0, green: 0.60, blue: 0.0, alpha: 1),
            .white,
        ]
        private var emitters: [CAEmitterLayer] = []

        override func layoutSubviews() {
            super.layoutSubviews()
            guard emitters.isEmpty, bounds.width > 0 else { return }
            let sources: [(CGPoint, CGFloat)] = [
                (CGPoint(x: 0, y: bounds.height * 0.7), -.pi / 3),
                (CGPoint(x: bounds.width, y: bounds.height * 0.7), -2 * .pi / 3),
                (CGPoint(x: bounds.midX, y: bounds.height * 0.55), -.pi / 2),
            ]
            for (position, angle) in sources {
                let emitter = CAEmitterLayer()
                emitter.emitterPosition = position
                emitter.emitterShape = .point
                emitter.emitterCells = Self.colors.map { Self.cell(color: $0, angle: angle) }
                layer.addSublayer(emitter)
                emitters.append(emitter)
            }
            // A burst, not a stream: stop emitting and let the pieces fall away.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                self?.emitters.forEach { $0.birthRate = 0 }
            }
        }

        private static func cell(color: UIColor, angle: CGFloat) -> CAEmitterCell {
            let cell = CAEmitterCell()
            cell.contents = piece.cgImage
            cell.color = color.cgColor
            cell.birthRate = 14
            cell.lifetime = 4
            cell.velocity = 1000
            cell.velocityRange = 400
            cell.emissionLongitude = angle
            cell.emissionRange = .pi / 7
            cell.yAcceleration = 900
            cell.spin = 4
            cell.spinRange = 8
            cell.scale = 0.6
            cell.scaleRange = 0.3
            cell.alphaSpeed = -0.15
            return cell
        }

        private static let piece: UIImage = UIGraphicsImageRenderer(
            size: CGSize(width: 14, height: 22)
        ).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 14, height: 22))
        }
    }
}

/// Medal colour and sizes of a podium rank.
private struct PodiumStyle {
    let color: Color
    let block: CGFloat
    let avatar: CGFloat

    init(rank: Int) {
        switch rank {
        case 1: (color, block, avatar) = (QuizPalette.gold, 220, 128)
        case 2: (color, block, avatar) = (QuizPalette.silver, 150, 100)
        default: (color, block, avatar) = (QuizPalette.bronze, 100, 100)
        }
    }
}
