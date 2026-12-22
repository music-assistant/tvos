import Foundation
import MusicAssistantKit

/// State source for the Music Quiz dashboard display.
///
/// The display is not a quiz participant — it renders the guest-safe *public*
/// state. On show (and after every reconnect) it fetches
/// `music_quiz/public_state` for a complete initial render (a cold launch
/// mid-round shows the running round straight away), then reduces
/// `game_updated` / `game_removed` provider events into that same state. Events
/// arriving before the initial fetch are dropped, so the display never applies
/// an event to state it has not yet established.
@MainActor
@Observable
public final class MusicQuizDashboardModel {
    /// The public game state, from the initial fetch and later `game_updated`
    /// events. Nil while no game exists.
    public private(set) var state: QuizState?
    public private(set) var hasSnapshot = false
    /// Set when the game was removed.
    public private(set) var isRemoved = false
    /// Server clock minus device clock when `state` arrived, in seconds.
    private var serverOffset: TimeInterval = 0

    public init() {}

    /// Apply the state fetched on show/reconnect (`music_quiz/public_state`).
    ///
    /// Establishes the render baseline so the view never depends on a future
    /// event to render something. A nil `state` means no game currently exists.
    /// `serverOffset` is the server clock minus the device clock, in seconds.
    public func applyInitialState(_ state: QuizState?, serverOffset: TimeInterval = 0) {
        self.state = state
        self.serverOffset = serverOffset
        hasSnapshot = true
    }

    /// Establish the render baseline when the initial fetch failed.
    ///
    /// Any state carried over from an earlier connection is kept, so a
    /// transient failure does not blank the display; events take over from here.
    public func markSnapshotUnavailable() {
        hasSnapshot = true
    }

    /// Reduce a server event into the game state. Events observed before the
    /// initial fetch are dropped (the snapshot is authoritative).
    /// `serverOffset` is the server clock minus the device clock, in seconds.
    ///
    /// :returns: True when the game was removed.
    @discardableResult
    public func apply(event: EventMessage, serverOffset: TimeInterval = 0) -> Bool {
        guard hasSnapshot else { return false }
        guard let quizEvent = event.musicQuizEvent() else { return false }
        switch quizEvent {
        case .updated(let updatedState):
            state = updatedState
            self.serverOffset = serverOffset
            isRemoved = false
        case .removed:
            state = nil
            isRemoved = true
        }
        return isRemoved
    }

    // MARK: - Derived state

    public var phase: QuizPhase { state?.phase ?? .unknown }

    /// What the display shows right now.
    public var screen: QuizScreen {
        guard let state else { return .waiting }
        if state.preparing { return .preparing }
        switch state.phase {
        case .lobby: return .lobby
        case .answering: return .answering
        case .reveal: return .reveal
        case .finished: return .finished
        case .unknown: return .unknownPhase
        }
    }

    public var gameName: String? { state?.name }

    public var quizType: String { state?.quizType ?? "" }

    /// The game type, for picking how a round is presented.
    public var game: QuizGame { QuizGame(quizType: quizType) }

    public var answerType: QuizAnswerType { state?.answerType ?? .unknown }

    public var roundCount: Int { state?.roundCount ?? 0 }

    /// Lobby-countdown deadline (epoch seconds, device clock) when a replay is scheduled.
    public var autoStartAt: Double? { state?.autoStartAt.map(deviceTime) }

    /// The current round, if one is in progress.
    public var currentRound: QuizRound? { state?.currentRound }

    /// When the current round's answers close (epoch seconds, device clock).
    public var answerDeadline: Double? { currentRound?.deadline.map(deviceTime) }

    /// When the current round moves on by itself (epoch seconds, device clock).
    public var autoAdvanceAt: Double? { currentRound?.autoAdvanceAt.map(deviceTime) }

    /// Address guests open to join, once the server has resolved it.
    public var joinURL: String? {
        guard let url = state?.joinUrl, !url.isEmpty else { return nil }
        return url
    }

    /// Join address for players arriving during a round; nil in the last round,
    /// where a late joiner would have nothing left to play.
    public var lateJoinURL: String? {
        guard screen == .answering || screen == .reveal, !isFinalRound else { return nil }
        return joinURL
    }

