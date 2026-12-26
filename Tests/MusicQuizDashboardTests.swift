import Foundation
import SwiftUI
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Music Quiz state reduction")
struct MusicQuizDashboardModelTests {
    private func event(_ json: String) -> EventMessage {
        guard case .event(let event) = IncomingMessage.parse(json) else {
            fatalError("fixture must parse as an event")
        }
        return event
    }

    private func updated(_ phase: String) -> EventMessage {
        event(WireFixtures.quizGameUpdatedEventJSON(phase: phase))
    }

    /// A `music_quiz/public_state` result, as the initial fetch returns it.
    private func snapshot(
        _ phase: String, quizType: String = "guess_the_song", question: String? = nil
    ) -> QuizState {
        try! JSONDecoder().decode(
            QuizState.self,
            from: Data(
                WireFixtures.quizPublicStateJSON(
                    phase: phase, quizType: quizType, question: question
                ).utf8
            )
        )
    }

    @Test(
        "countdowns run to the server's deadlines whichever clock is ahead",
        arguments: [0.0, 30.0, -30.0]
    )
    func countdownsFollowServerClock(serverAhead: Double) throws {
        // The server's clock reads 1753221020: its fixture round closes 10 s later and
        // moves on 25 s later, and a lobby set to start at 1753221030 starts in 10 s.
        let deviceNow = Date(timeIntervalSince1970: 1_753_221_020 - serverAhead)
        let lobby = WireFixtures.quizPublicStateJSON(phase: "lobby").replacingOccurrences(
            of: #""auto_start_at":null"#, with: #""auto_start_at":1753221030.0"#
        )
        let fetched = MusicQuizDashboardModel()
        fetched.applyInitialState(
            try JSONDecoder().decode(QuizState.self, from: Data(lobby.utf8)),
            serverOffset: serverAhead
        )
        let startsAt = try #require(fetched.autoStartAt)
        #expect(quizSecondsLeft(until: startsAt, at: deviceNow) == 10)

        let updates = MusicQuizDashboardModel()
        updates.applyInitialState(nil)
        updates.apply(event: updated("answering"), serverOffset: serverAhead)
        let answersClose = try #require(updates.answerDeadline)
        #expect(quizSecondsLeft(until: answersClose, at: deviceNow) == 10)
        updates.apply(event: updated("reveal"), serverOffset: serverAhead)
        let movesOn = try #require(updates.autoAdvanceAt)
        #expect(quizSecondsLeft(until: movesOn, at: deviceNow) == 25)
    }

    @Test("events before the initial fetch are dropped")
    func eventsBeforeSnapshotDropped() {
        let model = MusicQuizDashboardModel()
        model.apply(event: updated("answering"))
        #expect(model.state == nil)
        #expect(!model.hasSnapshot)
    }

