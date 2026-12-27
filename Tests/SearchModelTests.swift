import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

/// A connection whose search answers the test gives by hand, in any order.
@MainActor
private final class SearchConnection: MACommandSending {
    private(set) var queries: [String] = []
    private(set) var limits: [JSONValue?] = []
    private var waiting: [String: CheckedContinuation<JSONValue, Error>] = [:]

    func rawRequest(_ command: String, args: [String: JSONValue]?) async throws -> JSONValue {
        let query = args?["search_query"]?.stringValue ?? ""
        return try await withCheckedThrowingContinuation {
            waiting[query] = $0
            queries.append(query)
            limits.append(args?["limit"])
        }
    }

    func answer(_ query: String, tracks: [String]) {
        let items = tracks.map { name in
            JSONValue.object(["name": .string(name), "uri": .string("library://track/\(name)")])
        }
        waiting.removeValue(forKey: query)?.resume(returning: .object(["tracks": .array(items)]))
    }

    func fail(_ query: String) {
        waiting.removeValue(forKey: query)?.resume(throwing: MAClientError.notConnected)
    }
}

/// A delay that lasts until the test ends it, and then throws when cancelled, like
/// `Task.sleep`.
@MainActor
private final class HeldDelay {
    private(set) var durations: [Duration] = []
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func sleep(_ duration: Duration) async throws {
        await withCheckedContinuation {
            durations.append(duration)
            waiting.append($0)
        }
        try Task.checkCancellation()
    }

    func endAll() {
        waiting.forEach { $0.resume() }
        waiting = []
    }
}

@MainActor
@Suite("Search")
struct SearchModelTests {
    private let connection = SearchConnection()

    private func makeModel() -> SearchModel {
        let model = SearchModel(sleep: { _ in try Task.checkCancellation() })
        model.connect(to: connection)
        return model
    }

