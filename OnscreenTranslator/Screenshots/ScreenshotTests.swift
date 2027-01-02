import XCTest

/// Photographs the app's screens for a release candidate, in light and dark,
/// and on request in every language of the menus. Buttons are found by position
/// or identifier, because their names depend on the language.
/// `.github/workflows/screenshots.yml` runs this after `ScreenshotHistoryTests`
/// has put sample translations in History, and switches the simulator to light
/// or dark first, because `XCUIDevice.appearance` has no effect there. To add a screen, go there in
/// `photographEverything` and call `shoot`.
@MainActor
final class ScreenshotTests: XCTestCase {
    /// On the Mac, which a simulator can write to.
    private static let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCREENSHOTS"]!)

    private let app = XCUIApplication()
    private var language = "en"
    private var look = ""
    private var count = 0

    func testLight() {
        XCTAssertEqual(UIScreen.main.traitCollection.userInterfaceStyle, .light, "The simulator isn't light")
        photographEverything("light")
    }

    func testDark() {
        XCTAssertEqual(UIScreen.main.traitCollection.userInterfaceStyle, .dark, "The simulator isn't dark")
        photographEverything("dark")
    }

    func testLanguages() {
        let languages = ProcessInfo.processInfo.environment["SCREENSHOT_LANGUAGES"] ?? ""
        for language in languages.split(separator: " ") {
            self.language = String(language)
            photographEverything(self.language.replacingOccurrences(of: "-", with: "_"))
        }
    }

    private func photographEverything(_ look: String) {
        continueAfterFailure = false
        self.look = look
        count = 0

        for (step, name) in ["languages", "downloads", "shortcut", "history"].enumerated() {
            launch("-didCompleteSetup", "NO", "-setupStep", "\(step)", "-shortcutHasRun", "NO", "-saveShortcutRunsToHistory", "<false/>")
            shoot("setup-\(name)")
        }

        launch("-didCompleteSetup", "YES", "-shortcutHasRun", "NO")
        shoot("translate-new-user")

        launch("-didCompleteSetup", "YES", "-shortcutHasRun", "YES", "-saveShortcutRunsToHistory", "<true/>")
        shoot("translate")

        openTab(1)
        shoot("history")
        tap(app.cells.firstMatch)
        shoot("result-translated")
        tap(app.segmentedControls.buttons.element(boundBy: 1))
        shoot("result-original")
        tap(app.segmentedControls.buttons.element(boundBy: 2))
        shoot("result-text")
        goBack()

        openTab(2)
        shoot("settings-top")
        tap(app.buttons["addLanguage"])
        shoot("settings-add-language")
        goBack()
        app.swipeUp()
        app.swipeUp()
        shoot("settings-bottom")
        tap(app.buttons["about"])
        shoot("about")
        tap(app.buttons["reportProblem"])
        shoot("report-a-problem")

        // Last, because closing the alert needs a button without an identifier.
        launch("-didCompleteSetup", "YES", "-shortcutHasRun", "YES", "-saveShortcutRunsToHistory", "<true/>")
        openTab(2)
        app.swipeUp()
        app.swipeUp()
        tap(app.switches["saveHistory"].switches.firstMatch)
        shoot("settings-turn-off-history")
    }

    /// The arguments stand in for what the app would have saved. Where it asks
    /// for a `Bool` object, only <true/> and <false/> count as one.
    private func launch(_ arguments: String...) {
        app.launchArguments = ["-ocrLanguages", "ja,es-ES", "-AppleLanguages", "(\(language))"] + arguments
        app.launch()
    }

    private func openTab(_ index: Int) { tap(app.tabBars.buttons.element(boundBy: index)) }

    private func goBack() { tap(app.navigationBars.buttons.firstMatch) }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), "No \(element)")
        element.tap()
    }

    /// Waits until nothing moves anymore, such as the language checks.
    private func shoot(_ name: String) {
        count += 1
        if (4...12).contains(count), count != 10 { return } // TEMPORARY
        var last = Data()
        for _ in 0..<12 {
            Thread.sleep(forTimeInterval: 1)
            let new = XCUIScreen.main.screenshot().pngRepresentation
            if new == last { break }
            last = new
        }
        let file = String(format: "%02d-%@-%@.png", count, name, look)
        XCTAssertNoThrow(try last.write(to: Self.folder.appendingPathComponent(file)))
    }

    /// One picture of everything, with the same screen in another look below.
    nonisolated override class func tearDown() {
        MainActor.assumeIsolated { try? makeOverview() }
        super.tearDown()
    }

    private static func look(_ file: URL) -> String {
        file.deletingPathExtension().lastPathComponent.components(separatedBy: "-").last ?? ""
    }

    private static func makeOverview() throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let screens = Dictionary(grouping: files.filter { $0.pathExtension == "png" }) {
            $0.deletingPathExtension().lastPathComponent.split(separator: "-").dropLast().joined(separator: "-")
        }.sorted { $0.key < $1.key }
        guard !screens.isEmpty else { return }

        let looks = Set(files.map(look)).sorted { $0 == "light" || ($1 != "light" && $0 < $1) }
        let columns = 5, gap = 30.0, title = 40.0
        let size = CGSize(width: 400, height: 870)
        let rowHeight = title + Double(looks.count) * (size.height + gap) + gap
        let rows = (screens.count + columns - 1) / columns
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let canvas = CGSize(width: gap + Double(columns) * (size.width + gap), height: gap + Double(rows) * rowHeight)
        let overview = UIGraphicsImageRenderer(size: canvas, format: format).pngData { context in
            UIColor(white: 0.5, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: canvas))
            for (index, screen) in screens.enumerated() {
                let x = gap + Double(index % columns) * (size.width + gap)
                let y = gap + Double(index / columns) * rowHeight
                (screen.key as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: [
                    .font: UIFont.boldSystemFont(ofSize: 26), .foregroundColor: UIColor.white
                ])
                for file in screen.value {
                    let top = y + title + Double(looks.firstIndex(of: look(file)) ?? 0) * (size.height + gap)
                    UIImage(contentsOfFile: file.path)?
                        .draw(in: CGRect(origin: CGPoint(x: x, y: top), size: size))
                }
            }
        }
        try overview.write(to: folder.deletingLastPathComponent().appendingPathComponent("all-screens.png"))
    }
}
