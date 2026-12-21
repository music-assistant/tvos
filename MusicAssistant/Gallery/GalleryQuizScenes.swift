#if DEBUG
import Foundation
import MusicAssistantKit

extension GalleryScene {
    /// The public quiz state of a quiz scene, shaped as the server sends it;
    /// nil for the scene without a game.
    func quizState(now: Date) throws -> QuizState? {
        typealias F = GalleryFixtures
        switch self {
        case .quizWaiting:
            return nil
        case .quizPreparing:
            return try F.quizState(
                phase: "lobby", now: now, players: lobbyPlayers(5), preparing: true
            )
        case .quizLobby:
            return try F.quizState(
                phase: "lobby", now: now, players: lobbyPlayers(5), autoStartIn: 25
            )
        case .quizLobbyTwo:
            return try F.quizState(phase: "lobby", now: now, players: lobbyPlayers(2))
        case .quizLobbyTwelve:
            return try F.quizState(
                phase: "lobby", now: now, players: lobbyPlayers(12), quizType: "trivia",
                roundCount: 10, extra: ["suggestion_count": 4, "language": "en"]
            )
        case .quizLobbyThirty, .quizLobbyHundred:
            return try F.quizState(phase: "lobby", now: now, players: lobbyPlayers(crowdSize))
        case .quizAnswering:
            let answered: Set = ["Alice", "Charlie", "Eve"]
            let players = zip(F.quizNames.prefix(5), [2100, 2400, 1500, 900, 1200]).map {
                F.quizPlayer($0, score: $1, fields: F.choiceFields(answered: answered.contains($0)))
            }
            return try F.quizState(
                phase: "answering", now: now, players: players,
                round: F.quizRound(now: now, deadlineIn: 18, revealed: false)
            )
        case .quizReveal:
            return try songReveal(now: now, results: [
                ("Alice", 2100, "s2", 1000), ("Bob", 2400, "s4", 0), ("Charlie", 1500, "s2", 750),
                ("Dana", 900, "s1", 0), ("Eve", 1200, "s2", 500),
            ])
        case .quizRevealTwo:
            return try songReveal(now: now, results: [
                ("Alice", 1800, "s2", 1000), ("Bob", 2000, "s3", 0),
            ])
        case .quizRevealTwelve:
            return try songReveal(now: now, results: twelveResults, lateJoiner: "Lena")
        case .quizRevealThirty, .quizRevealHundred:
            return try songReveal(now: now, results: crowdResults)
        case .quizAnsweringSixOptions, .quizAnsweringNineOptions, .quizAnsweringTwelveOptions,
            .quizRevealSixOptions, .quizRevealNineOptions, .quizRevealTwelveOptions,
            .quizTriviaAnsweringSixOptions, .quizTriviaAnsweringNineOptions,
            .quizTriviaAnsweringTwelveOptions, .quizTriviaRevealSixOptions,
            .quizTriviaRevealNineOptions, .quizTriviaRevealTwelveOptions:
            return try manyOptions(now: now)
        case .quizTriviaAnswering:
            let players = F.quizNames.enumerated().map { index, name in
                F.quizPlayer(
                    name, score: 1000 - index * 70,
                    fields: F.choiceFields(answered: index % 3 != 2)
                )
            }
            var round = F.quizRoundBase(
                now: now, index: 1, deadlineIn: 6, question: Self.triviaQuestion
            )
            round["suggestions"] = Self.triviaSuggestions
            return try F.quizState(
                phase: "answering", now: now, players: players, round: round, quizType: "trivia",
                roundCount: 10, extra: ["suggestion_count": 4, "language": "en"]
            )
        case .quizTriviaReveal:
            let results: [(String, Int, String, Int)] = [
                ("Alice", 3100, "t1", 1000), ("Bob", 2900, "t3", 0), ("Charlie", 2200, "t1", 667),
                ("Dana", 2000, "t1", 333), ("Eve", 1500, "t2", 0), ("Frank", 800, "t4", 0),
            ]
            var round = F.quizRoundBase(
                now: now, index: 4, deadlineIn: -2, autoAdvanceIn: 7,
                question: Self.triviaQuestion
            )
            round["suggestions"] = Self.triviaSuggestions
            round["correct_suggestion_id"] = "t1"
            round.merge(
                F.quizRevealFields(
                    now: now, answerLabel: "The Quiet Hours", track: nil,
                    fastest: ("Alice", 2.8), correct: 3, total: 6
                )
            ) { _, new in new }
            round["image_url"] = NSNull()
            return try F.quizState(
                phase: "reveal", now: now, players: choicePlayers(results), round: round,
                quizType: "trivia", roundCount: 10,
                extra: ["suggestion_count": 4, "language": "en", "play_reveal_audio": true]
            )
        case .quizTimelineAnswering:
            let progress: [(String, Int, Bool, Bool)] = [
                ("Alice", 2250, true, true), ("Bob", 1800, true, false),
                ("Charlie", 2600, true, true), ("Dana", 900, false, false),
                ("Eve", 1250, true, false),
            ]
            let players = progress.map { name, score, placed, answered in
                F.quizPlayer(name, score: score, fields: timelineProgress(placed, answered))
            }
            var round = F.quizRoundBase(now: now, index: 4, deadlineIn: 21)
            round["timeline"] = Self.timeline(including: false)
            round["bonus_definitions"] = [["bonus_type": "artist", "mode": "free_text"]]
            return try F.quizState(
                phase: "answering", now: now, players: players, round: round,
                quizType: "music_timeline", answerType: "timeline", name: "Decades Night",
                roundCount: 6, extra: Self.timelineConfig
            )
        case .quizTimelineReveal:
            let results: [(String, Int, Bool, Int, Int?)] = [
                ("Alice", 2250, true, 1000, 250), ("Bob", 1800, false, 0, nil),
                ("Charlie", 2600, true, 1000, 0), ("Dana", 900, false, 0, 250),
                ("Eve", 1250, true, 1000, nil),
            ]
            let players = results.map { name, before, placedRight, points, artist in
                var answer: [String: Any] = [
                    "placement": [
                        "previous_entry_id": "glass-horizon", "next_entry_id": "velvet-static",
                        "correct": placedRight, "points": points,
                    ]
                ]
                if let artist { answer["artist"] = ["correct": artist > 0, "points": artist] }
                var fields = timelineProgress(true, true)
                fields["last_answer"] = answer
                return F.quizPlayer(
                    name, score: before + points + (artist ?? 0), fields: fields
                )
            }
            var round = F.quizRoundBase(now: now, index: 4, deadlineIn: -3, autoAdvanceIn: 8)
            round["timeline"] = Self.timeline(including: true)
            round["bonus_definitions"] = [["bonus_type": "artist", "mode": "free_text"]]
            round["revealed_entry"] = F.timelineEntry(F.paperSatellites, year: 1997)
            round.merge(
                F.quizRevealFields(
                    now: now, answerLabel: "The Quiet Hours - Paper Satellites",
                    track: F.paperSatellites, fastest: ("Charlie", 5.7), correct: 3, total: 5
                )
            ) { _, new in new }
            return try F.quizState(
                phase: "reveal", now: now, players: players, round: round,
                quizType: "music_timeline", answerType: "timeline", name: "Decades Night",
                roundCount: 6, extra: Self.timelineConfig
            )
        case .quizTimelineAnsweringLong, .quizTimelineRevealLong:
            let revealed = self == .quizTimelineRevealLong
            let timeline = Self.longTimeline
            let scores = [9800, 8600, 7900, 6400, 5100]
            let players = zip(F.quizNames, scores).enumerated().map { index, player in
                var fields = timelineProgress(revealed || index < 4, revealed || index < 2)
                if revealed {
                    // Bob and Dana placed it right.
                    let right = index == 1 || index == 3
                    fields["last_answer"] = [
                        "placement": ["correct": right, "points": right ? 1000 : 0]
                    ]
                }
                return F.quizPlayer(player.0, score: player.1, fields: fields)
            }
            var round = F.quizRoundBase(
                now: now, index: timeline.count - (revealed ? 2 : 1),
                deadlineIn: revealed ? -3 : 21, autoAdvanceIn: revealed ? 8 : nil
            )
            round["timeline"] = timeline
            round["bonus_definitions"] = [["bonus_type": "artist", "mode": "free_text"]]
            if revealed {
                round["revealed_entry"] = timeline[timeline.count - 2]
                round.merge(
                    F.quizRevealFields(
                        now: now, answerLabel: "The Quiet Hours - Paper Satellites",
                        track: F.paperSatellites, fastest: ("Bob", 4.9), correct: 2, total: 5
                    )
                ) { _, new in new }
            }
            return try F.quizState(
                phase: revealed ? "reveal" : "answering", now: now, players: players,
                round: round, quizType: "music_timeline", answerType: "timeline",
                name: "Decades Night", roundCount: 24, extra: Self.timelineConfig
            )
        case .quizTitleRevealAnswering:
            let solved: [String: Int] = ["Charlie": 1, "Alice": 2]
            let players = zip(F.quizNames.prefix(5), [3200, 2100, 2900, 1700, 800]).map {
                name, score in
                F.quizPlayer(
                    name, score: score,
                    fields: [
                        "answered": solved[name] != nil, "solved_rank": solved[name] as Any,
                    ]
                )
            }
            var round = F.quizRoundBase(now: now, index: 2, deadlineIn: 14)
            round.merge(Self.titleMask(revealed: false)) { _, new in new }
            return try F.quizState(
                phase: "answering", now: now, players: players, round: round,
                quizType: "title_reveal", answerType: "hint_text", name: nil, roundCount: 5,
                extra: Self.titleRevealConfig
            )
        case .quizTitleRevealReveal:
            let results: [(String, Int, Int?)] = [
                ("Alice", 2100, 760), ("Bob", 3200, nil), ("Charlie", 2900, 1205),
                ("Dana", 1700, nil), ("Eve", 800, nil),
            ]
            let solved: [String: Int] = ["Charlie": 1, "Alice": 2]
            let players = results.map { name, before, points in
                F.quizPlayer(
                    name, score: before + (points ?? 0),
                    fields: [
                        "answered": points != nil, "solved_rank": solved[name] as Any,
                        "last_answer": ["correct": points != nil, "points": points ?? 0],
                    ]
                )
            }
            var round = F.quizRoundBase(now: now, index: 2, deadlineIn: -1, autoAdvanceIn: 9)
            round.merge(Self.titleMask(revealed: true)) { _, new in new }
            round.merge(
                F.quizRevealFields(
                    now: now, answerLabel: "Juno & The Lanterns - Sunset Parade",
                    track: F.sunsetParade, fastest: ("Charlie", 4.2), correct: 2, total: 5
                )
            ) { _, new in new }
            return try F.quizState(
                phase: "reveal", now: now, players: players, round: round,
                quizType: "title_reveal", answerType: "hint_text", name: nil, roundCount: 5,
                extra: Self.titleRevealConfig
            )
        case .quizGenericAnswering:
            let players = zip(F.quizNames.prefix(4), [1400, 1100, 900, 300]).map {
                F.quizPlayer($0, score: $1, fields: ["answered": $0 != "Dana"])
            }
            let round = F.quizRoundBase(
                now: now, index: 1, deadlineIn: 20,
                question: "In which year was this song released?"
            )
            return try F.quizState(
                phase: "answering", now: now, players: players, round: round,
                quizType: "year_guess", answerType: "slider", roundCount: 5, extra: [:]
            )
        case .quizGenericReveal:
            let results: [(String, Int, Int)] = [
                ("Alice", 1400, 800), ("Bob", 1100, 0), ("Charlie", 900, 950), ("Dana", 300, 0),
            ]
            let players = results.map { name, before, points in
                F.quizPlayer(
                    name, score: before + points,
                    fields: [
                        "answered": true,
                        "last_answer": ["correct": points > 0, "points": points],
                    ]
                )
            }
            var round = F.quizRoundBase(
                now: now, index: 1, deadlineIn: -2, autoAdvanceIn: 6,
                question: "In which year was this song released?"
            )
            round.merge(
                F.quizRevealFields(
                    now: now, answerLabel: "1997", track: F.paperSatellites,
                    fastest: ("Charlie", 6.1), correct: 2, total: 4
                )
            ) { _, new in new }
            return try F.quizState(
                phase: "reveal", now: now, players: players, round: round,
                quizType: "year_guess", answerType: "slider", roundCount: 5, extra: [:]
            )
        case .quizFinished:
            return try finished(now: now, scores: [6400, 4800, 5900, 3900, 2600, 1200])
        case .quizFinishedTwo:
            return try finished(now: now, scores: [5200, 4100])
        case .quizFinishedTwelve:
            return try finished(
                now: now,
                scores: [6100, 5800, 7300, 4400, 5800, 3900, 3100, 2700, 2200, 1500, 900, 400]
            )
        case .quizFinishedThirty, .quizFinishedHundred:
            let scores = (0..<crowdSize).map { max(0, 7300 - $0 * 70 - $0 % 4 * 20) }
            return try finished(now: now, scores: scores)
        case .quizFinishedNoWinner:
            return try finished(now: now, scores: [0, 0, 0, 0])
        default:
            throw GalleryQuizError.notAQuizScene
        }
    }

