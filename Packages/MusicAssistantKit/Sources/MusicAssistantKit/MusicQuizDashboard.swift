import Foundation

/// Phase of a Music Quiz game; unknown values decode to `.unknown`.
public enum QuizPhase: String, Sendable, Equatable {
    case lobby
    case answering
    case reveal
    case finished
    case unknown
}

extension QuizPhase: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = QuizPhase(rawValue: raw) ?? .unknown
    }
}

/// Answer strategy of a Music Quiz game; unknown values decode to `.unknown`.
public enum QuizAnswerType: String, Sendable, Equatable {
    case multipleChoice = "multiple_choice"
    case timeline
    case hintText = "hint_text"
    case unknown
}

extension QuizAnswerType: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = QuizAnswerType(rawValue: raw) ?? .unknown
    }
}

/// One selectable answer in a multiple-choice round (`suggestions[]`).
public struct QuizSuggestion: Codable, Sendable, Equatable, Identifiable {
    public let suggestionId: String
    public let label: String

    public var id: String { suggestionId }

    enum CodingKeys: String, CodingKey {
        case suggestionId = "suggestion_id"
        case label
    }

    public init(suggestionId: String, label: String) {
        self.suggestionId = suggestionId
        self.label = label
    }
}

/// A revealed entry on the shared chronological timeline (`timeline[]`).
public struct QuizTimelineEntry: Codable, Sendable, Equatable, Identifiable {
    public let entryId: String
    public let releaseYear: Int?
    public let title: String?
    public let artist: String?
    public let trackUri: String?
    public let imageUrl: String?
    public let isAnchor: Bool

    public var id: String { entryId }

    enum CodingKeys: String, CodingKey {
        case entryId = "entry_id"
        case releaseYear = "release_year"
        case title, artist
        case trackUri = "track_uri"
        case imageUrl = "image_url"
        case isAnchor = "is_anchor"
    }

    public init(
        entryId: String,
        releaseYear: Int? = nil,
        title: String? = nil,
        artist: String? = nil,
        trackUri: String? = nil,
        imageUrl: String? = nil,
        isAnchor: Bool = false
    ) {
        self.entryId = entryId
        self.releaseYear = releaseYear
        self.title = title
        self.artist = artist
        self.trackUri = trackUri
        self.imageUrl = imageUrl
        self.isAnchor = isAnchor
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        entryId = try container.decode(String.self, forKey: .entryId)
        releaseYear = try container.decodeIfPresent(Int.self, forKey: .releaseYear)
        title = try container.decodeIfPresent(String.self, forKey: .title)
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
        trackUri = try container.decodeIfPresent(String.self, forKey: .trackUri)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        isAnchor = try container.decodeIfPresent(Bool.self, forKey: .isAnchor) ?? false
    }
}

/// The revealed outcome of one part of a timeline answer (its placement or a bonus).
public struct QuizAnswerPart: Codable, Sendable, Equatable {
    public let correct: Bool?
    public let points: Int?

    public init(correct: Bool? = nil, points: Int? = nil) {
        self.correct = correct
        self.points = points
    }
}

/// A player's revealed answer summary (`player.last_answer`).
///
/// Multiple-choice and hint-text rounds fill `correct`/`points` (multiple
/// choice also `suggestionId`); timeline rounds fill `placement` plus the
/// optional `artist` and `title` bonuses.
public struct QuizLastAnswer: Codable, Sendable, Equatable {
    public let suggestionId: String?
    public let correct: Bool?
    public let points: Int?
    public let placement: QuizAnswerPart?
    public let artist: QuizAnswerPart?
    public let title: QuizAnswerPart?

    /// Points won this round, bonuses included.
    public var totalPoints: Int {
        if let placement {
            return [placement, artist, title].compactMap { $0?.points }.reduce(0, +)
        }
        return points ?? 0
    }

    /// Whether the main answer (the pick, the title or the placement) was right.
    public var isCorrect: Bool { placement?.correct ?? correct ?? false }

    enum CodingKeys: String, CodingKey {
        case suggestionId = "suggestion_id"
        case correct, points, placement, artist, title
    }

