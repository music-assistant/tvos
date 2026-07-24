import SwiftUI
import MusicAssistantKit

/// Fullscreen Now Playing dashboard, designed for TV viewing distance.
/// Display-only: no focusable controls, Menu/Back exits per system default.
struct NowPlayingView: View {
    let model: NowPlayingModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @State private var artwork: UIImage?
    @State private var artworkURL: URL?

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                background
                content(size: geometry.size)
            }
        }
        .ignoresSafeArea()
        .task(id: model.artworkURL(origin: serverOrigin)) {
            await loadArtwork()
        }
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            Color.black
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 90)
                    .opacity(0.45)
                    .transition(.opacity)
            }
            LinearGradient(
                colors: [.black.opacity(0.25), .black.opacity(0.65)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(.easeInOut(duration: 1.2), value: artwork)
    }

    // MARK: - Content

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        let presentation = model.presentation
        switch presentation.kind {
        case .nothingPlaying:
            nothingPlaying(presentation: presentation)
        case .playing:
            playing(presentation: presentation, size: size)
        }
    }

    private func nothingPlaying(presentation: NowPlayingPresentation) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "music.note")
                .font(.system(size: 90, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
            Text("Nothing playing")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.55))
            if let playerName = presentation.playerName {
                Text(playerName)
                    .font(.title3)
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    private func playing(presentation: NowPlayingPresentation, size: CGSize) -> some View {
        HStack(spacing: 80) {
            artworkView(side: min(size.height * 0.55, size.width * 0.38))
            VStack(alignment: .leading, spacing: 0) {
                Spacer()
                trackInfo(presentation: presentation)
                Spacer()
                bottomBar(presentation: presentation)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 120)
        .padding(.vertical, 90)
    }

    private func artworkView(side: CGFloat) -> some View {
        Group {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 24)
                        .fill(.white.opacity(0.06))
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.3, weight: .light))
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .shadow(color: .black.opacity(0.55), radius: 40, y: 18)
    }

    private func trackInfo(presentation: NowPlayingPresentation) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(presentation.title)
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
                .minimumScaleFactor(0.6)
            if let artist = presentation.artistLine {
                Text(artist)
                    .font(.system(size: 42, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
            if let album = presentation.albumLine {
                Text(album)
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
        }
    }

    private func bottomBar(presentation: NowPlayingPresentation) -> some View {
        VStack(alignment: .leading, spacing: 26) {
            progressSection(presentation: presentation)
            HStack(spacing: 16) {
                Image(systemName: stateGlyph(presentation.playbackState))
                    .font(.system(size: 28, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.65))
                if let next = presentation.upNext, presentation.playbackState != .idle {
                    Text("Up next: \(next.artistLine.map { "\($0) — \(next.title)" } ?? next.title)")
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
                Spacer()
                if let playerName = presentation.playerName {
                    Text(playerName)
                        .font(.system(size: 26))
                        .foregroundStyle(.white.opacity(0.35))
                }
            }
        }
    }

    @ViewBuilder
    private func progressSection(presentation: NowPlayingPresentation) -> some View {
        // Redraw twice per second; the position is recomputed from the anchor
        // every tick, never accumulated locally.
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let elapsed = model.anchor?.displayElapsed(
                at: context.date, duration: presentation.duration
            )
            VStack(alignment: .leading, spacing: 12) {
                progressBar(
                    fraction: model.anchor?.fraction(
                        at: context.date, duration: presentation.duration
                    )
                )
                HStack {
                    Text(Self.timestamp(elapsed ?? 0))
                    Spacer()
                    if let duration = presentation.duration, duration > 0 {
                        Text("-" + Self.timestamp(max(0, duration - (elapsed ?? 0))))
                    }
                }
                .font(.system(size: 26, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    @ViewBuilder
    private func progressBar(fraction: Double?) -> some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.white.opacity(0.14))
                if let fraction {
                    Capsule()
                        .fill(.white.opacity(0.75))
                        .frame(width: max(8, geometry.size.width * fraction))
                }
            }
        }
        .frame(height: 10)
    }

    private func stateGlyph(_ state: PlaybackState) -> String {
        switch state {
        case .playing: "play.fill"
        case .paused: "pause.fill"
        case .idle, .unknown: "stop.fill"
        }
    }

    static func timestamp(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    // MARK: - Artwork loading

    private func loadArtwork() async {
        let url = model.artworkURL(origin: serverOrigin)
        guard url != artworkURL else { return }
        artworkURL = url
        guard let url else {
            artwork = nil
            return
        }
        // Failures fall back to the placeholder (artwork stays nil).
        let image = await artworkLoader.image(for: url)
        if !Task.isCancelled, artworkURL == url {
            artwork = image
        }
    }
}