    // MARK: - Private

    private enum GalleryQuizError: Error {
        case notAQuizScene
    }

    private static let triviaQuestion =
        "Which band released the album “Low Orbit”, featuring the single “Paper Satellites”?"

    private static var triviaSuggestions: [[String: Any]] {
        [
            ["suggestion_id": "t1", "label": "The Quiet Hours"],
            ["suggestion_id": "t2", "label": "Aurora Vale"],
            ["suggestion_id": "t3", "label": "Northern Line Collective"],
            ["suggestion_id": "t4", "label": "Juno & The Lanterns"],
        ]
    }

    /// Wrong guess-the-song options, labelled as the server labels them.
    private static let songDistractors = [
        "Mira Okafor - Copper Coast", "The Lowland Choir - Harbor Lights",
        "Elsa Varga - Paper Moons", "Tomas Reyes - Cinder Road",
        "The Fair Weathers - Blue Meridian (Acoustic Version)", "Noor Haddad - Static Garden",
        "Northern Line Collective - Everything We Left at the Harbour",
        "Ilse Brandt - Night Ferry", "Selma Rhodes, Ivo Brandt - Neon Tides",
        "Kai Moreno - Velvet Static", "Juno & The Lanterns - Driftwood",
    ]

    /// Wrong answers to `triviaQuestion`.
    private static let triviaDistractors = [
        "Aurora Vale", "Northern Line Collective", "Juno & The Lanterns", "The Lowland Choir",
        "Mira Okafor & The Tidewater Orchestra", "The Fair Weathers", "Kai Moreno", "The Kestrels",
        "Selma Rhodes", "Paper Moons", "Static Garden",
    ]