    @Test("the initial state renders a lobby before any event arrives")
    func initialLobbyRenders() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("lobby"))
        #expect(model.hasSnapshot)
        #expect(model.phase == .lobby)
        #expect(model.gameName == "Friday Night Quiz")
        #expect(model.quizType == "guess_the_song")
        #expect(model.roundCount == 5)
        #expect(model.leaderboard.map(\.name) == ["Alice", "Bob"])
        #expect(model.currentRound == nil)
    }

    @Test("a cold launch mid-round renders the running round without any event")
    func coldLaunchMidRoundRenders() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(
            snapshot("answering", quizType: "trivia", question: "Who sang this in 1975?")
        )
        // No event has been applied — everything below comes from the fetch.
        #expect(model.phase == .answering)
        #expect(model.currentRound?.roundIndex == 2)
        #expect(model.currentRound?.question == "Who sang this in 1975?")
        #expect(
            model.currentRound?.suggestions?.map(\.label) == [
                "Bohemian Rhapsody", "We Will Rock You", "Somebody to Love", "Don't Stop Me Now",
            ]
        )
        #expect(model.currentRound?.deadline == 1_753_221_030.0)
        #expect(model.leaderboard.map(\.name) == ["Alice", "Bob"])
        #expect(model.leaderboard.first?.answered == true)
        // Unrevealed: the correct option stays protected.
        #expect(model.currentRound?.correctSuggestionId == nil)
    }

    @Test("a nil initial state means no game exists")
    func nilInitialStateMeansNoGame() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(nil)
        #expect(model.hasSnapshot)
        #expect(model.state == nil)
        #expect(model.phase == .unknown)
    }

    @Test("state reduces through answering, reveal, scores and finished")
    func reductionThroughPhases() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("lobby"))

        model.apply(event: updated("answering"))
        #expect(model.phase == .answering)
        #expect(model.currentRound?.suggestions?.count == 4)
        #expect(model.currentRound?.correctSuggestionId == nil)
        #expect(model.currentRound?.roundIndex == 2)

        model.apply(event: updated("reveal"))
        #expect(model.phase == .reveal)
        #expect(model.currentRound?.correctSuggestionId == "s1")
        #expect(model.currentRound?.answerLabel == "Bohemian Rhapsody")
        // Scores/leaderboard are ordered highest first.
        #expect(model.leaderboard.map(\.name) == ["Alice", "Bob"])
        #expect(model.leaderboard.first?.score == 30)
        #expect(model.leaderboard.first?.lastAnswer?.points == 10)

        model.apply(event: updated("finished"))
        #expect(model.phase == .finished)
        #expect(model.winners.map(\.name) == ["Alice"])
    }

    @Test("a game_removed event leaves the display waiting for the next game")
    func removedWaitsForNextGame() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("answering"))
        model.apply(event: updated("answering"))
        #expect(model.state != nil)

        model.apply(event: event(WireFixtures.quizGameRemovedEventJSON()))
        #expect(model.state == nil)
        #expect(model.screen == .waiting)

        model.apply(event: updated("lobby"))
        #expect(model.screen == .lobby)
    }

    @Test("a reconnect re-fetch replaces the state before later events apply")
    func reconnectRefetch() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("lobby"))
        model.apply(event: updated("answering"))
        #expect(model.phase == .answering)

        // Reconnect: the fresh fetch runs before events flow again, so the
        // display is already on the round the game moved to while offline.
        model.applyInitialState(snapshot("reveal"))
        #expect(model.hasSnapshot)
        #expect(model.phase == .reveal)
        #expect(model.currentRound?.correctSuggestionId == "s1")
        // A later event still applies on top.
        model.apply(event: updated("finished"))
        #expect(model.phase == .finished)
    }

    @Test("a failed re-fetch keeps the previous state and still admits events")
    func failedRefetchKeepsState() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("answering"))
        let before = model.state

        model.markSnapshotUnavailable()
        #expect(model.hasSnapshot)
        #expect(model.state == before)

        model.apply(event: updated("reveal"))
        #expect(model.phase == .reveal)
    }

    @Test("a non-quiz event does not disturb the state")
    func nonQuizEventIgnored() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("answering"))
        let before = model.state
        model.apply(
            event: event(
                WireFixtures.eventJSON(
                    event: "queue_updated", objectId: "ap1",
                    data: WireFixtures.playerQueueJSON()
                )
            )
        )
        #expect(model.state == before)
    }
}

@MainActor
@Suite("Music Quiz display state")
struct MusicQuizDisplayStateTests {
    private func model(_ json: String) -> MusicQuizDashboardModel {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(try! JSONDecoder().decode(QuizState.self, from: Data(json.utf8)))
        return model
    }

    /// A multiple-choice reveal of round `roundIndex` with the given players.
    private func reveal(roundIndex: Int = 2, players: String) -> MusicQuizDashboardModel {
        model(
            """
            {"phase":"reveal","quiz_type":"guess_the_song","answer_type":"multiple_choice",\
            "round_count":5,"players":[\(players)],\
            "current_round":{"round_index":\(roundIndex),"suggestions":[],\
            "correct_suggestion_id":"s1"}}
            """
        )
    }

    private func player(
        _ name: String, _ score: Int, points: Int? = nil, pick: String = "s1", from: Int = 0
    ) -> String {
        let answer =
            points.map {
                #","last_answer":{"suggestion_id":"\#(pick)","correct":\#($0 > 0),"points":\#($0)}"#
            } ?? ""
        return #"{"name":"\#(name)","score":\#(score),"active_from_round":\#(from)\#(answer)}"#
    }

    @Test("the screen follows the phase, with preparing and unknown phases of their own")
    func screens() {
        let empty = MusicQuizDashboardModel()
        empty.applyInitialState(nil)
        #expect(empty.screen == .waiting)
        #expect(model(WireFixtures.quizPublicStateJSON(phase: "lobby")).screen == .lobby)
        #expect(model(WireFixtures.quizPublicStateJSON(phase: "answering")).screen == .answering)
        #expect(model(WireFixtures.quizPublicStateJSON(phase: "reveal")).screen == .reveal)
        #expect(model(WireFixtures.quizFinishedStateJSON()).screen == .finished)
        let preparing = WireFixtures.quizPublicStateJSON(phase: "lobby")
            .replacingOccurrences(of: "\"players\":", with: "\"preparing\":true,\"players\":")
        #expect(model(preparing).screen == .preparing)
        let unknown = WireFixtures.quizPublicStateJSON(phase: "lobby")
            .replacingOccurrences(of: "\"lobby\"", with: "\"intermission\"")
        #expect(model(unknown).screen == .unknownPhase)
    }

