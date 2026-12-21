import MusicAssistantKit
import SwiftUI

/// The karaoke area: the current song's synced lyrics with the sung line lit
/// and centred, the song's title before the first line, or a note when the
/// song has no synced lyrics.
struct PartyLyricsView: View {
    let model: PartyDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    var body: some View {
        Group {
            switch model.currentLyrics {
            case .loaded(_, let lyrics?):
                KaraokeLinesView(
                    lyrics: lyrics,
                    anchor: model.playback?.anchor,
                    highlightAhead: model.config?.highlightAhead ?? true,
                    song: song
                )
            case .loading:
                VStack(spacing: 24) {
                    ProgressView()
                    Text("Fetching lyrics…")
                        .font(.system(size: 30))
                        .foregroundStyle(.white.opacity(0.6))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loaded(_, nil), .none:
                if let entry = model.currentEntry {
                    noLyrics(entry: entry)
                }
            }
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

    private func noLyrics(entry: PartyQueueEntry) -> some View {
        VStack(spacing: 30) {
            PartyArtwork(
                url: ImageURLBuilder.artworkURL(
                    item: entry.item, playerMedia: nil, origin: serverOrigin, size: 512
                ),
                loader: artworkLoader, side: 300, cornerRadius: 26
            )
            .shadow(color: .black.opacity(0.5), radius: 30, y: 14)
            Text("No lyrics for this song")
                .font(.system(size: 32, weight: .medium))
                .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Synced lyrics, redrawn only when the lit line or a break note changes.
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
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: intro)
        }
    }

    /// Now, then the moments the display changes while the song plays.
    private var changeDates: [Date] {
        // Without a past entry the timeline would first draw at the next change.
        let now = Date()
        guard let anchor, anchor.isPlaying, anchor.speed > 0 else { return [now] }
        let position = anchor.elapsed(at: now)
        // A hair late, so the redraw lands past the boundary, never just short.
        return [now] + lyrics.changePositions(highlightAhead: highlightAhead)
            .filter { $0 > position }
            .map { anchor.capturedAt.addingTimeInterval(($0 - anchor.elapsed) / anchor.speed + 0.02) }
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
                                .id(line.id)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, geometry.size.height / 2)
                }
                .scrollDisabled(true)
                .scrollIndicators(.hidden)
                // Lines fade out towards the edges instead of being cut off.
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.16),
                            .init(color: .black, location: 0.7),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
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
