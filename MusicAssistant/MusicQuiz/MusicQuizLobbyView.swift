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
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Private

    private func join(_ url: String) -> some View {
        VStack(spacing: 28) {
            QuizQRCode(content: url, side: 430)
                .shadow(color: QuizPalette.accent.opacity(0.35), radius: 40)
            Text("Scan to join")
                .font(.system(size: 54, weight: .heavy))
                .foregroundStyle(.white)
            HStack(spacing: 26) {
                step(1, Text("Scan"))
                step(2, Text("Pick a name"))
                step(3, Text("Play on your phone"))
            }
        }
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
    }

    private var rules: some View {
        VStack(alignment: .leading, spacing: 18) {
            model.game.label
                .font(.system(size: 40, weight: .bold))
                .foregroundStyle(.white)
            if let howToPlay = model.game.howToPlay {
                howToPlay
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 14) {
                chip(model.roundCount == 1 ? Text("1 round") : Text("\(model.roundCount) rounds"))
                if let seconds = model.state?.answerDuration {
                    chip(Text("\(seconds) seconds to answer"))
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
                Text("Players")
                Text("· \(names.count)").foregroundStyle(.white.opacity(0.5))
            }
            .font(.system(size: 38, weight: .bold))
            .foregroundStyle(.white)
            if names.isEmpty {
                Text("Waiting for the host to start the quiz…")
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.6))
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 128, maximum: 150), spacing: 14)],
                    alignment: .leading, spacing: 22
                ) {
                    ForEach(names, id: \.self) { name in
                        VStack(spacing: 10) {
                            QuizAvatar(name: name, size: 92)
                            Text(name)
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                        .transition(
                            reduceMotion
                                ? .opacity : .scale(scale: 0.4).combined(with: .opacity)
                        )
                    }
                }
                .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.4), value: names)
            }
        }
    }
}

/// A replay loads its music and first round.
struct MusicQuizPreparingView: View {
    var body: some View {
        VStack(spacing: 30) {
            ProgressView()
                .scaleEffect(1.6)
                .tint(QuizPalette.accent)
            Text("Preparing your game")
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
            Text("Waiting for the quiz to start")
                .font(.system(size: 48, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
