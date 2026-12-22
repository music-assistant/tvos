import MusicAssistantKit
import SwiftUI

/// The party queue around the current song as a stack of cards: played songs
/// fading out above, the current song in front, the coming songs below. Songs
/// move, appear and leave with a calm animation as the queue changes. Shows
/// the empty or unavailable state instead when there is no queue to show.
struct PartyQueueStack: View {
    let model: PartyDashboardModel
    let size: PartyTrackCard.Size
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let stack = model.stack
        Group {
            switch model.content {
            case .queue:
                VStack(spacing: size == .regular ? -14 : -10) {
                    ForEach(stack) { item in
                        PartyTrackCard(
                            item: item, size: size, model: model, serverOrigin: serverOrigin,
                            artworkLoader: artworkLoader
                        )
                        .scaleEffect(Self.scale(item.role))
                        .opacity(Self.opacity(item.role))
                        .zIndex(Self.zIndex(item.role))
                        .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                }
            case .empty:
                PartyStatusMessage(
                    icon: "music.note.list",
                    title: "Nothing playing right now",
                    message: model.qrContent == nil
                        ? "Play some music to get the party started"
                        : "Scan the code to add the first song",
                    size: size
                )
            case .playerUnavailable:
                PartyStatusMessage(
                    icon: "speaker.slash.fill",
                    title: "Can't see the party player",
                    message: "Ask the host to check which players this display may use.",
                    size: size
                )
            }
        }
        .animation(reduceMotion ? nil : .smooth(duration: 0.8), value: stack)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: model.content)
    }

    // Played songs recede more than coming ones: guests look for what's next.
    private static func scale(_ role: PartyStackItem.Role) -> CGFloat {
        switch role {
        case .current: 1
        case .previous(let distance): distance == 1 ? 0.9 : 0.82
        case .next(let distance): distance == 1 ? 0.94 : 0.88
        }
    }

    private static func opacity(_ role: PartyStackItem.Role) -> Double {
        switch role {
        case .current: 1
        case .previous(let distance): distance == 1 ? 0.55 : 0.3
        case .next(let distance): distance == 1 ? 0.9 : 0.62
        }
    }

    private static func zIndex(_ role: PartyStackItem.Role) -> Double {
        switch role {
        case .current: 3
        case .previous(let distance), .next(let distance): Double(3 - distance)
        }
    }
}

/// A centred icon, title and explanation for a state without songs to show.
struct PartyStatusMessage: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey?
    var size: PartyTrackCard.Size = .regular

    var body: some View {
        VStack(spacing: size == .regular ? 26 : 16) {
            Image(systemName: icon)
                .font(.system(size: size == .regular ? 110 : 64, weight: .light))
                .foregroundStyle(.white.opacity(0.4))
                .padding(.bottom, 8)
                .accessibilityHidden(true)
            Text(title)
                .font(.system(size: size == .regular ? 46 : 34, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            if let message {
                Text(message)
                    .font(.system(size: size == .regular ? 30 : 24))
                    .foregroundStyle(.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 760)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}
