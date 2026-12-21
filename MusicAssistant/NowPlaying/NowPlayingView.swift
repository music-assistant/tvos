import SwiftUI
import MusicAssistantKit

/// Fullscreen Now Playing dashboard, designed for TV viewing distance.
///
/// The resting screen shows the artwork, metadata and, for a user who may
/// control players, a dimmed transport bar that shows what is controllable.
/// Interacting with the Siri Remote reveals focusable overlays: a swipe up (or
/// select) brightens the transport bar into its live, focusable form, a swipe
/// down brings up the player picker, horizontal swipes skip tracks and the
/// dedicated Play/Pause button toggles playback. After a spell of inactivity
/// the live bar relaxes back to its dimmed resting state (never fully hidden);
/// Menu dismisses an overlay back to the resting screen.
struct NowPlayingView: View {
    let model: NowPlayingModel
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader
    /// Players offered by the picker (already filtered/sorted by the app layer).
    let pickerEntries: [PlayerListEntry]
    let onSelectPlayer: (String) -> Void
    /// False when the signed-in user may not control players: no transport bar,
    /// transport gestures or Play/Pause button; the player picker stays.
    let canControl: Bool
    let onTransport: (TransportAction) -> Void
    /// Relative seek in seconds (the ±15s buttons); resolved to an absolute
    /// position by the app layer.
    let onSeekRelative: (Double) -> Void

    @State private var artwork: UIImage?
    @State private var artworkURL: URL?
    @State private var upNextArtwork: UIImage?
    @State private var upNextArtworkURL: URL?
    #if DEBUG
    @State private var overlay = GalleryScene.launched?.nowPlayingOverlay ?? .none
    #else
    @State private var overlay: NowPlayingInteraction.Overlay = .none
    #endif
    @State private var lastInteraction = Date()

    /// How long the transport bar lingers without interaction before hiding.
    private static let controlsAutoHideSeconds: TimeInterval = 5

