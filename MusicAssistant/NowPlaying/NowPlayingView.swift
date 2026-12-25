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
    /// Base colour of the background gradient, held while the next palette is on its way.
    @State private var backdropColor: RGBColor?
    #if DEBUG
    @State private var overlay = GalleryScene.launched?.nowPlayingOverlay ?? .none
    #else
    @State private var overlay: NowPlayingInteraction.Overlay = .none
    #endif
    @State private var lastInteraction = Date()

    /// How long the transport bar lingers without interaction before hiding.
    private static let controlsAutoHideSeconds: TimeInterval = 5
    /// How long the colours of the previous media stay while the palette of the
    /// current one has not arrived.
    private static let paletteGraceSeconds: TimeInterval = 3

    var body: some View {
        let presentation = model.presentation
        let controls = canControl && presentation.kind == .playing ? model.controls : .none
        GeometryReader { geometry in
            ZStack {
                content(presentation: presentation, controls: controls, size: geometry.size)
                interactionLayer(presentation: presentation, controls: controls)
            }
        }
        .dashboardBackground { paletteBackground }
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
        .onChange(of: controls.any) { _, hasControls in
            // Without its bar the live transport state has nothing to focus.
            if !hasControls, overlay == .transport {
                hideOverlay()
            }
        }
        .task(id: model.artworkURL(origin: serverOrigin)) {
            await loadArtwork()
        }
        .task(id: model.upNextArtworkURL(origin: serverOrigin, size: 160)) {
            await loadUpNextArtwork()
        }
        .task(
            id: BackdropKey(
                color: presentation.backdropColor, awaitsColor: presentation.awaitsBackdropColor,
                artwork: model.artworkURL(origin: serverOrigin)
            )
        ) {
            await updateBackdrop(
                to: presentation.backdropColor, awaitsColor: presentation.awaitsBackdropColor
            )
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

    /// The gradient of the artwork palette, drawn over the blurred artwork. A
    /// layer of its own: the blurred artwork outgrows the screen, and the
    /// gradient has to span exactly the screen.
    private var paletteBackground: some View {
        ZStack {
            if let backdropColor {
                PaletteGradientView(PaletteGradient(base: backdropColor))
                    // Dimmed: the faint labels need a dark background, and a palette can be mid-tone.
                    .overlay(Color.black.opacity(0.3))
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 1.2), value: backdropColor)
    }

    // MARK: - Content

    @ViewBuilder
    private func content(
        presentation: NowPlayingPresentation, controls: TransportCapabilities, size: CGSize
    ) -> some View {
        switch presentation.kind {
        case .nothingPlaying:
            nothingPlaying(presentation: presentation)
        case .playing:
            playing(presentation: presentation, controls: controls, size: size)
        }
    }

    private func nothingPlaying(presentation: NowPlayingPresentation) -> some View {
        VStack(spacing: 24) {
            Image(systemName: "music.note")
                .font(.system(size: 90, weight: .light))
                .foregroundStyle(.white.opacity(0.35))
                .accessibilityHidden(true)
            Text(
                "Nothing playing",
                comment: "Shown when the chosen speaker is not playing any music."
            )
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

    private func playing(
        presentation: NowPlayingPresentation, controls: TransportCapabilities, size: CGSize
    ) -> some View {
        HStack(spacing: 80) {
            artworkView(side: min(size.height * 0.6, size.width * 0.4))
            VStack(alignment: .leading, spacing: 36) {
                trackInfo(presentation: presentation)
                progressSection(presentation: presentation)
                metadataRow(presentation: presentation)
                if controls.any {
                    transportBar(controls: controls, presentation: presentation)
                }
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
        .accessibilityHidden(true)
    }

    private func trackInfo(presentation: NowPlayingPresentation) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            MarqueeText(presentation.title, stillLineLimit: 2)
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(.white.opacity(0.92))
            if let artist = presentation.artistLine {
                MarqueeText(artist)
                    .font(.system(size: 42, weight: .medium))
                    .foregroundStyle(.white.opacity(0.72))
            }
            if let album = presentation.albumLine {
                MarqueeText(album)
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .marqueeGroup(id: [presentation.title, presentation.artistLine, presentation.albumLine])
        .accessibilityElement(children: .combine)
    }

    /// State glyph, Up Next and the player name, sitting under the progress bar.
    private func metadataRow(presentation: NowPlayingPresentation) -> some View {
        HStack(spacing: 22) {
            Image(systemName: stateGlyph(presentation.playbackState))
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(.white.opacity(0.65))
                .accessibilityLabel(stateLabel(presentation.playbackState))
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
                Text(
                    "Up Next",
                    comment: "Above the title of the song that plays after the current one."
                )
                .font(.system(size: 18, weight: .semibold))
                .textCase(.uppercase)
                .foregroundStyle(.white.opacity(0.4))
                Text(info.artistLine.map { "\($0) — \(info.title)" } ?? info.title)
                    .font(.system(size: 26))
                    .foregroundStyle(.white.opacity(0.6))
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Up Next"))
        .accessibilityValue(
            Text(verbatim: [info.title, info.artistLine].compactMap { $0 }.joined(separator: ", "))
        )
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
                    if presentation.hidesPosition {
                        Text(
                            "Live",
                            comment: "Shown in place of the elapsed time for a live stream, such as a radio station."
                        )
                    } else {
                        Text(Self.timestamp(elapsed ?? 0))
                    }
                    Spacer()
                    if let duration = presentation.duration, duration > 0 {
                        Text("-" + Self.timestamp(max(0, duration - (elapsed ?? 0))))
                    }
                }
                .font(.system(size: 26, weight: .medium).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Text(
                    "Playback position",
                    comment: "VoiceOver: name of the progress bar of the song."
                )
            )
            .accessibilityValue(
                presentation.hidesPosition
                    ? Text("Live")
                    : Text(spokenPosition(elapsed ?? 0, of: presentation.duration))
            )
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

    private func stateLabel(_ state: PlaybackState) -> Text {
        switch state {
        case .playing:
            Text(
                "Playing",
                comment: "State of a speaker or other audio device: it is playing music."
            )
        case .paused:
            Text(
                "Paused",
                comment: "State of the music on a speaker or other audio device: it is paused."
            )
        case .idle, .unknown:
            Text(
                "Stopped",
                comment: "State of the music on a speaker or other audio device: it has stopped."
            )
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
        presentation: NowPlayingPresentation, controls: TransportCapabilities
    ) -> some View {
        ZStack {
            if overlay == .none {
                ambientCatcher(presentation: presentation, controls: controls)
            }
            if overlay == .picker {
                Color.black.opacity(0.5)
                    .ignoresSafeArea()
                    .transition(.opacity)
                pickerOverlay
            }
        }
    }

    /// Transport bar under the metadata. At rest it stays visible (dimmed) so a
    /// viewer knows the controls exist; a swipe up/select brightens it in place
    /// into its live, focusable form.
    private func transportBar(
        controls: TransportCapabilities, presentation: NowPlayingPresentation
    ) -> some View {
        TransportControlBar(
            capabilities: controls,
            playbackState: presentation.playbackState,
            isActive: overlay == .transport,
            onAction: { onTransport($0) },
            onSeekRelative: { onSeekRelative($0) },
            onInteraction: { registerInteraction() }
        )
        .onExitCommand {
            hideOverlay()
        }
    }

    /// Invisible focusable surface that captures ambient remote input. VoiceOver
    /// reads it as what is playing, with the gestures it offers as a hint.
    private func ambientCatcher(
        presentation: NowPlayingPresentation, controls: TransportCapabilities
    ) -> some View {
        Color.clear
            .contentShape(Rectangle())
            .focusable()
            .accessibilityLabel(
                Text(
                    "Now Playing",
                    comment: "VoiceOver: name of the screen that shows what a speaker is playing."
                )
            )
            .accessibilityValue(
                presentation.kind == .playing
                    ? Text(
                        verbatim: [presentation.title, presentation.artistLine]
                            .compactMap { $0 }.joined(separator: ", ")
                    )
                    : Text("Nothing playing")
            )
            .accessibilityHint(ambientHint(controls: controls))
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

    private func ambientHint(controls: TransportCapabilities) -> Text {
        switch (controls.any, pickerEntries.count > 1) {
        case (true, true):
            Text(
                "Swipe up or click for the playback controls. Swipe down to choose another player.",
                comment: "VoiceOver: how to use the remote. A player is a speaker or other audio device."
            )
        case (true, false):
            Text(
                "Swipe up or click for the playback controls.",
                comment: "VoiceOver: how to use the remote. The playback controls are buttons such as Pause and Next."
            )
        case (false, true):
            Text(
                "Swipe down to choose another player.",
                comment: "VoiceOver: how to use the remote. A player is a speaker or other audio device."
            )
        case (false, false): Text(verbatim: "")
        }
    }

    private var pickerOverlay: some View {
        PlayerPickerOverlay(
            entries: pickerEntries,
            selectedPlayerId: model.playerId,
            serverOrigin: serverOrigin,
            artworkLoader: artworkLoader,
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

    // MARK: - Background colour

    private func updateBackdrop(to color: RGBColor?, awaitsColor: Bool) async {
        if color == nil, awaitsColor, backdropColor != nil {
            // The server sends a palette shortly after its media; keep the
            // current colours rather than flash to the artwork look and back.
            try? await Task.sleep(for: .seconds(Self.paletteGraceSeconds))
            guard !Task.isCancelled else { return }
        }
        backdropColor = color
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

/// Restarts the background colour update whenever the artwork or its palette changes.
private struct BackdropKey: Equatable {
    let color: RGBColor?
    let awaitsColor: Bool
    let artwork: URL?
}
