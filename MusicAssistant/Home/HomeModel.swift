import Foundation
import MusicAssistantKit

/// State of the home screen: the connection of the home session, the signed-in
/// user, the server's optional features and the players.
@MainActor
@Observable
final class HomeModel {
    /// The home session's connection as the home screen presents it.
    enum Connection: Equatable {
        /// Not connected yet since the session started.
        case connecting
        case connected
        /// The connection dropped; the session is retrying.
        case reconnecting
        /// Several attempts in a row failed; the session keeps retrying.
        case unreachable
        /// The server did not accept the sign-in; the session stopped.
        case signInFailed
    }

    /// Something on the home screen a dashboard was opened from.
    enum Item: Hashable {
        case player(String)
        case party
        case musicQuiz
    }

    /// Failed attempts in a row after which the server counts as unreachable.
    static let unreachableAfterAttempts = 3

    private(set) var connection: Connection = .connecting
    /// Display name of the signed-in user, known once connected.
    private(set) var userName: String?
    /// Whether the server runs the Party plugin.
    private(set) var hasParty = false
    /// Whether the server runs the Music Quiz plugin.
    private(set) var hasMusicQuiz = false
    /// The item of the dashboard last shown, to focus it again on return.
    var lastOpened: Item?
    /// The player opened from home last, also after something else was opened.
    var lastOpenedPlayerId: String?
    /// The screens pushed on top of home. Kept while a dashboard opened from home shows.
    var path: [HomeRoute] = []
    /// The search screen's state.
    let search: SearchModel
    /// The players and their queues, kept live by the home session.
    let players: PlayerPickerModel

    init(
        players: PlayerPickerModel = PlayerPickerModel(), search: SearchModel = SearchModel()
    ) {
        self.players = players
        self.search = search
    }

    /// The player cards: this device first, the others alphabetical so they never
    /// move around.
    var playerEntries: [PlayerListEntry] {
        players.entries(selectedPlayerId: nil)
    }

    /// The item focus should start on: the last opened one while it is still
    /// shown, otherwise the first playing player, otherwise the first player.
    var preferredFocus: Item? {
        let entries = playerEntries
        if let lastOpened, isShown(lastOpened, entries: entries) {
            return lastOpened
        }
        let player = entries.first { $0.playbackState == .playing } ?? entries.first
        return player.map { .player($0.playerId) }
    }

    /// The player a search result plays on: `chosenId` while it is listed, otherwise
    /// this device, the player opened last, the first playing one or the first one.
    /// Nil without players.
    func searchPlayer(chosenId: String?) -> PlayerListEntry? {
        let entries = playerEntries
        return entries.first { $0.playerId == chosenId }
            ?? entries.first { $0.isThisDevice }
            ?? entries.first { $0.playerId == lastOpenedPlayerId }
            ?? entries.first { $0.playbackState == .playing }
            ?? entries.first
    }

    /// Reduce a status of the home session. Whether a failed sign-in also
    /// removed the saved sign-in is the app's to decide.
    func apply(_ status: MASessionStatus) {
        switch status {
        case .connected(_, let auth):
            connection = .connected
            userName = auth.user?.displayName ?? auth.user?.username
        case .reconnecting(let attempt, _):
            if attempt + 1 >= Self.unreachableAfterAttempts {
                connection = .unreachable
            } else if connection == .connected {
                connection = .reconnecting
            }
        case .stopped(.authFailed):
            connection = .signInFailed
        case .connecting, .stopped(.requested):
            break
        }
    }

    /// Derive the optional features from the server's loaded providers.
    func applyProviders(_ providers: [ProviderInstance]) {
        let domains = Set(providers.map(\.domain))
        hasParty = domains.contains("party")
        hasMusicQuiz = domains.contains("music_quiz")
    }

    // MARK: - Private

    private func isShown(_ item: Item, entries: [PlayerListEntry]) -> Bool {
        switch item {
        case .player(let id): entries.contains { $0.playerId == id }
        case .party: hasParty
        case .musicQuiz: hasMusicQuiz
        }
    }
}
