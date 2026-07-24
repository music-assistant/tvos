import MusicAssistantKit
import SwiftUI

/// Focusable list of players overlaid on Now Playing; selecting a row switches
/// which player's Now Playing the app displays. Menu/Back dismisses.
struct PlayerPickerOverlay: View {
    let entries: [PlayerListEntry]
    let selectedPlayerId: String?
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedId: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Players")
                .font(.title3.bold())
                .foregroundStyle(.white.opacity(0.85))
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(entries) { entry in
                        row(for: entry)
                    }
                }
            }
            .scrollClipDisabled()
        }
        .padding(44)
        .frame(width: 860)
        .frame(maxHeight: 820)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32))
        .defaultFocus($focusedId, selectedPlayerId ?? entries.first?.id)
        .onExitCommand {
            onDismiss()
        }
    }

    private func row(for entry: PlayerListEntry) -> some View {
        Button {
            onSelect(entry.playerId)
        } label: {
            HStack(spacing: 22) {
                Image(systemName: glyph(for: entry))
                    .font(.system(size: 30, weight: .medium))
                    .frame(width: 48)
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.name)
                        .font(.system(size: 30, weight: .semibold))
                        .lineLimit(1)
                    if let line = entry.nowPlayingLine {
                        Text(line)
                            .font(.system(size: 23))
                            .opacity(0.6)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 20)
                if entry.playerId == selectedPlayerId {
                    Image(systemName: "checkmark")
                        .font(.system(size: 26, weight: .bold))
                }
            }
        }
        .buttonStyle(PlayerRowButtonStyle())
        .focused($focusedId, equals: entry.playerId)
    }

    private func glyph(for entry: PlayerListEntry) -> String {
        switch entry.playbackState {
        case .playing: "speaker.wave.2.fill"
        case .paused: "pause.circle"
        case .idle, .unknown: "hifispeaker"
        }
    }
}

/// Wide list row that lifts to a light platter under focus.
private struct PlayerRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isFocused ? Color.black : .white.opacity(0.88))
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(isFocused ? Color.white : .white.opacity(0.07))
            )
            .scaleEffect(isFocused ? 1.02 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isFocused)
    }
}
