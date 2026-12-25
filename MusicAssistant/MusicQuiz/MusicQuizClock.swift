import SwiftUI

/// Whole seconds left until `deadline` (epoch seconds) at `date`, never negative.
func quizSecondsLeft(until deadline: Double, at date: Date) -> Int {
    max(0, Int((deadline - date.timeIntervalSince1970).rounded(.up)))
}

/// A countdown formatted like the web dashboard: "25s", or "1:05" from a minute.
func quizCountdownLabel(_ seconds: Int) -> String {
    seconds < 60
        ? String(localized: "\(seconds)s", comment: "A countdown in seconds, e.g. 25s")
        : String(format: "%d:%02d", seconds / 60, seconds % 60)
}

/// A once-a-second schedule that ticks as a countdown to `deadline` (epoch
/// seconds) reaches each new whole second, so every value shows on time.
func quizCountdownSchedule(until deadline: Double) -> PeriodicTimelineSchedule {
    // Just after each boundary: a tick right on it could still round up to the old value.
    let phase = deadline.truncatingRemainder(dividingBy: 1) + 0.05
    return .periodic(from: Date(timeIntervalSince1970: phase), by: 1)
}

/// The header clock: a big number with a caption under it. Redraws once a second.
struct QuizHeaderClock: View {
    enum Kind: Equatable {
        /// Answer time left; `total` is the round's answer window in seconds.
        case answer(deadline: Double, total: Double)
        /// Wait until the next round or, after the last one, the final results.
        case nextRound(deadline: Double, isFinal: Bool)
    }

    let kind: Kind

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(quizCountdownSchedule(until: deadline)) { context in
            content(at: context.date)
        }
    }

    private var deadline: Double {
        switch kind {
        case .answer(let deadline, _), .nextRound(let deadline, _): deadline
        }
    }

    @ViewBuilder
    private func content(at date: Date) -> some View {
        switch kind {
        case .answer(let deadline, let total):
            let left = quizSecondsLeft(until: deadline, at: date)
            let urgent = total > 0 && Double(left) <= total * 0.25
            clock(seconds: left, urgent: urgent) {
                Text(
                    "Time left",
                    comment: "Under the countdown in the quiz: the time left to answer."
                )
            }
        case .nextRound(let deadline, let isFinal):
            let left = quizSecondsLeft(until: deadline, at: date)
            if left > 0 {
                clock(seconds: left, urgent: false) {
                    isFinal
                        ? Text(
                            "Final results",
                            comment: "Under the countdown in the quiz: the time left until the final results."
                        )
                        : Text(
                            "Next round",
                            comment: "Under the countdown in the quiz: the time left until the next round."
                        )
                }
            } else {
                clock(seconds: nil, urgent: false) {
                    isFinal ? Text("Waiting for final results…") : Text("Waiting for next round…")
                }
            }
        }
    }

    private func clock(
        seconds: Int?, urgent: Bool, @ViewBuilder caption: () -> Text
    ) -> some View {
        let value = seconds.map(quizCountdownLabel)
        return VStack(spacing: 6) {
            if let value {
                Text(value)
                    .font(.system(size: 76, weight: .heavy).monospacedDigit())
                    .foregroundStyle(urgent ? QuizPalette.wrong : .white)
                    .contentTransition(.numericText(countsDown: true))
            }
            caption()
                .quizCaption(size: 18)
                .lineLimit(1)
        }
        .frame(minWidth: 140)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(caption())
        .accessibilityValue(Text(verbatim: seconds.map { spokenDuration(Double($0)) } ?? ""))
    }
}

/// The answer time draining as a bar along the top edge of the screen.
struct QuizTimerBar: View {
    let deadline: Double
    let total: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(quizCountdownSchedule(until: deadline)) { context in
            let left = max(0, deadline - context.date.timeIntervalSince1970)
            let fraction = total > 0 ? min(1, left / total) : 0
            GeometryReader { geometry in
                Rectangle()
                    .fill(fraction <= 0.25 ? QuizPalette.wrong : QuizPalette.accent)
                    .frame(width: geometry.size.width * fraction)
                    // Each one-second step drains linearly, so the bar moves smoothly.
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: fraction)
            }
        }
        .frame(height: 10)
        .background(.white.opacity(0.08))
        // The header clock says the same.
        .accessibilityHidden(true)
    }
}

/// "Game starts in 25s" while a lobby countdown runs.
struct QuizAutoStartPill: View {
    let deadline: Double

    var body: some View {
        TimelineView(quizCountdownSchedule(until: deadline)) { context in
            let left = quizSecondsLeft(until: deadline, at: context.date)
            Group {
                if left > 0 {
                    Text(
                        "Game starts in \(quizCountdownLabel(left))",
                        comment: "The game is the Music Quiz. %@ is the time left, e.g. 25s or 1:05. VoiceOver reads it in full, e.g. \"25 seconds\"."
                    )
                    .accessibilityLabel(
                        Text("Game starts in \(spokenDuration(Double(left)))")
                    )
                } else {
                    Text(
                        "Waiting for game to start…",
                        comment: "Shown when the countdown to the start of the quiz has ended. The game is the Music Quiz."
                    )
                }
            }
            .font(.system(size: 32, weight: .bold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 34)
            .padding(.vertical, 16)
            .background(QuizPalette.accent.opacity(0.25), in: Capsule())
        }
    }
}