    public init(
        suggestionId: String? = nil,
        correct: Bool? = nil,
        points: Int? = nil,
        placement: QuizAnswerPart? = nil,
        artist: QuizAnswerPart? = nil,
        title: QuizAnswerPart? = nil
    ) {
        self.suggestionId = suggestionId
        self.correct = correct
        self.points = points
        self.placement = placement
        self.artist = artist
        self.title = title
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        suggestionId = container.decodeLeniently(String.self, forKey: .suggestionId)
        correct = container.decodeLeniently(Bool.self, forKey: .correct)
        points = container.decodeLeniently(Int.self, forKey: .points)
        placement = container.decodeLeniently(QuizAnswerPart.self, forKey: .placement)
        artist = container.decodeLeniently(QuizAnswerPart.self, forKey: .artist)
        title = container.decodeLeniently(QuizAnswerPart.self, forKey: .title)
    }
}

/// The quickest correct answer of a revealed round (`current_round.fastest`).
public struct QuizFastestAnswer: Codable, Sendable, Equatable {
    public let name: String
    public let seconds: Double

    public init(name: String, seconds: Double) {
        self.name = name
        self.seconds = seconds
    }
}

/// How many of a revealed round's players got it right (`current_round.result`).
public struct QuizRoundResult: Codable, Sendable, Equatable {
    public let correct: Int
    public let total: Int

    public init(correct: Int, total: Int) {
        self.correct = correct
        self.total = total
    }
}

/// Kind of an end-of-game award; unknown values decode to `.unknown`.
public enum QuizAwardKind: String, Sendable, Equatable {
    case fastest
    case mostCorrect = "most_correct"
    case streak
    case closestCall = "closest_call"
    case unknown
}

extension QuizAwardKind: Codable {
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = QuizAwardKind(rawValue: raw) ?? .unknown
    }
}

/// An end-of-game award (`awards[]`), shared by every player tied for it.
///
/// `value` is seconds for `.fastest` and `.closestCall` (time to spare), and a
/// count for `.mostCorrect` and `.streak`.
public struct QuizAward: Codable, Sendable, Equatable {
    public let kind: QuizAwardKind
    public let names: [String]
    public let value: Double

    public init(kind: QuizAwardKind, names: [String], value: Double) {
        self.kind = kind
        self.names = names
        self.value = value
    }
}

/// Public per-player entry in the quiz state (`players[]`). Never carries the
/// private player id — players are keyed by their unique display name.
public struct QuizPlayer: Codable, Sendable, Equatable, Identifiable {
    public let name: String
    public let score: Int
    public let ready: Bool
    public let activeFromRound: Int?
    /// Whether the player has answered the current round (public progress).
    public let answered: Bool?
    /// Revealed answer summary, present only when revealed.
    public let lastAnswer: QuizLastAnswer?
    /// Whether the player has placed the song (timeline rounds; bonuses may follow).
    public let placed: Bool?
    /// 1-based position among the players who guessed the title (hint-text rounds).
    public let solvedRank: Int?

    public var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, score, ready
        case activeFromRound = "active_from_round"
        case answered
        case lastAnswer = "last_answer"
        case placed
        case solvedRank = "solved_rank"
    }

    public init(
        name: String,
        score: Int = 0,
        ready: Bool = false,
        activeFromRound: Int? = nil,
        answered: Bool? = nil,
        lastAnswer: QuizLastAnswer? = nil,
        placed: Bool? = nil,
        solvedRank: Int? = nil
    ) {
        self.name = name
        self.score = score
        self.ready = ready
        self.activeFromRound = activeFromRound
        self.answered = answered
        self.lastAnswer = lastAnswer
        self.placed = placed
        self.solvedRank = solvedRank
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        score = try container.decodeIfPresent(Int.self, forKey: .score) ?? 0
        ready = try container.decodeIfPresent(Bool.self, forKey: .ready) ?? false
        activeFromRound = try container.decodeIfPresent(Int.self, forKey: .activeFromRound)
        answered = try container.decodeIfPresent(Bool.self, forKey: .answered)
        lastAnswer = container.decodeLeniently(QuizLastAnswer.self, forKey: .lastAnswer)
        placed = container.decodeLeniently(Bool.self, forKey: .placed)
        solvedRank = container.decodeLeniently(Int.self, forKey: .solvedRank)
    }
}

