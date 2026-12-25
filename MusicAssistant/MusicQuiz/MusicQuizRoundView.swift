import MusicAssistantKit
import SwiftUI

/// A running round: while answering, the game's hero over the answer area and
/// who has answered; at the reveal, the answer beside the standings.
struct MusicQuizRoundView: View {
    let model: MusicQuizDashboardModel
    let round: QuizRound

    var body: some View {
        if model.screen == .reveal {
            reveal
        } else {
            answering
        }
    }

    // MARK: - Answering

    private var answering: some View {
        VStack(spacing: 30) {
            answeringHero
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            answeringArea
            if !model.progress.isEmpty {
                QuizPlayerRail(players: model.progress, doneLabel: doneLabel)
            }
        }
    }

    @ViewBuilder
    private var answeringHero: some View {
        switch model.game {
        case .guessTheSong, .titleReveal:
            QuizListeningHero(
                title: Text(
                    "Name that track",
                    comment: "Shown while a song plays in the quiz: guess which song it is."
                ),
                subtitle: Text(
                    "Answer on your phone",
                    comment: "Instruction in the quiz: give your answer on your phone."
                )
            )
        case .musicTimeline:
            QuizListeningHero(
                title: Text(
                    "Listen closely",
                    comment: "Shown while a song plays in the quiz: an instruction to the people who play."
                ),
                subtitle: Text(
                    "Place the playing song on the timeline. Its details stay hidden until the reveal."
                )
            )
        case .trivia, .other:
            if let question = round.question, !question.isEmpty {
                QuizQuestionHero(question: question)
            } else {
                QuizListeningHero(title: Text("Answer on your phone"), subtitle: nil)
            }
        }
    }

    @ViewBuilder
    private var answeringArea: some View {
        if model.answerType == .hintText, let mask = round.mask, !mask.isEmpty {
            VStack(spacing: 26) {
                QuizTitleMask(mask: mask)
                if let total = round.hintCount, total > 0 {
                    QuizHintStatus(
                        revealed: round.revealedCount ?? 0, total: total,
                        allowedTypos: round.allowedTypos
                    )
                }
            }
        } else if model.answerType == .timeline, let timeline = round.timeline,
            !timeline.isEmpty
        {
            QuizTimelineStrip(entries: timeline)
        } else if let suggestions = round.suggestions, !suggestions.isEmpty {
            QuizOptionsGrid(suggestions: suggestions)
        }
    }

    private var doneLabel: Text {
        model.answerType == .hintText
            ? Text(
                "guessed",
                comment: "Under a count of people in the quiz, e.g. \"3 / 5 guessed\". VoiceOver also reads it after the name of one person who has guessed the song title correctly."
            )
            : Text(
                "answered",
                comment: "Under a count of people in the quiz, e.g. \"3 / 5 answered\". VoiceOver also reads it after the name of one person who has answered."
            )
    }

    // MARK: - Reveal

    private var reveal: some View {
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 36) {
                revealHero
                revealArea
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            QuizLeaderboard(
                title: Text(
                    "Leaderboard",
                    comment: "Heading of the list of people in the quiz, ordered by score."
                ),
                standings: Array(model.standings.prefix(Self.visibleStandings)),
                roundStats: true
            )
            .frame(width: 640)
        }
    }

    @ViewBuilder
    private var revealHero: some View {
        let compact =
            QuizOptionsLayout(count: round.suggestions?.count ?? 0, revealed: true).compactsHero
        switch model.game {
        case .trivia:
            QuizTriviaRevealHero(round: round, compact: compact)
        case .musicTimeline where round.revealedEntry != nil:
            QuizTimelineRevealHero(round: round)
        default:
            QuizSongRevealHero(round: round, compact: compact)
        }
    }

    @ViewBuilder
    private var revealArea: some View {
        if model.answerType == .timeline, let timeline = round.timeline, !timeline.isEmpty {
            QuizTimelineStrip(entries: timeline, highlightedId: round.revealedEntry?.entryId)
        } else if let suggestions = round.suggestions, !suggestions.isEmpty,
            let correctId = round.correctSuggestionId
        {
            QuizOptionsGrid(
                suggestions: suggestions, correctId: correctId, pickers: model.pickers(of:)
            )
        }
    }

    /// A TV is read from across the room: only the head of the board stays legible.
    private static let visibleStandings = 8
}

/// "A song is playing": bouncing bars with a big prompt.
struct QuizListeningHero: View {
    let title: Text
    let subtitle: Text?

