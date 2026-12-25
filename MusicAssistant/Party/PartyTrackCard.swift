import MusicAssistantKit
import SwiftUI

/// One song of the party queue as a card: artwork, title and artist, the
/// guest request or boost it came from and, for the current song, its playback
/// state, skip votes and progress.
struct PartyTrackCard: View {
    /// Card proportions: the main queue stack, or the smaller karaoke strip.
    enum Size {
        case regular
        case compact
    }

    let item: PartyStackItem
    let size: Size
    let model: PartyDashboardModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: metrics.spacing) {
            artwork
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: metrics.lineSpacing) {
                if isCurrent {
                    stateLabel
                }
                Text(title)
                    .font(.system(size: metrics.titleSize, weight: isCurrent ? .bold : .semibold))
                    .foregroundStyle(.white.opacity(0.95))
                    .lineLimit(isCurrent ? 2 : 1)
                    .minimumScaleFactor(isCurrent ? 0.75 : 1)
                if !subtitleParts.isEmpty {
                    Text(subtitleParts.joined(separator: " • "))
                        .font(.system(size: metrics.subtitleSize, weight: .medium))
                        .foregroundStyle(.white.opacity(0.68))
                        .lineLimit(1)
                        .accessibilityLabel(Text(verbatim: subtitleParts.joined(separator: ", ")))
                }
                if isCurrent, model.showsProgressBar, let duration, duration > 0 {
                    progress(duration: duration)
                        .padding(.top, 8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            badges
        }
        .padding(metrics.padding)
        .background { cardShape.fill(cardFill) }
        .overlay {
            if let tint {
                cardShape.strokeBorder(tint.opacity(isCurrent ? 0.6 : 0.45), lineWidth: 2)
            }
        }
        .shadow(color: (tint ?? .black).opacity(isCurrent ? 0.35 : 0), radius: 30, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityValue(roleText)
    }

    // MARK: - Parts

    private var artwork: some View {
        PartyArtwork(
            url: ImageURLBuilder.artworkURL(
                item: item.entry.item, playerMedia: nil, origin: serverOrigin,
                size: isCurrent ? 512 : 256
            ),
            loader: artworkLoader,
            side: metrics.artwork,
            cornerRadius: metrics.artwork * 0.08
        )
        .overlay(alignment: .bottomTrailing) {
            if isCurrent, playbackState != .idle {
                Group {
                    if playbackState == .playing {
                        EqualizerBars(animated: !reduceMotion)
                    } else {
                        Image(systemName: "pause.fill")
                            .font(.system(size: 24, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 31, height: 30)
                    }
                }
                .padding(10)
                .background(.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                .padding(10)
            }
        }
    }

    private var stateLabel: some View {
        Text(stateText)
            .font(.system(size: metrics.labelSize, weight: .semibold))
            .tracking(3)
            .textCase(.uppercase)
            .foregroundStyle(.white.opacity(0.5))
    }

    @ViewBuilder
    private var badges: some View {
        let showsBadge = item.entry.isGuestRequest
        let votes = isCurrent ? skipVotes : nil
        if showsBadge || votes != nil {
            VStack(alignment: .trailing, spacing: 12) {
                if showsBadge, let tint {
                    pill(
                        icon: item.entry.isBoosted ? "bolt.fill" : "person.fill",
                        text: isCurrent ? (item.entry.isBoosted ? "Boost" : "Request") : nil,
                        tint: tint
                    )
                    .accessibilityLabel(
                        item.entry.isBoosted
                            ? Text(
                                "Guest boost",
                                comment: "VoiceOver: a song that a party guest boosted, so that it plays sooner. A noun."
                            )
                            : Text(
                                "Guest request",
                                comment: "VoiceOver: a song that a party guest added to the queue. A noun."
                            )
                    )
                }
                if let votes {
                    pill(
                        icon: "forward.fill", text: "Skip \(votes.count)/\(votes.required)",
                        tint: .red
                    )
                    .accessibilityLabel(
                        Text(
                            "\(votes.count) of \(votes.required) skip votes",
                            comment: "VoiceOver: party guests vote to skip the current song. %1$lld is the number of votes so far, %2$lld is the number of votes needed."
                        )
                    )
                }
            }
        }
    }

    private func pill(icon: String, text: LocalizedStringKey?, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
            if let text {
                Text(text)
                    .textCase(.uppercase)
                    .tracking(1)
            }
        }
        .font(.system(size: metrics.pillSize, weight: .bold).monospacedDigit())
        .foregroundStyle(.white.opacity(0.95))
        .padding(.horizontal, text == nil ? 12 : 18)
        .padding(.vertical, 8)
        .background(Capsule().fill(tint.opacity(0.4)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.7), lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
    }

    private func progress(duration: Double) -> some View {
        // Ticks once a second: the times show whole seconds and the bar glides
        // between ticks.
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let anchor = model.playback?.anchor
            let elapsed = anchor?.displayElapsed(at: context.date, duration: duration) ?? 0
            let fraction = anchor?.fraction(at: context.date, duration: duration) ?? 0
            HStack(spacing: 18) {
                Text(NowPlayingView.timestamp(elapsed))
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule()
                            .fill(.white.opacity(0.85))
                            .frame(width: max(8, geometry.size.width * fraction))
                            .animation(
                                reduceMotion || playbackState != .playing
                                    ? nil : .linear(duration: 1),
                                value: fraction
                            )
                    }
                }
                .frame(height: 8)
                Text("-" + NowPlayingView.timestamp(max(0, duration - elapsed)))
            }
            .font(.system(size: metrics.timeSize, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.6))
            // A label, not a value: the card reads its parts' labels as one.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(spokenPosition(elapsed, of: duration)))
        }
    }

    // MARK: - Derived

    private var isCurrent: Bool { item.role == .current }

    private var playbackState: PlaybackState {
        model.playback?.effectivePlaybackState(now: Date()) ?? .idle
    }

    private var stateText: LocalizedStringKey {
        switch playbackState {
        case .playing: "Now playing"
        case .paused: "Paused"
        case .idle, .unknown: "Stopped"
        }
    }

    /// Where the song stands in the queue, for VoiceOver; the current song says it in its label.
    private var roleText: Text {
        switch item.role {
        case .previous:
            Text(
                "Played",
                comment: "VoiceOver: read after a song in the party queue that has already been played."
            )
        case .current: Text(verbatim: "")
        case .next:
            Text(
                "Coming up",
                comment: "VoiceOver: read after a song in the party queue that is still to be played."
            )
        }
    }

    private var title: String {
        let item = item.entry.item
        return item.streamdetails?.streamMetadata?.title
            ?? item.mediaItem?.name
            ?? item.name
            ?? ""
    }

    /// Artist and album, or the live stream's artist; empty when unknown.
    private var subtitleParts: [String] {
        let item = item.entry.item
        if let streamArtist = item.streamdetails?.streamMetadata?.artist, !streamArtist.isEmpty {
            return [streamArtist]
        }
        return [item.mediaItem?.artistNames, item.mediaItem?.album?.name]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
    }

    private var duration: Double? {
        item.entry.item.duration ?? item.entry.item.mediaItem?.duration
    }

    /// The skip vote tally while a vote is open.
    private var skipVotes: (count: Int, required: Int)? {
        guard let required = model.skipVotesRequired, item.entry.skipVotes > 0 else { return nil }
        return (item.entry.skipVotes, required)
    }

    /// The badge colour of a guest request or boost; nil for other songs.
    private var tint: Color? {
        guard item.entry.isGuestRequest else { return nil }
        return item.entry.isBoosted
            ? PartyBadgeColor.color(hex: model.boostBadgeHex, fallback: .orange)
            : PartyBadgeColor.color(hex: model.requestBadgeHex, fallback: .blue)
    }

    private var cardFill: Color {
        if let tint { return tint.opacity(isCurrent ? 0.28 : 0.2) }
        return .white.opacity(isCurrent ? 0.12 : 0.08)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.cornerRadius, style: .continuous)
    }

    private var metrics: Metrics {
        switch (size, isCurrent) {
        case (.regular, true): .regularCurrent
        case (.regular, false): .regularOther
        case (.compact, true): .compactCurrent
        case (.compact, false): .compactOther
        }
    }
}

