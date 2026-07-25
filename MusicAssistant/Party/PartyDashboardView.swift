import MusicAssistantKit
import SwiftUI

/// Fullscreen Party dashboard, designed for TV viewing distance.
///
/// The big screen is the room's display: a join QR with the party name and a
/// hint on one side, the current playback (artwork, title, artist, progress) on
/// the other, over the same dark blurred-artwork backdrop as Now Playing.
struct PartyDashboardView: View {
    let model: PartyDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @State private var artwork: UIImage?
    @State private var artworkURL: URL?

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 90) {
                joinPanel
                    .frame(width: min(geometry.size.width * 0.4, 720))
                playbackPanel(size: geometry.size)
                    .frame(maxWidth: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .dashboardContentPadding()
        }
        .dashboardBackground { background }
        .task(id: model.playback?.artworkURL(origin: serverOrigin)) {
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
                    .opacity(0.4)
                    .transition(.opacity)
            }
            LinearGradient(
                colors: [.black.opacity(0.3), .black.opacity(0.7)],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(.easeInOut(duration: 1.2), value: artwork)
    }

    // MARK: - Join panel (QR + party name)

    private var joinPanel: some View {
        VStack(alignment: .leading, spacing: 40) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 10) {
                Text("PARTY")
                    .font(.system(size: 22, weight: .semibold))
                    .tracking(4)
                    .foregroundStyle(.white.opacity(0.4))
                Text(model.title)
                    .font(.system(size: 58, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
            }
            qrCard
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var qrCard: some View {
        if let content = model.qrContent, let image = QRCodeGenerator.image(from: content) {
            HStack(spacing: 32) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 240, height: 240)
                    .padding(20)
                    .background(.white, in: RoundedRectangle(cornerRadius: 20))
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "qrcode")
                        .font(.system(size: 34, weight: .regular))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(model.joinHint)
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.white.opacity(0.8))
                        .lineLimit(4)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } else {
            // Guest access disabled (no join URL): show the party identity only.
            HStack(spacing: 20) {
                Image(systemName: "hifispeaker.2.fill")
                    .font(.system(size: 40, weight: .light))
                    .foregroundStyle(.white.opacity(0.5))
                Text("Guest joining is turned off")
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }

    // MARK: - Playback panel

    @ViewBuilder
    private func playbackPanel(size: CGSize) -> some View {
        let presentation = model.playback?.presentation
        if let presentation, presentation.kind == .playing {
            playing(presentation: presentation, size: size)
        } else {
            nothingPlaying
        }
    }

    private func playing(presentation: NowPlayingPresentation, size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 34) {
            Spacer(minLength: 0)
            artworkView(side: min(size.height * 0.4, size.width * 0.28))
            VStack(alignment: .leading, spacing: 14) {
                Text(presentation.title)
                    .font(.system(size: 52, weight: .bold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                if let artist = presentation.artistLine {
                    Text(artist)
                        .font(.system(size: 36, weight: .medium))
                        .foregroundStyle(.white.opacity(0.72))
                        .lineLimit(1)
                }
                if let album = presentation.albumLine {
                    Text(album)
                        .font(.system(size: 28))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                }
            }
            if model.showsProgressBar, presentation.playbackState != .idle {
                progressBar(presentation: presentation)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func artworkView(side: CGFloat) -> some View {
        Group {
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 22)
                        .fill(.white.opacity(0.06))
                    Image(systemName: "music.note")
                        .font(.system(size: side * 0.3, weight: .light))
                        .foregroundStyle(.white.opacity(0.25))
                }
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.5), radius: 36, y: 16)
    }

    @ViewBuilder
    private func progressBar(presentation: NowPlayingPresentation) -> some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { context in
            let fraction = model.playback?.anchor?.fraction(
                at: context.date, duration: presentation.duration
            )
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.14))
                    if let fraction {
                        Capsule()
                            .fill(.white.opacity(0.75))
                            .frame(width: max(6, geometry.size.width * fraction))
                    }
                }
            }
            .frame(height: 8)
        }
        .frame(height: 8)
    }

    private var nothingPlaying: some View {
        VStack(spacing: 22) {
            Image(systemName: "music.note.list")
                .font(.system(size: 80, weight: .light))
                .foregroundStyle(.white.opacity(0.3))
            Text("Nothing playing yet")
                .font(.title2)
                .foregroundStyle(.white.opacity(0.5))
            Text("Scan the code to add the first song")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.35))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Artwork loading

    private func loadArtwork() async {
        let url = model.playback?.artworkURL(origin: serverOrigin)
        guard url != artworkURL else { return }
        artworkURL = url
        guard let url else {
            artwork = nil
            return
        }
        let image = await artworkLoader.image(for: url)
        if !Task.isCancelled, artworkURL == url {
            artwork = image
        }
    }
}
