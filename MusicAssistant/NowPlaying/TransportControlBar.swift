import MusicAssistantKit
import SwiftUI

/// Capability-gated transport bar shown on Now Playing.
///
/// In its active state it is focusable: focus starts on play/pause and every
/// interaction is reported so the owner can reset its auto-hide timer. In its
/// resting state (`isActive == false`) it renders the same controls as a dimmed,
/// non-focusable hint so a viewer knows the controls exist before touching the
/// remote.
struct TransportControlBar: View {
    enum Control: Hashable {
        case previous, seekBack, playPause, seekForward, next
    }

    let capabilities: TransportCapabilities
    let playbackState: PlaybackState
    /// When false the bar is a dimmed, non-interactive resting hint.
    var isActive: Bool = true
    let onAction: (TransportAction) -> Void
    let onSeekRelative: (Double) -> Void
    let onInteraction: () -> Void

    @FocusState private var focused: Control?

    var body: some View {
        if isActive {
            bar
                .defaultFocus($focused, defaultControl)
                .onChange(of: focused) {
                    onInteraction()
                }
        } else {
            // No focus handling at rest, where it would take focus from the picker.
            bar
        }
    }

    private var bar: some View {
        HStack(spacing: 40) {
            if capabilities.canPrevious {
                controlButton(
                    .previous, systemImage: "backward.fill",
                    label: Text(
                        "Previous",
                        comment: "VoiceOver: button that goes back to the previous song."
                    )
                ) {
                    onAction(.previous)
                }
            }
            if capabilities.canSeek {
                controlButton(
                    .seekBack, systemImage: "gobackward.15",
                    label: Text(
                        "Back 15 seconds",
                        comment: "VoiceOver: button that jumps back 15 seconds in the song."
                    )
                ) {
                    onSeekRelative(-15)
                }
            }
            if let center = capabilities.centerControl(playbackState: playbackState) {
                controlButton(
                    .playPause,
                    systemImage: centerGlyph(center),
                    label: centerLabel(center),
                    prominent: true
                ) {
                    onAction(center.action)
                }
            }
            if capabilities.canSeek {
                controlButton(
                    .seekForward, systemImage: "goforward.15",
                    label: Text(
                        "Forward 15 seconds",
                        comment: "VoiceOver: button that jumps ahead 15 seconds in the song."
                    )
                ) {
                    onSeekRelative(15)
                }
            }
            if capabilities.canNext {
                controlButton(
                    .next, systemImage: "forward.fill",
                    label: Text(
                        "Next",
                        comment: "VoiceOver: button that skips to the next song."
                    )
                ) {
                    onAction(.next)
                }
            }
        }
        .padding(.horizontal, 60)
        .padding(.vertical, 34)
        .background(.ultraThinMaterial, in: Capsule())
        .opacity(isActive ? 1 : 0.55)
        // At rest the bar is only a visual hint; VoiceOver meets the live buttons.
        .accessibilityHidden(!isActive)
    }

    /// Where focus should land when the bar appears.
    private var defaultControl: Control {
        if capabilities.centerControl(playbackState: playbackState) != nil { return .playPause }
        if capabilities.canNext { return .next }
        if capabilities.canPrevious { return .previous }
        return .seekForward
    }

    /// Glyph for the center control: Stop for a live stream, else pause/play.
    private func centerGlyph(_ center: TransportCapabilities.CenterControl) -> String {
        if center.isStop { return "stop.fill" }
        return playbackState == .playing ? "pause.fill" : "play.fill"
    }

    /// What the center control does, for VoiceOver.
    private func centerLabel(_ center: TransportCapabilities.CenterControl) -> Text {
        if center.isStop { return Text("Stop", comment: "VoiceOver: button that stops the music.") }
        return playbackState == .playing
            ? Text(
                "Pause",
                comment: "VoiceOver: button that pauses the music."
            )
            : Text(
                "Play",
                comment: "VoiceOver: button that starts the music."
            )
    }

    @ViewBuilder
    private func controlButton(
        _ control: Control, systemImage: String, label: Text, prominent: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        if isActive {
            Button {
                action()
                onInteraction()
            } label: {
                Image(systemName: systemImage)
            }
            .buttonStyle(TransportButtonStyle(prominent: prominent))
            .focused($focused, equals: control)
            .accessibilityLabel(label)
        } else {
            // Resting hint: the same glyph, unfocusable and in its dim state.
            Image(systemName: systemImage)
                .font(.system(size: prominent ? 40 : 30, weight: .semibold))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: prominent ? 116 : 92, height: prominent ? 116 : 92)
                .background(Circle().fill(.white.opacity(0.14)))
        }
    }
}

/// Circular monochrome control that brightens and grows under focus,
/// matching the dark blurred-artwork aesthetic.
private struct TransportButtonStyle: ButtonStyle {
    let prominent: Bool

    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: prominent ? 40 : 30, weight: .semibold))
            .foregroundStyle(isFocused ? Color.black : .white.opacity(0.85))
            .frame(
                width: prominent ? 116 : 92,
                height: prominent ? 116 : 92
            )
            .background(Circle().fill(isFocused ? Color.white : .white.opacity(0.14)))
            .scaleEffect(isFocused ? 1.1 : 1)
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isFocused)
            .animation(.spring(response: 0.2, dampingFraction: 0.8), value: configuration.isPressed)
    }
}
