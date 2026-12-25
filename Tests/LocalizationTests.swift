import Foundation
import Testing

@testable import MusicAssistant

@Suite("Translatable text")
struct LocalizationTests {
    @Test("counts take their singular or plural form from the string catalog")
    func plurals() {
        #expect(String(localized: "\(1) rounds played") == "1 round played")
        #expect(String(localized: "\(3) rounds played") == "3 rounds played")
        #expect(String(localized: "Up to \(1) typos allowed") == "Up to 1 typo allowed")
        #expect(String(localized: "Up to \(2) typos allowed") == "Up to 2 typos allowed")
    }

    @Test("a count inside a sentence takes its plural form there")
    func pluralInSentence() {
        let name = "Alice"
        #expect(String(localized: "\(name) wins with \(1) points") == "Alice wins with 1 point")
        #expect(String(localized: "\(name) wins with \(30) points") == "Alice wins with 30 points")
    }

    @MainActor
    @Test("the players of the quiz have a text of their own, apart from the speakers")
    func quizPlayers() {
        let title = MusicQuizLobbyView.playersTitle
        #expect(title.key == "quiz.players")
        #expect(String(localized: title) == "Players")
    }
}