/// The current round of a quiz game (`current_round`), redacted while unrevealed.
public struct QuizRound: Codable, Sendable, Equatable {
    public let roundIndex: Int
    public let startedAt: Double?
    /// Absolute answer deadline (epoch seconds), computed by the server.
    public let deadline: Double?
    /// Absolute next-round deadline (epoch seconds) when auto-advance is scheduled.
    public let autoAdvanceAt: Double?
    public let question: String?
    /// Multiple-choice answer options.
    public let suggestions: [QuizSuggestion]?
    /// Correct option id, present only once the round is revealed.
    public let correctSuggestionId: String?
    /// Revealed answer label (song/track title, trivia answer).
    public let answerLabel: String?
    public let trackUri: String?
    public let imageUrl: String?
    public let duration: Double?
    public let endedAt: Double?
    /// Timeline entries (timeline answer type).
    public let timeline: [QuizTimelineEntry]?
    /// The revealed timeline entry, present once revealed (timeline answer type).
    public let revealedEntry: QuizTimelineEntry?
    /// The quickest correct answer, once revealed; nil when nobody was right.
    public let fastest: QuizFastestAnswer?
    /// How many players got it right, once revealed.
    public let result: QuizRoundResult?
    /// The title with every hidden letter as nil (hint-text answer type).
    public let mask: [String?]?
    /// Hints uncovered so far and in total (hint-text answer type).
    public let revealedCount: Int?
    public let hintCount: Int?
    /// Typos a title guess may contain (hint-text answer type).
    public let allowedTypos: Int?

    enum CodingKeys: String, CodingKey {
        case roundIndex = "round_index"
        case startedAt = "started_at"
        case deadline
        case autoAdvanceAt = "auto_advance_at"
        case question, suggestions
        case correctSuggestionId = "correct_suggestion_id"
        case answerLabel = "answer_label"
        case trackUri = "track_uri"
        case imageUrl = "image_url"
        case duration
        case endedAt = "ended_at"
        case timeline
        case revealedEntry = "revealed_entry"
        case fastest, result, mask
        case revealedCount = "revealed_count"
        case hintCount = "hint_count"
        case allowedTypos = "allowed_typos"
    }

    public init(
        roundIndex: Int,
        startedAt: Double? = nil,
        deadline: Double? = nil,
        autoAdvanceAt: Double? = nil,
        question: String? = nil,
        suggestions: [QuizSuggestion]? = nil,
        correctSuggestionId: String? = nil,
        answerLabel: String? = nil,
        trackUri: String? = nil,
        imageUrl: String? = nil,
        duration: Double? = nil,
        endedAt: Double? = nil,
        timeline: [QuizTimelineEntry]? = nil,
        revealedEntry: QuizTimelineEntry? = nil,
        fastest: QuizFastestAnswer? = nil,
        result: QuizRoundResult? = nil,
        mask: [String?]? = nil,
        revealedCount: Int? = nil,
        hintCount: Int? = nil,
        allowedTypos: Int? = nil
    ) {
        self.roundIndex = roundIndex
        self.startedAt = startedAt
        self.deadline = deadline
        self.autoAdvanceAt = autoAdvanceAt
        self.question = question
        self.suggestions = suggestions
        self.correctSuggestionId = correctSuggestionId
        self.answerLabel = answerLabel
        self.trackUri = trackUri
        self.imageUrl = imageUrl
        self.duration = duration
        self.endedAt = endedAt
        self.timeline = timeline
        self.revealedEntry = revealedEntry
        self.fastest = fastest
        self.result = result
        self.mask = mask
        self.revealedCount = revealedCount
        self.hintCount = hintCount
        self.allowedTypos = allowedTypos
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        roundIndex = try container.decodeIfPresent(Int.self, forKey: .roundIndex) ?? 0
        startedAt = try container.decodeIfPresent(Double.self, forKey: .startedAt)
        deadline = try container.decodeIfPresent(Double.self, forKey: .deadline)
        autoAdvanceAt = try container.decodeIfPresent(Double.self, forKey: .autoAdvanceAt)
        question = try container.decodeIfPresent(String.self, forKey: .question)
        suggestions = try container.decodeIfPresent([QuizSuggestion].self, forKey: .suggestions)
        correctSuggestionId = try container.decodeIfPresent(
            String.self, forKey: .correctSuggestionId
        )
        answerLabel = try container.decodeIfPresent(String.self, forKey: .answerLabel)
        trackUri = try container.decodeIfPresent(String.self, forKey: .trackUri)
        imageUrl = try container.decodeIfPresent(String.self, forKey: .imageUrl)
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        endedAt = try container.decodeIfPresent(Double.self, forKey: .endedAt)
        timeline = try container.decodeIfPresent([QuizTimelineEntry].self, forKey: .timeline)
        revealedEntry = try container.decodeIfPresent(
            QuizTimelineEntry.self, forKey: .revealedEntry
        )
        fastest = container.decodeLeniently(QuizFastestAnswer.self, forKey: .fastest)
        result = container.decodeLeniently(QuizRoundResult.self, forKey: .result)
        mask = container.decodeLeniently([String?].self, forKey: .mask)
        revealedCount = container.decodeLeniently(Int.self, forKey: .revealedCount)
        hintCount = container.decodeLeniently(Int.self, forKey: .hintCount)
        allowedTypos = container.decodeLeniently(Int.self, forKey: .allowedTypos)
    }
}