    @Test("game types map to their presentation, unknown ones to the generic one")
    func games() {
        #expect(QuizGame(quizType: "guess_the_song") == .guessTheSong)
        #expect(QuizGame(quizType: "music_timeline") == .musicTimeline)
        #expect(QuizGame(quizType: "trivia") == .trivia)
        #expect(QuizGame(quizType: "title_reveal") == .titleReveal)
        #expect(QuizGame(quizType: "year_guess") == .other)
    }

    @Test("tied players share a rank and the next score takes the next rank")
    func denseRanks() {
        let model = reveal(
            players: [player("A", 30), player("B", 20), player("C", 20), player("D", 10)]
                .joined(separator: ",")
        )
        #expect(model.standings.map(\.rank) == [1, 2, 2, 3])
        // Ties keep the server's join order.
        #expect(model.standings.map(\.name) == ["A", "B", "C", "D"])
    }

    @Test("a reveal shows each player's round points and rank move")
    func roundPointsAndRankChanges() {
        let model = reveal(
            players: [
                player("Alice", 3100, points: 1000), player("Bob", 2400, points: 0, pick: "s4"),
                player("Charlie", 2250, points: 750), player("Dana", 900),
                player("Lena", 0, from: 3),
            ].joined(separator: ",")
        )
        let rows = Dictionary(uniqueKeysWithValues: model.standings.map { ($0.name, $0) })
        #expect(rows["Alice"]?.roundPoints == 1000)
        #expect(rows["Alice"]?.rankChange == 1)
        #expect(rows["Bob"]?.roundPoints == 0)
        #expect(rows["Bob"]?.rankChange == -1)
        #expect(rows["Charlie"]?.rankChange == 0)
        // Answered nothing: no points, but still in the round.
        #expect(rows["Dana"]?.roundPoints == 0)
        // Joined late: sits this round out.
        #expect(rows["Lena"]?.roundPoints == nil)
        #expect(rows["Lena"]?.rankChange == nil)
    }

    @Test("rank moves stay hidden while nobody had scored before the round")
    func noRankChangesFromZero() {
        let model = reveal(
            roundIndex: 0,
            players: [player("A", 1000, points: 1000), player("B", 0, points: 0)]
                .joined(separator: ",")
        )
        #expect(model.standings.map(\.rankChange) == [nil, nil])
        #expect(model.standings.map(\.roundPoints) == [1000, 0])
    }

    @Test("timeline round points add the placement and the bonuses")
    func timelineRoundPoints() {
        let model = model(WireFixtures.quizTimelineStateJSON(phase: "reveal"))
        #expect(model.standings.map(\.roundPoints) == [1250, 0])
    }

    @Test("round points only show at the reveal")
    func noRoundPointsOutsideReveal() {
        let model = model(WireFixtures.quizFinishedStateJSON())
        #expect(model.standings.allSatisfy { $0.roundPoints == nil && $0.rankChange == nil })
    }

    @Test("everyone on the top score wins, once anyone scored")
    func winners() {
        let tie = reveal(
            players: [player("A", 40), player("B", 40), player("C", 10)].joined(separator: ",")
        )
        #expect(tie.winners.map(\.name) == ["A", "B"])
        let nobody = reveal(players: [player("A", 0), player("B", 0)].joined(separator: ","))
        #expect(nobody.winners.isEmpty)
    }

    @Test("answer progress per answer type")
    func progress() {
        let choice = model(WireFixtures.quizPublicStateJSON(phase: "answering"))
        #expect(choice.progress.map(\.status) == [.done, .waiting])
        let timeline = model(WireFixtures.quizTimelineStateJSON(phase: "answering"))
        #expect(timeline.progress.map(\.status) == [.done, .partial])
        // A title reveal lists who guessed first, fastest first.
        let hint = model(WireFixtures.quizHintTextStateJSON(phase: "answering"))
        #expect(hint.progress.map(\.name) == ["Bob", "Alice"])
        #expect(hint.progress.map(\.status) == [.done, .waiting])
    }

    @Test("title reveal solvers are listed fastest first")
    func hintProgressOrder() {
        let model = model(
            """
            {"phase":"answering","quiz_type":"title_reveal","answer_type":"hint_text",\
            "round_count":5,"players":[{"name":"A","score":0,"answered":false},\
            {"name":"B","score":0,"answered":true,"solved_rank":2},\
            {"name":"C","score":0,"answered":true,"solved_rank":1}],\
            "current_round":{"round_index":0}}
            """
        )
        #expect(model.progress.map(\.name) == ["C", "B", "A"])
    }

