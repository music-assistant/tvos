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

/// A player's revealed answer summary (`player.last_answer`), multiple-choice shape.
public struct QuizLastAnswer: Codable, Sendable, Equatable {
    public let suggestionId: String?
    public let correct: Bool?
    public let points: Int?

    enum CodingKeys: String, CodingKey {
        case suggestionId = "suggestion_id"
        case correct, points
    }

    public init(suggestionId: String? = nil, correct: Bool? = nil, points: Int? = nil) {
        self.suggestionId = suggestionId
        self.correct = correct
        self.points = points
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
    /// Revealed answer summary (multiple-choice), present only when revealed.
    public let lastAnswer: QuizLastAnswer?

    public var id: String { name }

    enum CodingKeys: String, CodingKey {
        case name, score, ready
        case activeFromRound = "active_from_round"
        case answered
        case lastAnswer = "last_answer"
    }

    public init(
        name: String,
        score: Int = 0,
        ready: Bool = false,
        activeFromRound: Int? = nil,
        answered: Bool? = nil,
        lastAnswer: QuizLastAnswer? = nil
    ) {
        self.name = name
        self.score = score
        self.ready = ready
        self.activeFromRound = activeFromRound
        self.answered = answered
        self.lastAnswer = lastAnswer
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        score = try container.decodeIfPresent(Int.self, forKey: .score) ?? 0
        ready = try container.decodeIfPresent(Bool.self, forKey: .ready) ?? false
        activeFromRound = try container.decodeIfPresent(Int.self, forKey: .activeFromRound)
        answered = try container.decodeIfPresent(Bool.self, forKey: .answered)
        lastAnswer = try container.decodeIfPresent(QuizLastAnswer.self, forKey: .lastAnswer)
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
        revealedEntry: QuizTimelineEntry? = nil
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
        currentRound: QuizRound? = nil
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