/// The guest-safe public game state (server `_public_state`), broadcast in a
/// `game_updated` event and returned by `music_quiz/public_state`. Decoded
/// tolerantly across quiz/answer types.
public struct QuizState: Codable, Sendable, Equatable {
    public let phase: QuizPhase
    public let name: String?
    public let quizType: String
    public let answerType: QuizAnswerType
    public let mode: String?
    public let roundCount: Int
    public let answerDuration: Int?
    /// Lobby-countdown replay deadline (epoch seconds) when active.
    public let autoStartAt: Double?
    /// Number of answer options per round (multiple-choice games).
    public let suggestionCount: Int?
    public let players: [QuizPlayer]
    public let currentRound: QuizRound?
    /// True while a replay loads its music and first round.
    public let preparing: Bool
    /// Address guests open to join; nil until the server has resolved it.
    public let joinUrl: String?
    /// End-of-game awards, present once the game is finished.
    public let awards: [QuizAward]

    enum CodingKeys: String, CodingKey {
        case phase, name
        case quizType = "quiz_type"
        case answerType = "answer_type"
        case mode
        case roundCount = "round_count"
        case answerDuration = "answer_duration"
        case autoStartAt = "auto_start_at"
        case suggestionCount = "suggestion_count"
        case players
        case currentRound = "current_round"
        case preparing
        case joinUrl = "join_url"
        case awards
    }

    public init(
        phase: QuizPhase,
        name: String? = nil,
        quizType: String = "",
        answerType: QuizAnswerType = .unknown,
        mode: String? = nil,
        roundCount: Int = 0,
        answerDuration: Int? = nil,
        autoStartAt: Double? = nil,
        suggestionCount: Int? = nil,
        players: [QuizPlayer] = [],
        currentRound: QuizRound? = nil,
        preparing: Bool = false,
        joinUrl: String? = nil,
        awards: [QuizAward] = []
    ) {
        self.phase = phase
        self.name = name
        self.quizType = quizType
        self.answerType = answerType
        self.mode = mode
        self.roundCount = roundCount
        self.answerDuration = answerDuration
        self.autoStartAt = autoStartAt
        self.suggestionCount = suggestionCount
        self.players = players
        self.currentRound = currentRound
        self.preparing = preparing
        self.joinUrl = joinUrl
        self.awards = awards
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        phase = try container.decodeIfPresent(QuizPhase.self, forKey: .phase) ?? .unknown
        name = try container.decodeIfPresent(String.self, forKey: .name)
        quizType = try container.decodeIfPresent(String.self, forKey: .quizType) ?? ""
        answerType = try container.decodeIfPresent(QuizAnswerType.self, forKey: .answerType)
            ?? .unknown
        mode = try container.decodeIfPresent(String.self, forKey: .mode)
        roundCount = try container.decodeIfPresent(Int.self, forKey: .roundCount) ?? 0
        answerDuration = try container.decodeIfPresent(Int.self, forKey: .answerDuration)
        autoStartAt = try container.decodeIfPresent(Double.self, forKey: .autoStartAt)
        suggestionCount = try container.decodeIfPresent(Int.self, forKey: .suggestionCount)
        players = try container.decodeIfPresent([QuizPlayer].self, forKey: .players) ?? []
        currentRound = try container.decodeIfPresent(QuizRound.self, forKey: .currentRound)
        preparing = container.decodeLeniently(Bool.self, forKey: .preparing) ?? false
        joinUrl = container.decodeLeniently(String.self, forKey: .joinUrl)
        awards = container.decodeLeniently([QuizAward].self, forKey: .awards) ?? []
    }
}

/// Metadata returned by the guest-safe `music_quiz/info` command. Unlike
/// `QuizState`, this carries no round or per-player detail — only enough to
/// render a join/lobby screen.
public struct QuizGameInfo: Codable, Sendable, Equatable {
    public let name: String?
    public let quizType: String
    public let answerType: QuizAnswerType
    public let phase: QuizPhase
    public let mode: String?
    public let playerCount: Int
    public let roundCount: Int
    public let autoStartAt: Double?
    public let suggestionCount: Int?