    @Test("late joiners are left out of the round's progress")
    func lateJoinersSkipRound() {
        let model = model(
            """
            {"phase":"answering","quiz_type":"guess_the_song","answer_type":"multiple_choice",\
            "round_count":5,"players":[{"name":"A","score":0,"active_from_round":0},\
            {"name":"B","score":0,"active_from_round":3}],\
            "current_round":{"round_index":2,"suggestions":[]}}
            """
        )
        #expect(model.progress.map(\.name) == ["A"])
    }

    @Test("the late-join code shows during a round, except the last one")
    func lateJoin() {
        let timeline = model(WireFixtures.quizTimelineStateJSON(phase: "answering"))
        #expect(timeline.lateJoinURL == "http://mass.local:8095/?join=ABCDEFGH2345")
        let lastRound = WireFixtures.quizTimelineStateJSON(phase: "answering")
            .replacingOccurrences(of: "\"round_count\":6", with: "\"round_count\":2")
        #expect(model(lastRound).isFinalRound)
        #expect(model(lastRound).lateJoinURL == nil)
        let finished = model(WireFixtures.quizFinishedStateJSON())
        #expect(finished.joinURL != nil)
        #expect(finished.lateJoinURL == nil)
        #expect(model(WireFixtures.quizPublicStateJSON(phase: "answering")).lateJoinURL == nil)
    }

    @Test("a revealed option lists the round's players who picked it")
    func pickers() {
        let model = model(WireFixtures.quizPublicStateJSON(phase: "reveal"))
        #expect(model.pickers(of: "s1") == ["Alice"])
        #expect(model.pickers(of: "s3") == ["Bob"])
        #expect(model.pickers(of: "s2").isEmpty)
    }

    @Test("only award kinds this display can name are shown")
    func knownAwards() {
        let model = model(WireFixtures.quizFinishedStateJSON())
        #expect(model.awards.map(\.kind) == [.fastest, .mostCorrect, .streak, .closestCall])
    }

    @Test("the lobby lists players alphabetically")
    func lobbyPlayers() {
        let model = reveal(
            players: [player("charlie", 0), player("Bob", 0), player("alice", 0)]
                .joined(separator: ",")
        )
        #expect(model.lobbyPlayers == ["alice", "Bob", "charlie"])
    }
}

@Suite("Music Quiz countdowns")
struct MusicQuizCountdownTests {
    @Test("a countdown reads in seconds below a minute and as m:ss from one")
    func labels() {
        #expect(quizCountdownLabel(59) == "59s")
        #expect(quizCountdownLabel(60) == "1:00")
        #expect(quizCountdownLabel(245) == "4:05")
    }

    @Test("a countdown ticks just after each new whole second before the deadline")
    func ticksOnDeadlinePhase() {
        let deadline = 1_753_221_030.37
        let now = Date(timeIntervalSince1970: deadline - 12.8)
        let ticks = Array(
            quizCountdownSchedule(until: deadline).entries(from: now, mode: .normal).prefix(4)
        )
        // The first tick is the last one before now, so the current value shows at once.
        #expect(ticks[0] <= now && now.timeIntervalSince(ticks[0]) < 1)
        #expect(ticks.map { quizSecondsLeft(until: deadline, at: $0) } == [13, 12, 11, 10])
        for tick in ticks {
            let left = deadline - tick.timeIntervalSince1970
            let sinceChange = left.rounded(.up) - left
            #expect(sinceChange > 0 && sinceChange < 0.1)
        }
    }
}

