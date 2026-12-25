import MusicAssistantKit
import SwiftUI

/// Fullscreen Party dashboard, designed for TV viewing distance.
///
/// The big screen is the room's display: the party name on top, a large join
/// QR on one side and the party queue on the other, over the same dark
/// blurred-artwork backdrop as Now Playing. In karaoke mode the queue gives way
/// to the current song's synced lyrics, with the current and next song below.
/// With anti burn-in on, the two sides swap every ten minutes so the static QR
/// never sits in one place for long.
struct PartyDashboardView: View {
    let model: PartyDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var artwork: UIImage?
    @State private var artworkURL: URL?

    var body: some View {
        // Besides model changes, the clock redraws the layout only when the burn-in swap is due.
        TimelineView(
            .periodic(from: model.burnInEpoch, by: PartyDashboardModel.burnInSwapInterval)
        ) { context in
            let swapped = model.isSwapped(at: context.date)
            VStack(alignment: .leading, spacing: 34) {
                header
                GeometryReader { geometry in
                    main(swapped: swapped, size: geometry.size)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: swapped)
        }
        .dashboardContentPadding()
        .overlay(alignment: .bottomTrailing) {
            Text("Powered by Music Assistant")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
                .padding(.trailing, DashboardMetrics.horizontalInset)
        }
        .dashboardBackground { background }
        .task(id: currentArtworkURL) {
            await loadArtwork()
        }
    }

    // MARK: - Layout

    /// The two columns of the main area, in on-screen order.
    private enum Panel: Hashable {
        case join
        case songs
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("PARTY", comment: "Small caption above the name of the party, in capitals.")
                .font(.system(size: 22, weight: .semibold))
                .tracking(5)
                .foregroundStyle(.white.opacity(0.45))
            Text(model.title)
                .font(.system(size: 56, weight: .bold))
                .foregroundStyle(.white.opacity(0.95))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private func main(swapped: Bool, size: CGSize) -> some View {
        if let qrContent = model.qrContent {
            let panels: [Panel] = swapped ? [.songs, .join] : [.join, .songs]
            HStack(spacing: showsLyrics ? 70 : 100) {
                ForEach(panels, id: \.self) { panel in
                    switch panel {
                    case .join:
                        PartyJoinPanel(
                            content: qrContent, hint: model.joinHint,
                            qrSide: qrSide(for: size)
                        )
                    case .songs:
                        songs
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityElement(children: .contain)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // No join address: the songs take the whole width.
            songs
                .frame(maxWidth: showsLyrics ? .infinity : 1180, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    /// Whether the songs side shows the lyrics above a compact stack: in karaoke
    /// mode, while there are songs to show.
    private var showsLyrics: Bool {
        model.isKaraoke && model.content == .queue
    }

    @ViewBuilder
    private var songs: some View {
        if showsLyrics {
            VStack(spacing: 36) {
                PartyLyricsView(
                    model: model, serverOrigin: serverOrigin, artworkLoader: artworkLoader
                )
                PartyQueueStack(
                    model: model, size: .compact, serverOrigin: serverOrigin,
                    artworkLoader: artworkLoader
                )
                .frame(maxWidth: 1000)
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            PartyQueueStack(
                model: model, size: .regular, serverOrigin: serverOrigin,
                artworkLoader: artworkLoader
            )
        }
    }

    /// The QR side: as large as the main area allows, with room for the hint.
    private func qrSide(for size: CGSize) -> CGFloat {
        let limit: CGFloat = showsLyrics ? 340 : 460
        return min(limit, size.height - 170)
    }

    // MARK: - Background

    private var background: some View {
        ZStack {
            // Without artwork a dim wash keeps the screen from reading as off.
            LinearGradient(
                colors: [Color(red: 0.13, green: 0.08, blue: 0.2), .black],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            if let artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .blur(radius: 90)
                    .opacity(0.45)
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

    // MARK: - Artwork loading

    private var currentArtworkURL: URL? {
        guard model.content == .queue else { return nil }
        return ImageURLBuilder.artworkURL(
            item: model.currentEntry?.item, playerMedia: nil, origin: serverOrigin, size: 512
        )
    }

    private func loadArtwork() async {
        let url = currentArtworkURL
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

/// The large QR code guests scan to join, with the party's hint below it.
struct PartyJoinPanel: View {
    let content: String
    let hint: String
    let qrSide: CGFloat

    var body: some View {
        VStack(spacing: 30) {
            if let image = QRCodeGenerator.image(from: content) {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: qrSide, height: qrSide)
                    .padding(qrSide * 0.06)
                    .background {
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(.white)
                            .shadow(color: .black.opacity(0.45), radius: 40, y: 16)
                    }
                    .accessibilityLabel(
                        Text(
                            "QR code to join the party",
                            comment: "VoiceOver: describes the QR code on the screen."
                        )
                    )
            }
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                Image(systemName: "qrcode.viewfinder")
                    .foregroundStyle(.white.opacity(0.6))
                    .accessibilityHidden(true)
                Text(hint)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
            }
            .font(.system(size: 30, weight: .medium))
            .frame(maxWidth: qrSide * 1.12)
        }
        .frame(maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        // The address, for who cannot scan the code.
        .accessibilityValue(Text(verbatim: content))
    }
}