    /// Let the search tasks run until `condition` holds.
    private func waitUntil(
        _ description: String, _ condition: () -> Bool,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async {
        for _ in 0..<10_000 {
            if condition() { return }
            await Task.yield()
        }
        Issue.record("timed out waiting until \(description)", sourceLocation: sourceLocation)
    }

    /// Give work that should not happen the time to happen.
    private func settle() async {
        for _ in 0..<100 { await Task.yield() }
    }

    private func titles(_ state: SearchModel.State) -> [String]? {
        guard case .results(let shelves) = state else { return nil }
        return shelves.flatMap(\.items).map(\.title)
    }

    @Test("a text of one character is not searched for, spaces around it do not count")
    func minimumLength() async {
        let model = makeModel()
        for text in ["a", " a ", "  "] {
            model.text = text
            #expect(model.state == .idle)
        }
        await settle()
        #expect(connection.queries.isEmpty)

        model.text = " ab"
        #expect(model.state == .searching)
        await waitUntil("the search is sent") { !connection.queries.isEmpty }
        #expect(connection.queries == ["ab"])
        #expect(connection.limits == [.int(10)])
        connection.answer("ab", tracks: ["Abba"])
        await waitUntil("the results show") { titles(model.state) == ["Abba"] }

        // A space after the text is the same search.
        model.text = " ab "
        #expect(titles(model.state) == ["Abba"])
        model.text = "a"
        #expect(model.state == .idle)
    }

    @Test("only the text that stayed the same for the delay is searched for")
    func delay() async {
        let delay = HeldDelay()
        let model = SearchModel(sleep: { try await delay.sleep($0) })
        model.connect(to: connection)
        for (count, text) in ["ni", "nig", "night"].enumerated() {
            model.text = text
            await waitUntil("the delay runs") { delay.durations.count == count + 1 }
        }
        await settle()
        #expect(connection.queries.isEmpty)
        #expect(delay.durations.last == .milliseconds(800))

        delay.endAll()
        await waitUntil("the search is sent") { !connection.queries.isEmpty }
        await settle()
        #expect(connection.queries == ["night"])
        connection.answer("night", tracks: [])
        await waitUntil("the answer is in") { model.state == .nothingFound }
    }

    @Test("an answer or a failure for an older text is ignored, whenever it comes",
        arguments: [true, false])
    func oldAnswer(fails: Bool) async {
        let model = makeModel()
        func endOldSearch(_ query: String) {
            if fails { connection.fail(query) } else { connection.answer(query, tracks: ["Old"]) }
        }
        for text in ["ab", "abc", "abcd"] {
            model.text = text
            await waitUntil("\(text) is sent") { connection.queries.last == text }
        }
        endOldSearch("ab")
        await settle()
        #expect(model.state == .searching)
        connection.answer("abcd", tracks: ["New"])
        await waitUntil("the results show") { titles(model.state) == ["New"] }
        endOldSearch("abc")
        await settle()
        #expect(titles(model.state) == ["New"])
    }

    @Test("a failed search says so and another text tries again")
    func failure() async {
        let model = makeModel()
        model.text = "ab"
        await waitUntil("the search is sent") { !connection.queries.isEmpty }
        connection.fail("ab")
        await waitUntil("the failure shows") { model.state == .failed }
        model.text = "abc"
        #expect(model.state == .searching)
        await waitUntil("the next search is sent") { connection.queries.count == 2 }
        connection.answer("abc", tracks: ["Abc"])
        await waitUntil("the results show") { titles(model.state) == ["Abc"] }
    }

    @Test("a search without a connection fails")
    func notConnected() async {
        let model = SearchModel(sleep: { _ in })
        model.text = "ab"
        await waitUntil("the failure shows") { model.state == .failed }
    }

    @Test("the results become shelves in a fixed order, with only what can be played")
    func shelves() throws {
        let results = try decode(
            """
            {"radio":[{"name":"Station","uri":"library://radio/1"}],
            "playlists":[{"name":"No uri"},{"name":"Empty uri","uri":""}],
            "albums":[{"name":"Album","uri":"library://album/1"}],
            "artists":[{"name":"Artist","uri":"library://artist/1"}],
            "tracks":[{"name":"No uri"},{"name":"Track","uri":"library://track/1"}]}
            """
        )
        let shelves = SearchShelf.shelves(of: results)
        #expect(shelves.map(\.kind) == [.tracks, .artists, .albums, .radio])
        #expect(shelves.map { $0.items.map(\.title) } == [["Track"], ["Artist"], ["Album"], ["Station"]])
        #expect(shelves.map(\.kind.title) == ["Tracks", "Artists", "Albums", "Radio"])
    }

    @Test("an answer with nothing to play reads as nothing found")
    func nothingPlayable() throws {
        #expect(SearchShelf.shelves(of: try decode(#"{"tracks":[{"name":"No uri"}]}"#)).isEmpty)
    }

    @Test("a card shows the version, the artists of tracks and albums, and VoiceOver adds the kind")
    func cardTexts() throws {
        let shelves = SearchShelf.shelves(of: try decode(WireFixtures.searchResultsJSON))
        let items = shelves.compactMap(\.items.first)
        #expect(
            items.map(\.title)
                == ["Song Title (Live)", "Artist One", "Album Name (Deluxe Edition)", "Road Trip", "Radio One"]
        )
        #expect(items.map(\.artists) == ["Artist One, Artist Two", nil, "Artist One", nil, nil])
        #expect(
            items.map(\.accessibilityDescription)
                == [
                    "Artist One, Artist Two, Track", "Artist", "Artist One, Album", "Playlist",
                    "Radio station",
                ]
        )
        let origin = URL(string: "http://192.0.2.10:8095")!
        #expect(
            items.map { $0.artworkURL(origin: origin, size: 512)?.path }
                == ["album1", "artist1", "album1", "playlist1", "radio1"].map { "/imageproxy/\($0)" }
        )
        #expect(shelves[0].items[1].artworkURL(origin: origin, size: 512) == nil)
    }

    private func decode(_ json: String) throws -> SearchResults {
        try JSONDecoder().decode(SearchResults.self, from: Data(json.utf8))
    }
}
