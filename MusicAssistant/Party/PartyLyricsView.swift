import MusicAssistantKit
import SwiftUI

/// The karaoke area: the current song's synced lyrics with the sung line lit
/// and centred, the song's title before the first line, untimed lyrics moving
/// along with the song, or a note when the song has no lyrics.
struct PartyLyricsView: View {
    let model: PartyDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    var body: some View {
        Group {
            switch model.currentLyrics {
            case .loaded(_, .synced(let lyrics)):
                KaraokeLinesView(
                    lyrics: lyrics,
                    anchor: model.playback?.anchor,
                    highlightAhead: model.config?.highlightAhead ?? true,
                    song: song
                )
            case .loaded(_, .plain(let lines)):
                PlainLyricsView(lines: lines, anchor: model.playback?.anchor, duration: duration)
            case .loading:
                fetching
            // The lookup is about to start: no "no lyrics" note in between.
            case .none where model.entryNeedingLyrics != nil:
                fetching
            case .loaded(_, nil), .none:
                if let entry = model.currentEntry {
                    noLyrics(entry: entry)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var fetching: some View {
        VStack(spacing: 24) {
            ProgressView()
                .accessibilityHidden(true)
            Text("Fetching lyrics…")
                .font(.system(size: 30))
                .foregroundStyle(.white.opacity(0.6))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var song: (title: String, artist: String?) {
        let item = model.currentEntry?.item
        return (
            item?.mediaItem?.name ?? item?.name ?? "",
            item?.mediaItem?.artistNames
        )
    }

    private var duration: Double? {
        let item = model.currentEntry?.item
        return item?.duration ?? item?.mediaItem?.duration
    }

    private func noLyrics(entry: PartyQueueEntry) -> some View {
        VStack(spacing: 30) {
            PartyArtwork(
                url: ImageURLBuilder.artworkURL(
                    item: entry.item, playerMedia: nil, origin: serverOrigin, size: 512
                ),
                loader: artworkLoader, side: 300, cornerRadius: 26
            )
            .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            .accessibilityHidden(true)
            Text("No lyrics for this song")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Synced lyrics. Besides the model changes it is drawn from, the clock redraws
/// it only when the lit line or a break note changes.
private struct KaraokeLinesView: View {
    let lyrics: KaraokeLyrics
    let anchor: ProgressAnchor?
    let highlightAhead: Bool
    let song: (title: String, artist: String?)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.explicit(changeDates)) { context in
            let position = anchor?.elapsed(at: context.date) ?? 0
            let active = lyrics.activeIndex(at: position, highlightAhead: highlightAhead)
            let intro = lyrics.showsIntro(at: position)
            ZStack {
                if intro {
                    introCard
                        .transition(.opacity)
                } else {
                    lines(active: active, position: position)
                        .transition(.opacity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Lyrics"))
                        .accessibilityValue(spokenLine(active: active))
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: intro)
        }
    }

    /// Now, then the moments the display changes while the song plays.
    private var changeDates: [Date] {
        redrawDates(at: lyrics.changePositions(highlightAhead: highlightAhead), anchor: anchor)
    }

    private var introCard: some View {
        VStack(spacing: 18) {
            Text(song.title)
                .font(.system(size: 60, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
            if let artist = song.artist {
                Text(artist)
                    .font(.system(size: 38, weight: .medium))
                    .foregroundStyle(.white.opacity(0.75))
            }
            Text("Lyrics appear when the singing starts…")
                .font(.system(size: 28).italic())
                .foregroundStyle(.white.opacity(0.5))
                .padding(.top, 28)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// The lit line as VoiceOver reads it.
    private func spokenLine(active: Int?) -> Text {
        guard let active, lyrics.lines.indices.contains(active) else { return Text(verbatim: "") }
        let line = lyrics.lines[active]
        return line.isBreak ? Text("Instrumental") : Text(verbatim: line.text)
    }

    private func lines(active: Int?, position: Double) -> some View {
        let focus = active ?? 0
        return GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    VStack(spacing: 26) {
                        ForEach(lyrics.lines) { line in
                            row(line, active: active, position: position)
                                .opacity(Self.opacity(index: line.id, active: active))
                                .visualEffect { content, proxy in
                                    // A row the panel cannot show whole stays hidden, not cut.
                                    let whole = proxy.bounds(of: .scrollView).map {
                                        $0.minY <= 0.5 && $0.maxY >= proxy.size.height - 0.5
                                    }
                                    return content.opacity(whole ?? true ? 1 : 0)
                                }
                                .id(line.id)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, geometry.size.height / 2)
                }
                .scrollDisabled(true)
                .scrollIndicators(.hidden)
                .edgeFade(top: 0.16, bottom: 0.3)
                .onAppear { proxy.scrollTo(focus, anchor: Self.focusAnchor) }
                .onChange(of: focus) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.5)) {
                        proxy.scrollTo(focus, anchor: Self.focusAnchor)
                    }
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: active)
    }

    @ViewBuilder
    private func row(_ line: KaraokeLyrics.Line, active: Int?, position: Double) -> some View {
        if line.isBreak {
            let lit = line.id == active
                ? lyrics.litNotes(inBreakAt: line.id, at: position, highlightAhead: highlightAhead)
                : 0
            HStack(spacing: 18) {
                ForEach(0..<KaraokeLyrics.noteCount, id: \.self) { note in
                    Image(systemName: "music.note")
                        .opacity(note < lit ? 1 : 0.35)
                }
            }
            .font(.system(size: 50, weight: .semibold))
            .foregroundStyle(.white)
        } else {
            Text(line.text)
                .font(.system(size: 58, weight: .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
                .scaleEffect(line.id == active ? 1 : 0.94)
        }
    }

    /// Where the lit line sits: above the middle, as more lines show after it
    /// than before it.
    private static let focusAnchor = UnitPoint(x: 0.5, y: 0.4)

    /// The lit line, the line before it and the two after it show; the rest
    /// are hidden. Before the first line the first three wait, dimmed.
    private static func opacity(index: Int, active: Int?) -> Double {
        guard let active else { return index <= 2 ? 0.35 : 0 }
        switch index - active {
        case 0: return 1
        case 1: return 0.4
        case -1, 2: return 0.16
        default: return 0
        }
    }
}

/// Untimed lyrics in one style, moving along with the song: the part at the
/// song's elapsed share sits in the middle, or the start shows when the song's
/// length is unknown.
private struct PlainLyricsView: View {
    let lines: [String]
    let anchor: ProgressAnchor?
    let duration: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.explicit(redrawDates(at: changePositions, anchor: anchor))) { context in
            let focus = focusLine(at: anchor?.elapsed(at: context.date) ?? 0)
            GeometryReader { geometry in
                ScrollViewReader { proxy in
                    ScrollView(.vertical) {
                        VStack(spacing: 20) {
                            ForEach(lines.indices, id: \.self) { index in
                                Text(lines[index])
                                    .font(.system(size: 44, weight: .semibold))
                                    .foregroundStyle(.white.opacity(0.85))
                                    .multilineTextAlignment(.center)
                                    .id(index)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        // Keeps the first and last line clear of the faded edges.
                        .padding(.vertical, geometry.size.height * Self.fade)
                    }
                    .scrollDisabled(true)
                    .scrollIndicators(.hidden)
                    .edgeFade(top: Self.fade, bottom: Self.fade)
                    .onAppear { proxy.scrollTo(focus, anchor: .center) }
                    .onChange(of: focus) {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 1)) {
                            proxy.scrollTo(focus, anchor: .center)
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Lyrics"))
            .accessibilityValue(Text(verbatim: lines.indices.contains(focus) ? lines[focus] : ""))
        }
    }

    private static let fade = 0.12

    /// Positions at which the next line moves to the middle.
    private var changePositions: [Double] {
        guard let duration, duration > 0, lines.count > 1 else { return [] }
        return (1..<lines.count).map { Double($0) * duration / Double(lines.count) }
    }

    private func focusLine(at position: Double) -> Int {
        guard let duration, duration > 0 else { return 0 }
        return min(lines.count - 1, Int(position / duration * Double(lines.count)))
    }
}

/// Now, then the moments playback reaches `positions` (seconds into the song),
/// for a timeline that redraws when the lyrics display changes.
private func redrawDates(at positions: [Double], anchor: ProgressAnchor?) -> [Date] {
    // Without a past entry the timeline would first draw at the next change.
    let now = Date()
    guard let anchor, anchor.isPlaying, anchor.speed > 0 else { return [now] }
    let position = anchor.elapsed(at: now)
    // A hair late, so the redraw lands past the boundary, never just short.
    return [now] + positions.filter { $0 > position }
        .map { anchor.capturedAt.addingTimeInterval(($0 - anchor.elapsed) / anchor.speed + 0.02) }
}

extension View {
    /// Fade the content out towards the edges instead of cutting it off.
    ///
    /// :param top: Share of the height faded at the top.
    /// :param bottom: Share of the height faded at the bottom.
    fileprivate func edgeFade(top: Double, bottom: Double) -> some View {
        mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: top),
                    .init(color: .black, location: 1 - bottom),
                    .init(color: .clear, location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}