    var body: some View {
        VStack(spacing: 20) {
            QuizEqualizer(height: 100)
            title
                .font(.system(size: 64, weight: .heavy))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            if let subtitle {
                subtitle
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1200)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A trivia question, as large as the room allows.
struct QuizQuestionHero: View {
    let question: String

    var body: some View {
        Text(question)
            .font(.system(size: 64, weight: .heavy))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.5)
            .frame(maxWidth: 1400)
    }
}

/// The revealed song: artwork, how the room did, the round's question (if it
/// had one), the answer and the fastest player; `compact` draws it smaller.
struct QuizSongRevealHero: View {
    let round: QuizRound
    var compact = false

    var body: some View {
        HStack(alignment: .center, spacing: 44) {
            QuizArtwork(path: round.imageUrl, side: compact ? 220 : 330, cornerRadius: 30)
                .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            VStack(alignment: .leading, spacing: 16) {
                if let result = round.result {
                    QuizRoundResultText(result: result)
                }
                if let question = round.question, !question.isEmpty {
                    Text(question)
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                }
                Text(round.answerLabel ?? "—")
                    .font(.system(size: compact ? 44 : 58, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(compact ? 2 : 3)
                    .minimumScaleFactor(0.6)
                if let fastest = round.fastest {
                    QuizFastestPill(fastest: fastest)
                        .padding(.top, 8)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The revealed trivia answer under its question; `compact` draws it smaller.
struct QuizTriviaRevealHero: View {
    let round: QuizRound
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let question = round.question, !question.isEmpty {
                Text(question)
                    .font(.system(size: compact ? 28 : 36, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(compact ? 2 : 3)
                    .minimumScaleFactor(0.7)
            }
            Text(
                "The answer was",
                comment: "Shown in the quiz above the correct answer, which follows on the next line."
            )
            .quizCaption()
            .padding(.top, 12)
            Text(round.answerLabel ?? "—")
                .font(.system(size: compact ? 48 : 66, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(compact ? 1 : 2)
                .minimumScaleFactor(0.6)
            HStack(spacing: 24) {
                if let result = round.result {
                    QuizRoundResultText(result: result)
                }
                if let fastest = round.fastest {
                    QuizFastestPill(fastest: fastest)
                }
            }
            .padding(.top, 6)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The revealed timeline song: artwork with its year, title and artist.
struct QuizTimelineRevealHero: View {
    let round: QuizRound

    var body: some View {
        let entry = round.revealedEntry
        HStack(alignment: .center, spacing: 44) {
            QuizArtwork(path: entry?.imageUrl ?? round.imageUrl, side: 290, cornerRadius: 28)
                .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            VStack(alignment: .leading, spacing: 12) {
                if let result = round.result {
                    QuizRoundResultText(result: result)
                }
                Text(entry?.releaseYear.map { String($0) } ?? "—")
                    .font(.system(size: 44, weight: .black).monospacedDigit())
                    .foregroundStyle(.black)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 6)
                    .background(QuizPalette.accent, in: Capsule())
                Text(entry?.title ?? round.answerLabel ?? "—")
                    .font(.system(size: 54, weight: .heavy))
                    .foregroundStyle(.white)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if let artist = entry?.artist {
                    Text(artist)
                        .font(.system(size: 34, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(1)
                }
                if let fastest = round.fastest {
                    QuizFastestPill(fastest: fastest)
                        .padding(.top, 6)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// How many players got the round right, as one line for the whole room.
struct QuizRoundResultText: View {
    let result: QuizRoundResult

    var body: some View {
        Group {
            if result.correct == 0 {
                Text("Nobody got it right this time")
            } else if result.correct >= result.total {
                Text("Everyone got it right!")
            } else {
                Text(
                    "\(result.correct) of \(result.total) got it right",
                    comment: "%1$lld is how many people answered this quiz round correctly, %2$lld is how many people played it."
                )
            }
        }
        .quizCaption()
    }
}

/// "Fastest: Alice 2.1s".
struct QuizFastestPill: View {
    let fastest: QuizFastestAnswer

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "bolt.fill")
                .foregroundStyle(QuizPalette.gold)
                .accessibilityHidden(true)
            Text(
                "Fastest: \(fastest.name)",
                comment: "The person who was the first to answer this quiz round correctly. %@ is the name of the person."
            )
            .foregroundStyle(.white)
            .lineLimit(1)
            Text(
                "\(fastest.seconds, format: .number.precision(.fractionLength(1)))s",
                comment: "The time a quiz answer took, e.g. 2.1s. %@ is the number of seconds."
            )
            .foregroundStyle(QuizPalette.accent)
            .monospacedDigit()
            .accessibilityLabel(
                Text(
                    "\(fastest.seconds, format: .number.precision(.fractionLength(1))) seconds",
                    comment: "VoiceOver: the time a quiz answer took. %@ is the number of seconds, e.g. 2.1."
                )
            )
        }
        .font(.system(size: 28, weight: .semibold))
        .padding(.horizontal, 26)
        .padding(.vertical, 12)
        .background(QuizPalette.accent.opacity(0.16), in: Capsule())
    }
}
