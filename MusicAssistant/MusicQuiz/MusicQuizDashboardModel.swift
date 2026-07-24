import Foundation
import MusicAssistantKit

/// State source for the Music Quiz dashboard display.
///
/// The display is not a quiz participant — it renders the guest-safe *public*
/// state. On show (and after every reconnect) it fetches `music_quiz/info` for
/// an initial metadata render, then reduces `game_updated` / `game_removed`
/// provider events into the full public game state. Events arriving before the
/// initial fetch are dropped, so the display never applies an event to state it
/// has not yet established.
@MainActor
@Observable
public final class MusicQuizDashboardModel {
    /// Metadata from `music_quiz/info` (name, phase, counts); the render baseline.
    public private(set) var info: QuizGameInfo?
    /// Full public state from the latest `game_updated` event, when received.
    public private(set) var state: QuizState?
    public private(set) var hasSnapshot = false
    /// Set when the game was removed; the app returns to idle.
    public private(set) var isRemoved = false

    public init() {}

    /// Apply the initial info fetched on show/reconnect (`music_quiz/info`).
    ///
    /// Establishes the render baseline so the view never depends on a future
    /// event to render something. A nil `info` means no game currently exists.
    public func applyInitialState(info: QuizGameInfo?) {
        self.info = info
        hasSnapshot = true
    }

    /// Reduce a server event into the game state. Events observed before the
    /// initial fetch are dropped (the snapshot is authoritative).
    ///
    /// :returns: True when the game was removed (caller returns to idle).
    @discardableResult
    public func apply(event: EventMessage) -> Bool {
        guard hasSnapshot else { return false }
        guard let quizEvent = event.musicQuizEvent() else { return false }
        switch quizEvent {
        case .updated(let updatedState):
            state = updatedState
            isRemoved = false
        case .removed:
            state = nil
            isRemoved = true
        }
        return isRemoved
    }

    // MARK: - Derived state

    /// Current phase, from live state when present, else the initial metadata.
    public var phase: QuizPhase { state?.phase ?? info?.phase ?? .unknown }

    public var gameName: String? { state?.name ?? info?.name }

    public var quizType: String { state?.quizType ?? info?.quizType ?? "" }

    public var roundCount: Int { state?.roundCount ?? info?.roundCount ?? 0 }

    /// Number of players, from live state when present, else the initial metadata.
    public var playerCount: Int { state?.players.count ?? info?.playerCount ?? 0 }

    /// The current round, if one is in progress.
    public var currentRound: QuizRound? { state?.currentRound }

    /// Human 1-based round label, e.g. "Round 3 of 5".
    public var roundLabel: String? {
        guard let round = currentRound else { return nil }
        let total = roundCount
        if total > 0 {
            return "Round \(round.roundIndex + 1) of \(total)"
        }
        return "Round \(round.roundIndex + 1)"
    }

    /// Players ordered for a leaderboard: highest score first, then name.
    public var leaderboard: [QuizPlayer] {
        (state?.players ?? []).sorted {
            $0.score != $1.score
                ? $0.score > $1.score
                : $0.name.lowercased() < $1.name.lowercased()
        }
    }

    /// Winner name(s) for the finished screen (all players tied on the top score).
    public var winners: [QuizPlayer] {
        let ranked = leaderboard
        guard let top = ranked.first, top.score > 0 else { return [] }
        return ranked.filter { $0.score == top.score }
    }
}
