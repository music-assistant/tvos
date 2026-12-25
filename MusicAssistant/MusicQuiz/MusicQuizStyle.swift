import MusicAssistantKit
import SwiftUI

/// Colours of the Music Quiz display.
enum QuizPalette {
    /// The Music Assistant brand blue, used for progress and highlights.
    static let accent = Color(red: 0.01, green: 0.66, blue: 0.96)
    /// Second backdrop glow next to the accent.
    static let glow = Color(red: 0.42, green: 0.28, blue: 0.90)
    static let correct = Color(red: 0.25, green: 0.80, blue: 0.45)
    static let wrong = Color(red: 0.96, green: 0.36, blue: 0.33)
    /// A player who started but has not finished (timeline bonuses pending).
    static let partial = Color(red: 0.98, green: 0.70, blue: 0.22)
    static let gold = Color(red: 1.0, green: 0.80, blue: 0.26)
    static let silver = Color(red: 0.80, green: 0.83, blue: 0.88)
    static let bronze = Color(red: 0.85, green: 0.56, blue: 0.32)
    /// Fill of cards and tiles on the dark backdrop.
    static let surface = Color.white.opacity(0.07)
}

extension QuizGame {
    /// SF Symbol for the game type.
    var symbol: String {
        switch self {
        case .guessTheSong: "opticaldisc"
        case .musicTimeline: "calendar.badge.clock"
        case .trivia: "wand.and.stars"
        case .titleReveal: "character.cursor.ibeam"
        case .other: "music.quarternote.3"
        }
    }

    /// The game type's name.
    var label: Text {
        switch self {
        case .guessTheSong:
            Text(
                "Guess the Song",
                comment: "Name of a game type of the Music Quiz: pick the title of the song that is playing."
            )
        case .musicTimeline:
            Text(
                "Music Timeline",
                comment: "Name of a game type of the Music Quiz: put songs in the order of their release years."
            )
        case .trivia:
            Text(
                "Music Trivia",
                comment: "Name of a game type of the Music Quiz: answer questions about music."
            )
        case .titleReveal:
            Text(
                "Title Reveal",
                comment: "Name of a game type of the Music Quiz: guess a song title while its letters appear one by one."
            )
        case .other:
            Text(
                "Music Quiz",
                comment: "Name of the quiz about music that people play together with their phones."
            )
        }
    }

    /// How to play, for the lobby; nil for an unknown game type.
    var howToPlay: Text? {
        switch self {
        case .guessTheSong:
            Text(
                "Listen to the song that's playing and pick the correct title from the options before time runs out."
            )
        case .musicTimeline:
            Text(
                "Place the playing song on the timeline. Its details stay hidden until the reveal.",
                comment: "Rules of the quiz. The timeline shows songs in the order of their release years; the reveal is the moment the answer is shown."
            )
        case .trivia:
            Text(
                "Answer trivia questions about music. Pick the answer you think is right before time runs out."
            )
        case .titleReveal:
            Text(
                "Listen to the song that's playing and type its title. More letters are revealed over time and small typos are fine, but the faster you guess, the more points you get."
            )
        case .other:
            nil
        }
    }
}

extension View {
    /// A rounded translucent card, the base surface of the quiz layouts.
    func quizCard(cornerRadius: CGFloat = 30) -> some View {
        background(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(QuizPalette.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(.white.opacity(0.06), lineWidth: 1.5)
                )
        )
    }

    /// Small uppercase caption style used for section labels.
    func quizCaption(size: CGFloat = 22) -> some View {
        font(.system(size: size, weight: .bold))
            .tracking(2)
            .textCase(.uppercase)
            .foregroundStyle(.white.opacity(0.6))
    }
}

/// A player's avatar: initials on a colour derived from the name, so a player
/// keeps the same colour on every screen and on the phones. VoiceOver skips it:
/// the name it stands for is said with it.
struct QuizAvatar: View {
    let name: String
    let size: CGFloat

    var body: some View {
        Text(Self.initials(of: name))
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .frame(width: size, height: size)
            .background(Circle().fill(Self.color(for: name)))
            .accessibilityHidden(true)
    }