    private static var timelineConfig: [String: Any] {
        [
            "artist_bonus_mode": "free_text", "title_bonus_mode": "off",
        ]
    }

    private static var titleRevealConfig: [String: Any] {
        [
            "hint_speed": "normal", "typo_tolerance": "normal", "artist_bonus_mode": "off",
        ]
    }

    /// Twelve players' (name, score before, pick, points) of a guess-the-song reveal.
    private var twelveResults: [(String, Int, String, Int)] {
        let before = [2600, 2400, 2350, 2100, 1900, 1800, 1500, 1200, 1100, 900, 600, 0]
        var awarded = 0
        return GalleryFixtures.quizNames.enumerated().map { index, name in
            let right = index % 3 != 1 && name != "Lena"
            let points = right ? 1000 - 100 * awarded : 0
            if right { awarded += 1 }
            return (name, before[index], right ? "s2" : ["s1", "s3", "s4"][index % 3], points)
        }
    }

    /// Players in the crowded scenes.
    private var crowdSize: Int {
        switch self {
        case .quizLobbyHundred, .quizRevealHundred, .quizFinishedHundred: 100
        default: 30
        }
    }

    /// Answer options in the many-options scenes.
    private var optionCount: Int {
        switch self {
        case .quizAnsweringSixOptions, .quizRevealSixOptions, .quizTriviaAnsweringSixOptions,
            .quizTriviaRevealSixOptions:
            6
        case .quizAnsweringNineOptions, .quizRevealNineOptions, .quizTriviaAnsweringNineOptions,
            .quizTriviaRevealNineOptions:
            9
        default: 12
        }
    }