    /// Whether the current round is the game's last one.
    public var isFinalRound: Bool {
        guard let round = currentRound else { return false }
        return round.roundIndex + 1 >= roundCount
    }

    /// Players ordered for a leaderboard: highest score first, ties in join order.
    public var leaderboard: [QuizPlayer] {
        // The server lists players in join order; a stable sort keeps that for ties.
        (state?.players ?? []).enumerated()
            .sorted { $0.element.score != $1.element.score
                ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)
    }

    /// The ranked standings with this round's points and rank moves (at the reveal).
    public var standings: [QuizStanding] {
        guard let state else { return [] }
        return QuizStanding.rank(
            leaderboard, revealedRound: state.phase == .reveal ? state.currentRound : nil
        )
    }

    /// Winner(s) for the finished screen: everyone on rank 1, once anyone scored.
    public var winners: [QuizPlayer] {
        let ranked = leaderboard
        guard let top = ranked.first, top.score > 0 else { return [] }
        return ranked.filter { $0.score == top.score }
    }

    /// Names of the players in the lobby, alphabetically.
    public var lobbyPlayers: [String] {
        (state?.players ?? []).map(\.name).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Players taking part in the current round (late joiners wait for the next one).
    public var roundPlayers: [QuizPlayer] {
        guard let state else { return [] }
        guard let round = state.currentRound else { return state.players }
        return state.players.filter { ($0.activeFromRound ?? 0) <= round.roundIndex }
    }

    /// The round's players with their answering progress, in display order:
    /// for a title reveal the players who guessed come first, fastest first.
    public var progress: [QuizPlayerProgress] {
        let players = roundPlayers
        switch answerType {
        case .hintText:
            let solvers = players.filter { $0.solvedRank != nil }
                .sorted { ($0.solvedRank ?? 0) < ($1.solvedRank ?? 0) }
            let others = players.filter { $0.solvedRank == nil }
            return (solvers + others).map {
                QuizPlayerProgress(name: $0.name, status: $0.solvedRank != nil ? .done : .waiting)
            }
        case .timeline:
            return players.map {
                let status: QuizPlayerProgress.Status =
                    $0.answered == true ? .done : $0.placed == true ? .partial : .waiting
                return QuizPlayerProgress(name: $0.name, status: status)
            }
        case .multipleChoice, .unknown:
            return players.map {
                QuizPlayerProgress(name: $0.name, status: $0.answered == true ? .done : .waiting)
            }
        }
    }

    /// Names of the round's players who picked `suggestionId`, once revealed.
    public func pickers(of suggestionId: String) -> [String] {
        roundPlayers.filter { $0.lastAnswer?.suggestionId == suggestionId }.map(\.name)
    }

    /// End-of-game awards this display knows how to present.
    public var awards: [QuizAward] {
        (state?.awards ?? []).filter { $0.kind != .unknown && !$0.names.isEmpty }
    }

    // MARK: - Private

    /// A server timestamp as epoch seconds on the device clock.
    private func deviceTime(_ serverTime: Double) -> Double {
        serverTime - serverOffset
    }
}

/// What the Music Quiz display shows.
public enum QuizScreen: Equatable, Sendable {
    /// No game exists.
    case waiting
    /// A replay loads its music and first round.
    case preparing
    case lobby
    case answering
    case reveal
    case finished
    /// A phase this app does not know yet.
    case unknownPhase
}

/// The Music Quiz game types this display presents in their own way.
public enum QuizGame: Equatable, Sendable {
    case guessTheSong
    case musicTimeline
    case trivia
    case titleReveal
    /// A game type this app does not know; shown with a generic layout.
    case other

    public init(quizType: String) {
        switch quizType {
        case "guess_the_song": self = .guessTheSong
        case "music_timeline": self = .musicTimeline
        case "trivia": self = .trivia
        case "title_reveal": self = .titleReveal
        default: self = .other
        }
    }
}

/// A player's progress in the current round, for the answer rail.
public struct QuizPlayerProgress: Equatable, Identifiable, Sendable {
    public enum Status: Equatable, Sendable {
        case waiting
        /// Started but not finished, e.g. placed on the timeline with bonuses pending.
        case partial
        case done
    }

    public let name: String
    public let status: Status

    public var id: String { name }
}
