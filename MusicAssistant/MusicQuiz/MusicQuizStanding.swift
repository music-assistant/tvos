import Foundation
import MusicAssistantKit

/// One row of the Music Quiz standings.
public struct QuizStanding: Equatable, Identifiable, Sendable {
    public let name: String
    /// Shared by tied players: scores 30, 20, 20, 10 rank 1, 2, 2, 3.
    public let rank: Int
    public let score: Int
    /// Points won in the revealed round; nil outside a reveal and for players
    /// who sat the round out.
    public let roundPoints: Int?
    /// Places moved in the revealed round, positive is up; nil when there is
    /// nothing to compare (no round points, or nobody had scored before).
    public let rankChange: Int?

    public var id: String { name }

    /// Rank `players` (already ordered best first) and, for a revealed round,
    /// add each player's round points and rank move.
    ///
    /// :param players: Players ordered by score, highest first.
    /// :param revealedRound: The revealed round, or nil outside a reveal.
    public static func rank(_ players: [QuizPlayer], revealedRound: QuizRound?) -> [QuizStanding] {
        let ranks = denseRanks(players.map(\.score))
        let points = players.map { player -> Int? in
            guard let round = revealedRound,
                (player.activeFromRound ?? 0) <= round.roundIndex
            else { return nil }
            return player.lastAnswer?.totalPoints ?? 0
        }
        let previousScores = zip(players, points).map { $0.score - ($1 ?? 0) }
        // Everyone shared first place on zero before, so any move would read as a drop.
        let previousRanks: [Int]? =
            previousScores.contains { $0 > 0 } ? denseRanks(previousScores) : nil
        return players.indices.map { index in
            let change = previousRanks.flatMap { previous -> Int? in
                guard points[index] != nil else { return nil }
                return previous[index] - ranks[index]
            }
            return QuizStanding(
                name: players[index].name, rank: ranks[index], score: players[index].score,
                roundPoints: points[index], rankChange: change
            )
        }
    }

    // MARK: - Private

    /// Rank of each score; ties share a rank and the next score takes the next one.
    private static func denseRanks(_ scores: [Int]) -> [Int] {
        let distinct = Set(scores).sorted(by: >)
        return scores.map { score in (distinct.firstIndex(of: score) ?? 0) + 1 }
    }
}