    enum CodingKeys: String, CodingKey {
        case name
        case quizType = "quiz_type"
        case answerType = "answer_type"
        case phase, mode
        case playerCount = "player_count"
        case roundCount = "round_count"
        case autoStartAt = "auto_start_at"
        case suggestionCount = "suggestion_count"
    }

    public init(
        name: String? = nil,
        quizType: String = "",
        answerType: QuizAnswerType = .unknown,
        phase: QuizPhase = .unknown,
        mode: String? = nil,
        playerCount: Int = 0,
        roundCount: Int = 0,
        autoStartAt: Double? = nil,
        suggestionCount: Int? = nil
    ) {
        self.name = name
        self.quizType = quizType
        self.answerType = answerType
        self.phase = phase
        self.mode = mode
        self.playerCount = playerCount
        self.roundCount = roundCount
        self.autoStartAt = autoStartAt
        self.suggestionCount = suggestionCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        quizType = try container.decodeIfPresent(String.self, forKey: .quizType) ?? ""
        answerType = try container.decodeIfPresent(QuizAnswerType.self, forKey: .answerType)
            ?? .unknown
        phase = try container.decodeIfPresent(QuizPhase.self, forKey: .phase) ?? .unknown
        mode = try container.decodeIfPresent(String.self, forKey: .mode)
        playerCount = try container.decodeIfPresent(Int.self, forKey: .playerCount) ?? 0
        roundCount = try container.decodeIfPresent(Int.self, forKey: .roundCount) ?? 0
        autoStartAt = try container.decodeIfPresent(Double.self, forKey: .autoStartAt)
        suggestionCount = try container.decodeIfPresent(Int.self, forKey: .suggestionCount)
    }
}

/// A decoded Music Quiz game event, carried inside a `PROVIDER_EVENT`.
public enum MusicQuizEvent: Sendable, Equatable {
    /// The public game state changed.
    case updated(QuizState)
    /// The game was removed (finished/deleted/provider unloaded).
    case removed
}

extension EventMessage {
    /// Interpret this event as a Music Quiz game event, or nil if it is not one.
    ///
    /// Music Quiz broadcasts as a `PROVIDER_EVENT` whose `data` is
    /// `{"event": "game_updated", "state": {...}}` or `{"event": "game_removed"}`.
    /// Matching is by the inner event name, so no provider instance id is needed.
    public func musicQuizEvent() -> MusicQuizEvent? {
        guard event == .providerEvent, let data else { return nil }
        guard let inner = data["event"]?.stringValue else { return nil }
        switch inner {
        case "game_updated":
            guard let stateValue = data["state"],
                let encoded = try? JSONEncoder().encode(stateValue),
                let state = try? JSONDecoder().decode(QuizState.self, from: encoded)
            else { return nil }
            return .updated(state)
        case "game_removed":
            return .removed
        default:
            return nil
        }
    }
}

/// Guest-safe read commands for the Music Quiz dashboard.
///
/// The big-screen display is not a participant, so it takes no player id: it
/// fetches the full public state for its initial render and then follows
/// `PROVIDER_EVENT` game updates.
public struct MusicQuizDashboardClient: Sendable {
    private let connection: any MACommandSending

    /// Create a client bound to one authenticated connection.
    ///
    /// :param connection: The authenticated connection commands are sent over.
    public init(connection: any MACommandSending) {
        self.connection = connection
    }

    /// Fetch the full guest-safe public game state (`music_quiz/public_state`).
    ///
    /// Returns the same payload as the `game_updated` broadcast, so a display
    /// can render a running round on cold launch without waiting for an event.
    ///
    /// :returns: The public game state, or nil when no game currently exists.
    public func publicState() async throws -> QuizState? {
        try await decode(QuizState.self, command: "music_quiz/public_state")
    }

    /// Fetch public game metadata (`music_quiz/info`).
    ///
    /// A lightweight alternative to ``publicState()`` for join/lobby screens
    /// that need no round or player detail.
    ///
    /// :returns: The game metadata, or nil when no game currently exists.
    public func gameInfo() async throws -> QuizGameInfo? {
        try await decode(QuizGameInfo.self, command: "music_quiz/info")
    }

    private func decode<T: Decodable>(_ type: T.Type, command: String) async throws -> T? {
        let result = try await connection.rawRequest(command, args: nil)
        if case .null = result { return nil }
        let data = try JSONEncoder().encode(result)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

extension KeyedDecodingContainer {
    /// Decode an optional value, treating a malformed one like a missing one.
    ///
    /// For display-only fields, so a shape change there never costs the whole state.
    fileprivate func decodeLeniently<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