/// Point sizes of one card layout.
private struct Metrics {
    var artwork: CGFloat
    var padding: CGFloat
    var spacing: CGFloat
    var lineSpacing: CGFloat
    var cornerRadius: CGFloat
    var labelSize: CGFloat
    var titleSize: CGFloat
    var subtitleSize: CGFloat
    var pillSize: CGFloat
    var timeSize: CGFloat

    static let regularCurrent = Metrics(
        artwork: 200, padding: 22, spacing: 32, lineSpacing: 8, cornerRadius: 30,
        labelSize: 20, titleSize: 46, subtitleSize: 30, pillSize: 20, timeSize: 22
    )
    static let regularOther = Metrics(
        artwork: 96, padding: 16, spacing: 26, lineSpacing: 4, cornerRadius: 22,
        labelSize: 18, titleSize: 32, subtitleSize: 24, pillSize: 20, timeSize: 20
    )
    static let compactCurrent = Metrics(
        artwork: 128, padding: 18, spacing: 26, lineSpacing: 6, cornerRadius: 24,
        labelSize: 18, titleSize: 36, subtitleSize: 26, pillSize: 18, timeSize: 20
    )
    static let compactOther = Metrics(
        artwork: 80, padding: 14, spacing: 22, lineSpacing: 2, cornerRadius: 20,
        labelSize: 16, titleSize: 28, subtitleSize: 22, pillSize: 18, timeSize: 18
    )
}

/// Square artwork loaded through the artwork loader, with a placeholder note.
struct PartyArtwork: View {
    let url: URL?
    let loader: ArtworkLoader
    let side: CGFloat
    let cornerRadius: CGFloat

    @State private var image: UIImage?
    @State private var loadedURL: URL?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(.white.opacity(0.08))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.32, weight: .light))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .task(id: url) {
            await load()
        }
    }

    private func load() async {
        guard url != loadedURL else { return }
        loadedURL = url
        guard let url else {
            image = nil
            return
        }
        let loaded = await loader.image(for: url)
        if !Task.isCancelled, loadedURL == url {
            withAnimation(.easeInOut(duration: 0.4)) { image = loaded }
        }
    }
}

/// Three bouncing bars marking the song that is playing.
struct EqualizerBars: View {
    let animated: Bool

    @State private var raised = false

    private static let bars: [(low: CGFloat, high: CGFloat, period: Double)] = [
        (10, 30, 0.45), (18, 12, 0.6), (8, 26, 0.5),
    ]

    var body: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Self.bars.indices, id: \.self) { index in
                let bar = Self.bars[index]
                Capsule()
                    .fill(.white)
                    .frame(width: 7, height: raised ? bar.high : bar.low)
                    .animation(
                        animated
                            ? .easeInOut(duration: bar.period).repeatForever(autoreverses: true)
                            : nil,
                        value: raised
                    )
            }
        }
        .frame(height: 30, alignment: .bottom)
        .onAppear { raised = animated }
    }
}