@MainActor
@Suite("Music Quiz answer layouts")
struct MusicQuizAnswerLayoutTests {
    @Test("a timeline that fits is centred, with every card at least the minimum width")
    func timelineFits() {
        let layout = QuizTimelineLayout(count: 5, width: 1600, highlightedIndex: nil)
        #expect(layout.cardWidth == QuizTimelineLayout.maxCardWidth)
        #expect(layout.offset == (1600 - (5 * 250 + 4 * QuizTimelineLayout.spacing)) / 2)
        #expect(!layout.cutsLeading && !layout.cutsTrailing)
        #expect(
            QuizTimelineLayout(count: 15, width: 1600, highlightedIndex: nil).cardWidth
                >= QuizTimelineLayout.minCardWidth
        )
    }

    @Test("a long timeline shows its oldest entries while answering")
    func longTimelineAnswering() {
        let layout = QuizTimelineLayout(count: 21, width: 1600, highlightedIndex: nil)
        #expect(layout.cardWidth == QuizTimelineLayout.minCardWidth)
        #expect(layout.offset == 0)
        #expect(!layout.cutsLeading && layout.cutsTrailing)
    }

    @Test("the highlighted entry is always fully inside the strip")
    func highlightVisible() {
        for width: CGFloat in [912, 1600] {
            for count in 1...101 {
                for index in 0..<count {
                    let layout = QuizTimelineLayout(
                        count: count, width: width, highlightedIndex: index
                    )
                    let start =
                        layout.offset
                        + CGFloat(index) * (layout.cardWidth + QuizTimelineLayout.spacing)
                    #expect(
                        start >= -0.001 && start + layout.cardWidth <= width + 0.001,
                        "entry \(index) of \(count) in \(width) pt"
                    )
                }
            }
        }
    }

    @Test("a highlight near the newest end keeps the row against the right edge")
    func highlightNearEnd() {
        let layout = QuizTimelineLayout(count: 21, width: 912, highlightedIndex: 19)
        #expect(layout.cutsLeading && !layout.cutsTrailing)
        #expect(layout.offset == 912 - (21 * 96 + 20 * QuizTimelineLayout.spacing))
    }

    @Test("a highlight near the oldest end keeps the row against the left edge")
    func highlightNearStart() {
        let layout = QuizTimelineLayout(count: 21, width: 912, highlightedIndex: 1)
        #expect(!layout.cutsLeading && layout.cutsTrailing)
        #expect(layout.offset == 0)
    }

    @Test("the reveal lists pickers under the labels only when picks crowd a label")
    func picksUnderLabels() {
        #expect(!QuizOptionsGrid.stacksPickers(pickerCounts: [1, 2, 0, 2]))
        #expect(QuizOptionsGrid.stacksPickers(pickerCounts: [1, 3, 0, 1]))
        #expect(QuizOptionsGrid.stacksPickers(pickerCounts: [0, 62]))
        // More options than four keep the picks beside the labels.
        #expect(!QuizOptionsGrid.stacksPickers(pickerCounts: [5, 5, 0, 1, 1]))
    }

    @Test("while answering, 2 to 12 options take at most four columns and three rows")
    func optionsWhileAnswering() {
        let columns = (2...12).map { QuizOptionsLayout(count: $0, revealed: false).columns }
        #expect(columns == [2, 2, 2, 3, 3, 4, 4, 3, 4, 4, 4])
        for count in 2...12 {
            let layout = QuizOptionsLayout(count: count, revealed: false)
            let rows = (count + layout.columns - 1) / layout.columns
            #expect(rows <= (count > 8 ? 3 : 2), "\(count) options")
            #expect(layout.labelLines == 2, "\(count) options")
            #expect(!layout.compactsHero, "\(count) options")
        }
    }

    @Test("at the reveal, more than four options get one smaller line each, cut short at full size")
    func optionsAtReveal() {
        let roomy = QuizOptionsLayout(count: 4, revealed: true)
        for count in 2...4 {
            #expect(QuizOptionsLayout(count: count, revealed: true).labelLines == 2)
        }
        for count in 5...12 {
            let layout = QuizOptionsLayout(count: count, revealed: true)
            #expect(layout.columns == 2, "\(count) options")
            #expect(layout.labelLines == 1, "\(count) options")
            #expect(layout.labelMinimumScale == 1, "\(count) options")
            #expect(layout.labelSize < roomy.labelSize, "\(count) options")
        }
    }

    @Test("the reveal draws its answer smaller only above four rows of options")
    func compactRevealHero() {
        let compact = (2...12).filter { QuizOptionsLayout(count: $0, revealed: true).compactsHero }
        #expect(compact == [9, 10, 11, 12])
    }
}

@MainActor
@Suite("Music Quiz lobby layout")
struct MusicQuizLobbyLayoutTests {
    /// The player box of the lobby on a 1080p TV, next to the join code.
    let box = CGSize(width: 930, height: 334)

    @Test("every player gets a chip when they all fit")
    func everyoneFits() {
        let grid = QuizLobbyGrid(count: 24, size: box)
        #expect(grid.visibleCount == 24)
        #expect(grid.hiddenCount == 0)
    }

    @Test("players who do not fit are counted on the last place")
    func crowdIsCounted() {
        // Eight columns of three rows.
        for count in [25, 30, 100] {
            let grid = QuizLobbyGrid(count: count, size: box)
            #expect(grid.visibleCount == 23, "\(count) players")
            #expect(grid.hiddenCount == count - 23, "\(count) players")
        }
    }
}
