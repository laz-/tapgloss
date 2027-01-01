import XCTest
import UIKit
@testable import OnscreenTranslator

/// The screens of `GeneratedScreenTests` once more, with real sentences.
/// See `SavedTranslations` for where they come from.
extension GeneratedScreenTests {
    func testEveryScreenWithSavedTranslations() async throws {
        try await forEveryScreen { screen in
            // Nothing saved for any text of this screen: a gap to report, not a bug.
            let known = screen.sends.contains {
                SavedTranslationEngine.answer($0, from: screen.language, to: "en").0 != nil
            }
            guard known else {
                for text in screen.sends { print("SAVED none | \(screen.name) | \(text) |") }
                return
            }
            let engine = SavedTranslationEngine(for: screen)
            let output = try await ScreenshotTranslator.translate(
                UIImage(cgImage: screen.image),
                settings: AppSettings(targetLanguageCode: "en", sourceLanguages: [screen.language], understoodLanguages: []),
                engine: engine
            )
            let origins = engine.origins
            let used = SavedTranslationEngine.Origin.allCases.filter { origins.values.contains($0) }
            let attachment = XCTAttachment(image: output.image)
            attachment.name = "saved-\(screen.name)-from-\(used.map(\.rawValue).joined(separator: "-and-")).png"
            attachment.lifetime = .keepAlways
            self.add(attachment)
            for (box, translation) in zip(output.boxes, output.translations) {
                guard let origin = origins[box.text] else { continue }
                print("SAVED \(origin.rawValue) | \(screen.name) | \(box.text) | \(origin == .none ? "" : translation)")
            }
            try self.checkRules(
                screen.image, boxes: output.boxes, translations: output.translations,
                name: "\(screen.name), saved translations", screen
            )
        }
    }

    /// The Mac only translates texts that are listed, so a new screen's texts
    /// have to be added to the list.
    func testSavedTranslationsListEveryText() {
        let texts = Dictionary(grouping: ScreenCase.all, by: \.language).mapValues { Set($0.flatMap(\.sends)) }
        for (language, sent) in texts.sorted(by: { $0.key < $1.key }) {
            let listed = Set(SavedTranslations.apple.phrases(from: language, to: "en").keys)
            let missing = sent.subtracting(listed).sorted().map { "\"\($0)\" : null" }
            XCTAssertTrue(
                missing.isEmpty,
                "Add these to \"\(language)\" in SavedTranslations.json: \(missing.joined(separator: ", "))"
            )
            for text in listed.subtracting(sent).sorted() {
                print("SAVED unused | \(language) | \(text) |")
            }
        }
    }
}