    /// A crowd's (name, score before, pick, points) of a guess-the-song reveal:
    /// every third player picks a wrong option.
    private var crowdResults: [(String, Int, String, Int)] {
        var awarded = 0
        return GalleryFixtures.quizCrowd(crowdSize).enumerated().map { index, name in
            let right = index % 3 != 1
            let points = right ? max(1000 - 10 * awarded, 200) : 0
            if right { awarded += 1 }
            let pick = right ? "s2" : ["s1", "s3", "s4"][index / 3 % 3]
            return (name, max(0, 3000 - index * 30), pick, points)
        }
    }

    /// A guess-the-song or trivia round with `optionCount` options, answering or
    /// revealed; the right option is the second to last.
    private func manyOptions(now: Date) throws -> QuizState {
        typealias F = GalleryFixtures
        let trivia = [
            .quizTriviaAnsweringSixOptions, .quizTriviaAnsweringNineOptions,
            .quizTriviaAnsweringTwelveOptions, .quizTriviaRevealSixOptions,
            .quizTriviaRevealNineOptions, .quizTriviaRevealTwelveOptions,
        ].contains(self)
        let revealed = [
            .quizRevealSixOptions, .quizRevealNineOptions, .quizRevealTwelveOptions,
            .quizTriviaRevealSixOptions, .quizTriviaRevealNineOptions,
            .quizTriviaRevealTwelveOptions,
        ].contains(self)
        let correctLabel = trivia ? "The Quiet Hours" : "Aurora Vale - Glass Horizon"
        let distractors = trivia ? Self.triviaDistractors : Self.songDistractors
        var labels = Array(distractors.prefix(optionCount - 1))
        labels.insert(correctLabel, at: optionCount - 2)
        let ids = labels.indices.map { "o\($0 + 1)" }
        let correctId = ids[optionCount - 2]
        let wrongIds = ids.filter { $0 != correctId }
        var round = F.quizRoundBase(
            now: now, index: 2, deadlineIn: revealed ? -2 : 17,
            autoAdvanceIn: revealed ? 9 : nil, question: trivia ? Self.triviaQuestion : nil
        )
        round["suggestions"] = zip(ids, labels).map { ["suggestion_id": $0, "label": $1] }
        let players: [[String: Any]]
        if revealed {
            var awarded = 0
            let results = F.quizNames.enumerated().map { index, name in
                let right = index % 3 != 1
                let points = right ? 1000 - 80 * awarded : 0
                if right { awarded += 1 }
                let pick = right ? correctId : wrongIds[index * 2 % wrongIds.count]
                return (name, 2600 - index * 150, pick, points)
            }
            players = choicePlayers(results, roundIndex: 2)
            round["correct_suggestion_id"] = correctId
            round.merge(
                F.quizRevealFields(
                    now: now, answerLabel: correctLabel, track: trivia ? nil : F.glassHorizon,
                    fastest: ("Alice", 3.1), correct: results.filter { $0.3 > 0 }.count,
                    total: results.count
                )
            ) { _, new in new }
            if trivia { round["image_url"] = NSNull() }
        } else {
            players = F.quizNames.enumerated().map { index, name in
                F.quizPlayer(
                    name, score: 2600 - index * 150,
                    fields: F.choiceFields(answered: index % 4 != 3)
                )
            }
        }
        var config: [String: Any] = ["suggestion_count": optionCount]
        if trivia { config["language"] = "en" }
        return try F.quizState(
            phase: revealed ? "reveal" : "answering", now: now, players: players, round: round,
            quizType: trivia ? "trivia" : "guess_the_song", roundCount: 10, extra: config
        )
    }