    /// Up to two letters: first and last word, or the first two of a single word.
    static func initials(of name: String) -> String {
        let words = name.split(whereSeparator: \.isWhitespace)
        guard let first = words.first else { return "?" }
        let letters =
            words.count == 1
            ? String(first.prefix(2)) : "\(first.prefix(1))\(words[words.count - 1].prefix(1))"
        return letters.uppercased()
    }

    /// The web app's avatar colour: a hue hashed from the name at HSL(h, 60%, 45%).
    static func color(for name: String) -> Color {
        var hash = 0
        for scalar in name.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars {
            hash = (hash * 31 + Int(scalar.value)) % 360
        }
        // HSL(s 60%, l 45%) expressed in HSB.
        return Color(hue: Double(hash) / 360, saturation: 0.75, brightness: 0.72)
    }
}

/// Bouncing bars that signal "a song is playing, listen"; hidden from VoiceOver.
struct QuizEqualizer: View {
    var height: CGFloat = 130

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bouncing = false

    /// Per-bar timing offsets, so the bars never move in step.
    private static let offsets: [Double] = [0, 0.3, 0.7, 0.15, 0.55, 0.9, 0.4]

    var body: some View {
        HStack(alignment: .bottom, spacing: height * 0.11) {
            ForEach(Self.offsets.indices, id: \.self) { index in
                let offset = Self.offsets[index]
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [QuizPalette.accent, QuizPalette.glow],
                            startPoint: .bottom, endPoint: .top
                        )
                    )
                    .frame(width: height * 0.19, height: height)
                    .scaleEffect(
                        x: 1, y: reduceMotion ? 0.6 : (bouncing ? 1 : 0.22), anchor: .bottom
                    )
                    .animation(
                        reduceMotion
                            ? nil
                            : .easeInOut(duration: 0.45 + offset * 0.5)
                                .repeatForever(autoreverses: true)
                                .delay(offset * 0.4),
                        value: bouncing
                    )
            }
        }
        .frame(height: height)
        .onAppear { bouncing = true }
        .accessibilityHidden(true)
    }
}

/// The quiz's join QR code on a white tile, generated once per address.
struct QuizQRCode: View {
    let content: String
    let side: CGFloat

    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
        .padding(side * 0.07)
        .frame(width: side, height: side)
        .background(.white, in: RoundedRectangle(cornerRadius: side * 0.09, style: .continuous))
        .task(id: content) {
            image = QRCodeGenerator.image(from: content)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(
                "QR code to join the quiz",
                comment: "VoiceOver: describes the QR code on the screen."
            )
        )
        .accessibilityAddTraits(.isImage)
    }
}

/// Artwork from the server for a raw image path, with a placeholder while it
/// loads or when there is none. VoiceOver skips it: the song is named next to it.
struct QuizArtwork: View {
    let path: String?
    let side: CGFloat
    var cornerRadius: CGFloat = 24
    var placeholderSymbol = "opticaldisc"

    @Environment(\.quizArtworkSource) private var source
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(QuizPalette.surface)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.system(size: side * 0.4, weight: .light))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .animation(.easeInOut(duration: 0.4), value: image)
        .task(id: path) {
            let loaded = await source?.image(forPath: path)
            if !Task.isCancelled {
                image = loaded
            }
        }
        .accessibilityHidden(true)
    }
}

/// Where quiz artwork comes from: the connected server and its artwork loader.
struct QuizArtworkSource: Sendable {
    let origin: URL
    let loader: ArtworkLoader

    /// The image for a raw server image path, or nil.
    func image(forPath path: String?) async -> UIImage? {
        guard let path, let url = ImageURLBuilder.url(forRawPath: path, origin: origin) else {
            return nil
        }
        return await loader.image(for: url)
    }
}

extension EnvironmentValues {
    /// Artwork source for the quiz views; nil shows placeholders.
    var quizArtworkSource: QuizArtworkSource? {
        get { self[QuizArtworkSourceKey.self] }
        set { self[QuizArtworkSourceKey.self] = newValue }
    }
}

/// Names joined for display, e.g. "Alice, Bob and Charlie".
func quizNameList(_ names: [String]) -> String {
    ListFormatter.localizedString(byJoining: names)
}

private struct QuizArtworkSourceKey: EnvironmentKey {
    static let defaultValue: QuizArtworkSource? = nil
}
