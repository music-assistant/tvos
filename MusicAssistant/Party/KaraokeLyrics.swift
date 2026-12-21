import Foundation
import MusicAssistantKit

/// Synced (LRC) lyrics prepared for the karaoke display: sung lines with
/// musical breaks between them, and what is lit at a playback position.
public struct KaraokeLyrics: Sendable, Equatable {
    /// One row of the display: a sung line, or a musical break shown as notes.
    public struct Line: Sendable, Equatable, Identifiable {
        public let id: Int
        /// Position in seconds the row becomes current.
        public let time: Double
        public let text: String
        /// Where a musical break ends; nil for a sung line.
        public let breakEnd: Double?

        public var isBreak: Bool { breakEnd != nil }
    }

    /// Notes shown for a musical break.
    public static let noteCount = 7
    /// Seconds a line takes to light up.
    public static let highlightDuration = 0.5
    /// Seconds before the first row that the song intro gives way to the lyrics.
    public static let introAnticipation = 10.0
    /// A first line this late gets a break leading into it.
    static let introBreakLead = 5.0
    /// Shortest silence shown as a break.
    static let minimumBreak = 5.0

    public let lines: [Line]

    /// Lyrics from a track's lyrics text: the LRC text, else plain text that
    /// carries LRC timestamps. Nil when there are no timed lines.
    public init?(_ text: TrackLyrics) {
        if let synced = text.synced, let lyrics = KaraokeLyrics(lrc: synced) {
            self = lyrics
        } else if let plain = text.plain, let lyrics = KaraokeLyrics(lrc: plain) {
            self = lyrics
        } else {
            return nil
        }
    }

    /// Lyrics from LRC text; nil when it has no timed, non-empty line.
    public init?(lrc: String) {
        let timed = lrc.split(whereSeparator: \.isNewline).flatMap(Self.parse)
            .sorted { $0.time < $1.time }
        let sung = timed.filter { !$0.text.isEmpty }
        guard let first = sung.first else { return nil }
        let breakMarkers = timed.filter { $0.text.isEmpty && $0.time > 0 }.map(\.time)

        var rows: [(time: Double, text: String, breakEnd: Double?)] = []
        if first.time >= Self.introBreakLead {
            rows.append((first.time - Self.introBreakLead, "", first.time))
        }
        for (index, line) in sung.enumerated() {
            rows.append((line.time, line.text, nil))
            guard index + 1 < sung.count else { continue }
            let gapEnd = sung[index + 1].time
            if let marker = breakMarkers.first(where: { $0 > line.time && $0 < gapEnd }),
                gapEnd - marker >= Self.minimumBreak
            {
                rows.append((marker, "", gapEnd))
            }
        }
        lines = rows.enumerated().map { index, row in
            Line(id: index, time: row.time, text: row.text, breakEnd: row.breakEnd)
        }
    }

    /// Index of the lit row at `position`, nil before the first one. With
    /// `highlightAhead` a row finishes lighting up at its timestamp.
    public func activeIndex(at position: Double, highlightAhead: Bool) -> Int? {
        let shifted = position + lead(highlightAhead)
        return lines.lastIndex(where: { $0.time <= shifted })
    }

    /// Whether the song intro (title and artist) still shows at `position`.
    public func showsIntro(at position: Double) -> Bool {
        guard let first = lines.first, first.time >= 2 else { return false }
        return position < first.time - Self.introAnticipation
    }

    /// Notes lit in the break at `index` at `position`.
    public func litNotes(inBreakAt index: Int, at position: Double, highlightAhead: Bool) -> Int {
        guard lines.indices.contains(index), let end = lines[index].breakEnd else { return 0 }
        let start = lines[index].time
        let duration = end - lead(highlightAhead) - start
        guard duration > 0 else { return Self.noteCount }
        let progress = max(0, position - start) / duration * Double(Self.noteCount)
        return min(Self.noteCount, Int(progress))
    }

    /// Positions at which the display changes, ascending: the intro ending,
    /// rows lighting up and break notes filling.
    public func changePositions(highlightAhead: Bool) -> [Double] {
        var positions: [Double] = []
        if let first = lines.first, first.time >= 2 {
            positions.append(first.time - Self.introAnticipation)
        }
        let lead = lead(highlightAhead)
        for line in lines {
            positions.append(line.time - lead)
            guard let end = line.breakEnd else { continue }
            let step = (end - lead - line.time) / Double(Self.noteCount)
            guard step > 0 else { continue }
            positions += (1...Self.noteCount).map { line.time + Double($0) * step }
        }
        return positions.sorted()
    }

    // MARK: - Private

    private func lead(_ highlightAhead: Bool) -> Double {
        highlightAhead ? Self.highlightDuration : 0
    }

    /// The (time, text) pairs of one LRC line: one per leading timestamp, none
    /// for an untimed line such as a `[ar:...]` tag.
    private static func parse(_ line: Substring) -> [(time: Double, text: String)] {
        var rest = line[...]
        var times: [Double] = []
        while let match = rest.prefixMatch(of: /\[(\d+):(\d+)(?:[.:](\d+))?\]/) {
            let minutes = Double(match.1) ?? 0
            let seconds = Double(match.2) ?? 0
            let fraction = match.3.flatMap { Double("0.\($0)") } ?? 0
            times.append(minutes * 60 + seconds + fraction)
            rest = rest[match.range.upperBound...]
        }
        let text = rest.trimmingCharacters(in: .whitespaces)
        return times.map { ($0, text) }
    }
}
