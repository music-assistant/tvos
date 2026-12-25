import MusicAssistantKit
import SwiftUI

/// The lobby: how to join (QR code and steps), how to play, and who is in.
struct MusicQuizLobbyView: View {
    let model: MusicQuizDashboardModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 80) {
            if let joinURL = model.joinURL {
                join(joinURL)
            }
            VStack(alignment: .leading, spacing: 34) {
                rules
                players
                if let deadline = model.autoStartAt {
                    QuizAutoStartPill(deadline: deadline)
                }
            }
            .frame(maxWidth: model.joinURL == nil ? 1200 : .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Heading of the players, with a key of its own: elsewhere "Players" are speakers.
    static let playersTitle = LocalizedStringResource(
        "quiz.players",
        defaultValue: "Players",
        comment: "Heading of the list of people who joined the quiz. Here a player is a person."
    )

    // MARK: - Private

    private func join(_ url: String) -> some View {
        VStack(spacing: 28) {
            QuizQRCode(content: url, side: 430)
                .shadow(color: QuizPalette.accent.opacity(0.35), radius: 40)
            Text("Scan to join", comment: "Under the QR code: scan it to join the quiz.")
                .font(.system(size: 54, weight: .heavy))
                .foregroundStyle(.white)
            HStack(spacing: 26) {
                step(
                    1,
                    Text(
                        "Scan",
                        comment: "Step 1 of joining the quiz: scan the QR code with a phone."
                    )
                )
                step(
                    2,
                    Text(
                        "Pick a name",
                        comment: "Step 2 of joining the quiz: choose the name to play under."
                    )
                )
                step(
                    3,
                    Text(
                        "Play on your phone",
                        comment: "Step 3 of joining the quiz: play the quiz on a phone. This is not about playing music."
                    )
                )
            }
        }
        .accessibilityElement(children: .combine)
        // The address, for who cannot scan the code.
        .accessibilityValue(Text(verbatim: url))
    }

    private func step(_ number: Int, _ label: Text) -> some View {
        HStack(spacing: 10) {
            Text("\(number)")
                .font(.system(size: 20, weight: .heavy))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(Circle().fill(.white.opacity(0.16)))
            label
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize()
        }
        .accessibilityElement(children: .combine)
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 18) {
            model.game.label
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            if let howToPlay = model.game.howToPlay {
                howToPlay
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                chip(
                    Text(
                        "\(model.roundCount) rounds",
                        comment: "The length of the quiz. %lld is the number of rounds."
                    )
                )
                if let seconds = model.state?.answerDuration {
                    chip(
                        Text(
                            "\(seconds) seconds to answer",
                            comment: "The time people get to answer in each round of the quiz. %lld is the number of seconds."
                        )
                    )
                }
            }
        }
        .padding(34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .quizCard()
    }

    private func chip(_ label: Text) -> some View {
        label
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(.white.opacity(0.12), in: Capsule())
    }

    private var players: some View {
        let names = model.lobbyPlayers
        return VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Text(Self.playersTitle)
                Text("· \(names.count)").foregroundStyle(.white.opacity(0.5))
            }
            .font(.system(size: 38, weight: .bold))
            .foregroundStyle(.white)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                Text(
                    "\(names.count) players",
                    comment: "VoiceOver: heading of the list of people who joined the quiz. %lld is how many people there are."
                )
            )
            .accessibilityAddTraits(.isHeader)
            if names.isEmpty {
                Text(
                    "Waiting for the host to start the quiz…",
                    comment: "The host is the person who runs the quiz."
                )
                .font(.system(size: 28))
                .foregroundStyle(.white.opacity(0.6))
            } else {
                ViewThatFits(in: .vertical) {
                    playerGrid(names, chip: .roomy)
                    GeometryReader { geometry in
                        let grid = QuizLobbyGrid(count: names.count, size: geometry.size)
                        playerGrid(
                            Array(names.prefix(grid.visibleCount)), chip: .small,
                            hidden: grid.hiddenCount
                        )
                    }
                }
            }
        }
    }

    /// The players' chips, and a last one counting `hidden` players who do not fit.
    private func playerGrid(
        _ names: [String], chip: QuizLobbyGrid.Chip, hidden: Int = 0
    ) -> some View {
        LazyVGrid(
            columns: [
                GridItem(
                    .adaptive(minimum: chip.size.width, maximum: chip.maxWidth),
                    spacing: chip.spacing.width
                )
            ],
            alignment: .leading, spacing: chip.spacing.height
        ) {
            ForEach(names, id: \.self) { name in
                VStack(spacing: chip.gap) {
                    QuizAvatar(name: name, size: chip.avatar)
                    Text(name)
                        .font(.system(size: chip.nameSize, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                }
                .frame(height: chip.size.height, alignment: .top)
                .accessibilityElement(children: .combine)
                .transition(
                    reduceMotion
                        ? .opacity : .scale(scale: 0.4).combined(with: .opacity)
                )
            }
            if hidden > 0 {
                Text("+\(hidden)")
                    .font(.system(size: chip.avatar * 0.36, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: chip.avatar, height: chip.avatar)
                    .background(Circle().fill(.white.opacity(0.12)))
                    .frame(height: chip.size.height, alignment: .top)
                    .accessibilityLabel(
                        Text(
                            "\(hidden) more players",
                            comment: "VoiceOver: players are the people who play the quiz. %lld is how many more there are than fit on the screen."
                        )
                    )
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.4), value: names)
    }
}

/// A replay loads its music and first round.
struct MusicQuizPreparingView: View {
    var body: some View {
        VStack(spacing: 30) {
            ProgressView()
                .scaleEffect(1.6)
                .tint(QuizPalette.accent)
                .accessibilityHidden(true)
            Text(
                "Preparing your game",
                comment: "Shown while a new quiz is made ready. A game is one complete quiz, from the first round to the final results."
            )
            .font(.system(size: 56, weight: .heavy))
            .foregroundStyle(.white)
            Text("Loading your selected music and creating the rounds. This may take a moment.")
                .font(.system(size: 30))
                .foregroundStyle(.white.opacity(0.65))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 1000)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// No game yet, or a phase this app does not know.
struct MusicQuizWaitingView: View {
    var body: some View {
        VStack(spacing: 30) {
            Image(systemName: "opticaldisc")
                .font(.system(size: 120, weight: .ultraLight))
                .foregroundStyle(QuizPalette.accent.opacity(0.7))
                .accessibilityHidden(true)
            Text("Waiting for the quiz to start")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// How many of the lobby's players get a chip in a box of `size` once the
/// roomy chips do not fit: smaller chips for all of them, or for the rows that
/// fit with the last place counting the players left out.
struct QuizLobbyGrid {
    /// A player chip's look and the room it takes.
    struct Chip {
        /// Smallest width and the height of a chip.
        let size: CGSize
        let maxWidth: CGFloat
        /// Room between chips.
        let spacing: CGSize
        let avatar: CGFloat
        /// Room between the avatar and the name.
        let gap: CGFloat
        let nameSize: CGFloat

        static let roomy = Chip(
            size: CGSize(width: 128, height: 130), maxWidth: 150,
            spacing: CGSize(width: 14, height: 22), avatar: 92, gap: 10, nameSize: 22
        )
        /// The chips of a crowded lobby.
        static let small = Chip(
            size: CGSize(width: 100, height: 96), maxWidth: 120,
            spacing: CGSize(width: 12, height: 16), avatar: 64, gap: 8, nameSize: 20
        )
    }

    /// Players shown with a chip of their own.
    let visibleCount: Int
    /// Players counted on the last chip; 0 when everyone fits.
    let hiddenCount: Int

    init(count: Int, size: CGSize) {
        let chip = Chip.small
        let columns = max(
            1, Int((size.width + chip.spacing.width) / (chip.size.width + chip.spacing.width))
        )
        let rows = max(
            1, Int((size.height + chip.spacing.height) / (chip.size.height + chip.spacing.height))
        )
        let places = columns * rows
        visibleCount = count <= places ? count : places - 1
        hiddenCount = count - visibleCount
    }
}