    /// The shared timeline, with the round's song placed once revealed.
    private static func timeline(including revealed: Bool) -> [[String: Any]] {
        typealias F = GalleryFixtures
        var entries = [
            F.timelineEntry(F.copperCoast, year: 1978, anchor: true),
            F.timelineEntry(F.glassHorizon, year: 1991),
            F.timelineEntry(F.velvetStatic, year: 2004),
            F.timelineEntry(F.neonTides, year: 2016),
        ]
        if revealed {
            entries.insert(F.timelineEntry(F.paperSatellites, year: 1997), at: 2)
        }
        return entries
    }

    /// The shared timeline of a 20-round game at its reveal, oldest first; the
    /// second-newest entry is the song the long reveal scene reveals.
    private static var longTimeline: [[String: Any]] {
        let songs: [(String, String)] = [
            ("Copper Coast", "Mira Okafor"), ("Harbor Lights", "The Lowland Choir"),
            ("Paper Moons", "Elsa Varga"), ("Cinder Road", "Tomas Reyes"),
            ("Blue Meridian", "The Fair Weathers"), ("Static Garden", "Noor Haddad"),
            ("Glass Horizon", "Aurora Vale"), ("Night Ferry", "Ilse Brandt"),
            ("Signal Fires", "The Quiet Hours"), ("Velvet Static", "Kai Moreno"),
            ("Driftwood", "Juno & The Lanterns"), ("Silver Lining", "Owen Marsh"),
            ("Afterimage", "Lina Sato"), ("Northbound", "The Kestrels"),
            ("Neon Tides", "Selma Rhodes, Ivo Brandt"), ("Low Orbit", "The Quiet Hours"),
            ("Saltwater", "Mira Okafor"), ("Golden Hour", "Juno & The Lanterns"),
            ("Small Hours", "Ada Lindqvist"), ("Paper Satellites", "The Quiet Hours"),
            ("Open Water", "Rafael Duarte"),
        ]
        return songs.enumerated().map { index, song in
            let (title, artist) = song
            let id = "long-\(index)"
            return [
                "entry_id": id, "release_year": 1962 + index * 3, "title": title,
                "artist": artist, "track_uri": "library://track/\(id)",
                "image_url": "/imageproxy/gallery-\(id)?size=512", "is_anchor": index == 0,
            ]
        }
    }

