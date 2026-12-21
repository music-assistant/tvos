import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@Suite("Karaoke lyrics")
struct KaraokeLyricsTests {
    private let song = """
        [ar:Neon Tides]
        [ti:Sunset Parade]
        [00:01.50]Hello sunset
        [00:04.00][00:20.25]Chorus line
        [00:08.00]
        [00:16.00]Back again
        """

    @Test("Parses timestamps, tags and repeated lines in time order")
    func parse() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: song))
        let sung = lyrics.lines.filter { !$0.isBreak }
        #expect(sung.map(\.text) == ["Hello sunset", "Chorus line", "Back again", "Chorus line"])
        #expect(sung.map(\.time) == [1.5, 4, 16, 20.25])
        #expect(lyrics.lines.map(\.id) == Array(lyrics.lines.indices))
    }

    @Test("A long silence marked by an empty line becomes a break")
    func breakMarker() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: song))
        let breaks = lyrics.lines.filter(\.isBreak)
        #expect(breaks.count == 1)
        #expect(breaks.first?.time == 8)
        #expect(breaks.first?.breakEnd == 16)
    }

    @Test("A short silence stays without a break")
    func shortSilence() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: "[00:01]One\n[00:03]\n[00:06]Two"))
        #expect(!lyrics.lines.contains { $0.isBreak })
    }

    @Test("A late first line gets a break leading into it")
    func introBreak() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: "[00:24.00]Late start\n[00:28]Next"))
        #expect(lyrics.lines.first?.isBreak == true)
        #expect(lyrics.lines.first?.time == 19)
        #expect(lyrics.lines.first?.breakEnd == 24)
        #expect(lyrics.showsIntro(at: 8.9))
        #expect(!lyrics.showsIntro(at: 9))
    }

    @Test("An early first line shows no intro")
    func noIntro() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: song))
        #expect(!lyrics.lines.first!.isBreak)
        #expect(!lyrics.showsIntro(at: 0))
    }

    @Test("Text without timed lines has no karaoke lyrics")
    func untimed() {
        #expect(KaraokeLyrics(lrc: "[ar:Someone]\nJust words\n[00:05]") == nil)
        #expect(KaraokeLyrics(TrackLyrics(plain: "Just words", synced: nil)) == nil)
    }

    @Test("Synced text wins; timed plain text is the fallback")
    func sources() throws {
        let synced = try #require(
            KaraokeLyrics(TrackLyrics(plain: "[00:01]Plain", synced: "[00:01]Synced"))
        )
        #expect(synced.lines.first?.text == "Synced")
        let plain = try #require(KaraokeLyrics(TrackLyrics(plain: "[00:01]Plain", synced: nil)))
        #expect(plain.lines.first?.text == "Plain")
    }

    @Test("The lit row follows the position, ahead by the highlight lead")
    func activeIndex() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: song))
        #expect(lyrics.activeIndex(at: 1, highlightAhead: false) == nil)
        #expect(lyrics.activeIndex(at: 1, highlightAhead: true) == 0)
        #expect(lyrics.activeIndex(at: 3.9, highlightAhead: false) == 0)
        #expect(lyrics.activeIndex(at: 3.6, highlightAhead: true) == 1)
        #expect(lyrics.activeIndex(at: 10, highlightAhead: false) == 2)
        #expect(lyrics.activeIndex(at: 300, highlightAhead: false) == lyrics.lines.count - 1)
    }

    @Test("Break notes fill up over the break")
    func litNotes() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: song))
        let index = try #require(lyrics.lines.firstIndex { $0.isBreak })
        #expect(lyrics.litNotes(inBreakAt: index, at: 8, highlightAhead: false) == 0)
        #expect(lyrics.litNotes(inBreakAt: index, at: 12, highlightAhead: false) == 3)
        #expect(lyrics.litNotes(inBreakAt: index, at: 16, highlightAhead: false) == 7)
        #expect(lyrics.litNotes(inBreakAt: index, at: 15.5, highlightAhead: true) == 7)
        #expect(lyrics.litNotes(inBreakAt: 0, at: 12, highlightAhead: false) == 0)
    }

    @Test("Change positions cover the intro, every row and every note")
    func changePositions() throws {
        let lyrics = try #require(KaraokeLyrics(lrc: "[00:24]Late start\n[00:28]Next"))
        let plain = lyrics.changePositions(highlightAhead: false)
        #expect(plain.first == 9)
        #expect(plain.count == 1 + 3 + KaraokeLyrics.noteCount)
        #expect(plain == plain.sorted())
        #expect(plain.contains(24) && plain.contains(28))
        let ahead = lyrics.changePositions(highlightAhead: true)
        #expect(ahead.contains(23.5) && ahead.contains(27.5))
    }
}