    var body: some View {
        let presentation = model.presentation
        let controls = canControl && presentation.kind == .playing ? model.controls : .none
        GeometryReader { geometry in
            ZStack {
                content(presentation: presentation, size: geometry.size)
                interactionLayer(controls: controls, presentation: presentation)
            }
        }
        .dashboardBackground { background }
        .onPlayPauseCommand {
            apply(
                NowPlayingInteraction.onPlayPause(
                    overlay: overlay, controls: controls,
                    playbackState: presentation.playbackState
                )
            )
        }
        .task(id: AutoHideKey(showingTransport: overlay == .transport, stamp: lastInteraction)) {
            await autoHideControls()
        }
        .task(id: model.artworkURL(origin: serverOrigin)) {
            await loadArtwork()
        }
        .task(id: model.upNextArtworkURL(origin: serverOrigin, size: 160)) {
            await loadUpNextArtwork()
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
    private func content(presentation: NowPlayingPresentation, size: CGSize) -> some View {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dashboardContentPadding()
    }

    private func playing(presentation: NowPlayingPresentation, size: CGSize) -> some View {
        HStack(spacing: 80) {
            artworkView(side: min(size.height * 0.6, size.width * 0.4))
            VStack(alignment: .leading, spacing: 36) {
                trackInfo(presentation: presentation)
                progressSection(presentation: presentation)
                metadataRow(presentation: presentation)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dashboardContentPadding()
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

    /// State glyph, Up Next and the player name, sitting under the progress bar.
    private func metadataRow(presentation: NowPlayingPresentation) -> some View {
        HStack(spacing: 22) {
            Image(systemName: stateGlyph(presentation.playbackState))
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
            if let next = presentation.upNext, presentation.playbackState != .idle {
                upNextView(next)
            }
            Spacer()
            if let playerName = presentation.playerName {
                Text(playerName)
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.35))
            }
        }
    }

    /// Unobtrusive "Up Next" element: a small artwork thumb with the queued
    /// track's artist and title.
    private func upNextView(_ info: UpNextInfo) -> some View {
        HStack(spacing: 14) {
            upNextThumb
            VStack(alignment: .leading, spacing: 2) {
                Text("Up Next")
                    .font(.system(size: 18, weight: .semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.white.opacity(0.4))
                Text(info.artistLine.map { "\($0) — \(info.title)" } ?? info.title)
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
        }
    }

    private var upNextThumb: some View {
        Group {
            if let upNextArtwork {
                Image(uiImage: upNextArtwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.white.opacity(0.08))
                    .overlay(
                        Image(systemName: "music.note")
                            .font(.system(size: 22))
                            .foregroundStyle(.white.opacity(0.3))
                    )
            }
        }
        .frame(width: 58, height: 58)
        .clipShape(RoundedRectangle(cornerRadius: 8))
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
                if presentation.hasProgressBar {
                    progressBar(
                        fraction: model.anchor?.fraction(
                            at: context.date, duration: presentation.duration
                        )
                    )
                }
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

    // MARK: - Interaction overlays

    @ViewBuilder
    private func interactionLayer(
        controls: TransportCapabilities, presentation: NowPlayingPresentation
    ) -> some View {
        ZStack {
            if overlay == .none {
                ambientCatcher(controls: controls)
            }
            // Resting hint: the transport bar stays visible (dimmed) at rest so a
            // viewer knows the controls exist; a swipe up/select reveals the live,
            // focusable bar in its place.
            if overlay == .none, presentation.kind == .playing, controls.any {
                restingControls(controls: controls, presentation: presentation)
            }
            if overlay == .picker {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .transition(.opacity)
            }
            if overlay == .transport {
                transportOverlay(controls: controls, presentation: presentation)
            }
            if overlay == .picker {
                pickerOverlay
            }
        }
    }

    /// Dimmed, non-interactive transport bar shown on the resting screen. It sits
    /// where the live bar appears so revealing the controls reads as a brighten
    /// in place rather than a bar sliding in from nowhere.
    private func restingControls(
        controls: TransportCapabilities, presentation: NowPlayingPresentation
    ) -> some View {
        VStack {
            Spacer()
            TransportControlBar(
                capabilities: controls,
                playbackState: presentation.playbackState,
                isActive: false,
                onAction: { _ in },
                onSeekRelative: { _ in },
                onInteraction: {}
            )
            .padding(.bottom, 40)
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    /// Invisible focusable surface that captures ambient remote input.
    private func ambientCatcher(controls: TransportCapabilities) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .focusable()
            .onMoveCommand { direction in
                apply(
                    NowPlayingInteraction.onMove(
                        direction, overlay: overlay, controls: controls,
                        canPickPlayers: pickerEntries.count > 1
                    )
                )
            }
            .onTapGesture {
                apply(NowPlayingInteraction.onSelect(controls: controls))
            }
    }

    private func transportOverlay(
        controls: TransportCapabilities, presentation: NowPlayingPresentation
    ) -> some View {
        VStack {
            Spacer()
            TransportControlBar(
                capabilities: controls,
                playbackState: presentation.playbackState,
                onAction: { onTransport($0) },
                onSeekRelative: { onSeekRelative($0) },
                onInteraction: { registerInteraction() }
            )
            .padding(.bottom, 40)
        }
        .transition(.opacity)
        .onExitCommand {
            hideOverlay()
        }
    }

    private var pickerOverlay: some View {
        PlayerPickerOverlay(
            entries: pickerEntries,
            selectedPlayerId: model.playerId,
            onSelect: { id in
                onSelectPlayer(id)
                hideOverlay()
            },
            onDismiss: {
                hideOverlay()
            }
        )
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }

    /// Apply a resolved remote-input outcome: dispatch its transport action and
    /// move to the requested overlay, keeping the auto-hide timer fresh.
    private func apply(_ outcome: NowPlayingInteraction.Outcome) {
        if let action = outcome.action {
            onTransport(action)
        }
        if outcome.overlay != overlay {
            withAnimation(.easeInOut(duration: 0.3)) {
                overlay = outcome.overlay
            }
        }
        if outcome.overlay == .transport {
            registerInteraction()
        }
    }

    private func hideOverlay() {
        withAnimation(.easeInOut(duration: 0.3)) {
            overlay = .none
        }
    }

    private func registerInteraction() {
        lastInteraction = Date()
    }

    private func autoHideControls() async {
        guard overlay == .transport else { return }
        #if DEBUG
        // A gallery scene keeps its preset overlay for the screenshot.
        if GalleryScene.launched != nil { return }
        #endif
        try? await Task.sleep(for: .seconds(Self.controlsAutoHideSeconds))
        guard !Task.isCancelled, overlay == .transport else { return }
        hideOverlay()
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

    private func loadUpNextArtwork() async {
        let url = model.upNextArtworkURL(origin: serverOrigin, size: 160)
        guard url != upNextArtworkURL else { return }
        upNextArtworkURL = url
        guard let url else {
            upNextArtwork = nil
            return
        }
        let image = await artworkLoader.image(for: url)
        if !Task.isCancelled, upNextArtworkURL == url {
            upNextArtwork = image
        }
    }
}

/// Restarts the auto-hide countdown whenever the transport bar is shown or the
/// user interacts with it.
private struct AutoHideKey: Equatable {
    let showingTransport: Bool
    let stamp: Date
}