    /// The hint-text round fields for "Sunset Parade".
    private static func titleMask(revealed: Bool) -> [String: Any] {
        let title = Array("Sunset Parade").map(String.init)
        let shown: Set = [0, 2, 7, 10]
        let mask: [Any] = title.enumerated().map { index, character in
            revealed || character == " " || shown.contains(index) ? character as Any : NSNull()
        }
        var fields: [String: Any] = [
            "mask": mask, "revealed_count": 4, "hint_count": 8, "allowed_typos": 1,
            "artist_bonus": false,
        ]
        if revealed { fields["solution"] = "Sunset Parade" }
        return fields
    }

    private func lobbyPlayers(_ count: Int) -> [[String: Any]] {
        GalleryFixtures.quizCrowd(count).map {
            GalleryFixtures.quizPlayer($0, score: 0, fields: ["answered": false])
        }
    }

    private func timelineProgress(_ placed: Bool, _ answered: Bool) -> [String: Any] {
        [
            "answered": answered, "placed": placed, "artist_bonus_answered": answered,
            "title_bonus_answered": false,
        ]
    }

    /// Multiple-choice players from (name, score before, pick, points); the last
    /// `lateJoiner` joined during this round and only plays from the next one.
    private func choicePlayers(
        _ results: [(String, Int, String, Int)], lateJoiner: String? = nil, roundIndex: Int = 3
    ) -> [[String: Any]] {
        results.map { name, before, pick, points in
            if name == lateJoiner {
                return GalleryFixtures.quizPlayer(
                    name, score: before, activeFromRound: roundIndex + 1,
                    fields: GalleryFixtures.choiceFields(answered: false)
                )
            }
            return GalleryFixtures.quizPlayer(
                name, score: before + points,
                fields: GalleryFixtures.choiceFields(answered: true, pick: pick, points: points)
            )
        }
    }

    private func songReveal(
        now: Date, results: [(String, Int, String, Int)], lateJoiner: String? = nil
    ) throws -> QuizState {
        let players = choicePlayers(results, lateJoiner: lateJoiner)
        let correct = results.filter { $0.3 > 0 }.count
        let total = results.count - (lateJoiner == nil ? 0 : 1)
        return try GalleryFixtures.quizState(
            phase: "reveal", now: now, players: players,
            round: GalleryFixtures.quizRound(
                now: now, deadlineIn: -2, revealed: true, autoAdvanceIn: 9, correct: correct,
                total: total
            )
        )
    }

    private func finished(now: Date, scores: [Int]) throws -> QuizState {
        typealias F = GalleryFixtures
        let names = F.quizCrowd(scores.count)
        let players = zip(names, scores).map {
            F.quizPlayer($0, score: $1, fields: F.choiceFields(answered: true, pick: "s2", points: 0))
        }
        let anyScore = scores.contains { $0 > 0 }
        let awards: [[String: Any]] =
            anyScore
            ? [
                ["kind": "fastest", "names": [names[0]], "value": 2.1],
                ["kind": "most_correct", "names": [names[0]], "value": 6],
                ["kind": "streak", "names": Array(names.suffix(2)), "value": 4],
                ["kind": "closest_call", "names": [names[1]], "value": 0.8],
            ] : []
        return try F.quizState(
            phase: "finished", now: now, players: players,
            round: F.quizRound(now: now, index: 7, deadlineIn: -20, revealed: true),
            awards: awards
        )
    }
}
#endif
