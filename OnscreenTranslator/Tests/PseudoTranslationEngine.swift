import Foundation
import Translation
@testable import OnscreenTranslator

/// Stands in for Apple's translation, which doesn't run in the simulator.
final class PseudoTranslationEngine: TranslationEngine, @unchecked Sendable {
    enum Style {
        /// Fixed answers. Anything else comes back unchanged.
        case phrases([String: String])
        /// This many made-up English words, whatever the text.
        case words(Int)
        case rightToLeft
    }

    private let style: Style
    private let lock = NSLock()
    private var received: [String] = []

    init(_ style: Style) { self.style = style }

    /// Everything the app asked for so far.
    var requests: [String] { lock.withLock { received } }

    func status(from source: String, to target: String) async -> LanguageAvailability.Status { .installed }

    func translate(_ texts: [String], from source: String, to target: String, timeLimit: Double) async throws -> [String] {
        let start = lock.withLock {
            received += texts
            return received.count - texts.count
        }
        return texts.enumerated().map { index, text in
            // Like Apple's, this takes every line as a text of its own and puts
            // an empty line between the results.
            text.components(separatedBy: "\n").map { translate($0, at: start + index) }.joined(separator: "\n\n")
        }
    }

    private func translate(_ line: String, at index: Int) -> String {
        switch style {
        case .phrases(let phrases): return phrases[line] ?? line
        case .words(let count): return Self.words(count, startingAt: index)
        case .rightToLeft: return "مرحبا بكم في المدينة القديمة"
        }
    }

    static func words(_ count: Int, startingAt start: Int) -> String {
        let names = ["Apple", "Bridge", "Castle", "Dinner", "Engine", "Flower", "Garden", "Harbor"]
        return (0..<count).map { names[(start + $0) % names.count] }.joined(separator: " ")
    }
}
