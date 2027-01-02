import XCTest

/// Photographs the app's screens for a release candidate, in light and dark.
/// `.github/workflows/screenshots.yml` runs this after `ScreenshotHistoryTests`
/// has put sample translations in History, and switches the simulator to light
/// or dark first, because `XCUIDevice.appearance` has no effect there. To add a screen, go there in
/// `photographEverything` and call `shoot`.
@MainActor
final class ScreenshotTests: XCTestCase {
    /// On the Mac, which a simulator can write to.
    private static let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SCREENSHOTS"]!)

    private let app = XCUIApplication()
    private var look = ""
    private var count = 0

    func testLight() { photographEverything(.light, "light") }
    func testDark() { photographEverything(.dark, "dark") }

    private func photographEverything(_ style: UIUserInterfaceStyle, _ look: String) {
        continueAfterFailure = false
        self.look = look
        XCTAssertEqual(UIScreen.main.traitCollection.userInterfaceStyle, style, "The simulator isn't \(look)")

        for (step, name) in ["languages", "downloads", "shortcut", "history"].enumerated() {
            launch("-didCompleteSetup", "NO", "-setupStep", "\(step)", "-shortcutHasRun", "NO", "-saveShortcutRunsToHistory", "<false/>")
            shoot("setup-\(name)")
        }

        launch("-didCompleteSetup", "YES", "-shortcutHasRun", "NO")
        shoot("translate-new-user")

        launch("-didCompleteSetup", "YES", "-shortcutHasRun", "YES", "-saveShortcutRunsToHistory", "<true/>")
        shoot("translate")

        openTab("History")
        shoot("history")
        tap(app.cells.firstMatch)
        shoot("result-translated")
        tap(app.segmentedControls.buttons["Original"])
        shoot("result-original")
        tap(app.segmentedControls.buttons["Text"])
        shoot("result-text")
        goBack()

        openTab("Settings")
        shoot("settings-top")
        tap(app.buttons["Add Language"])
        shoot("settings-add-language")
        goBack()
        app.swipeUp()
        app.swipeUp()
        shoot("settings-bottom")
        tap(app.switches["Save translations to History"].switches.firstMatch)
        shoot("settings-turn-off-history")
        tap(app.alerts.buttons["Cancel"])
        tap(app.buttons["About"])
        shoot("about")
        tap(app.buttons["Report a Problem"])
        shoot("report-a-problem")
    }

    /// The arguments stand in for what the app would have saved. Where it asks
    /// for a `Bool` object, only <true/> and <false/> count as one.
    private func launch(_ arguments: String...) {
        app.launchArguments = ["-ocrLanguages", "ja,es-ES"] + arguments
        app.launch()
    }

    private func openTab(_ name: String) { tap(app.tabBars.buttons[name]) }

    private func goBack() { tap(app.navigationBars.buttons.firstMatch) }

    private func tap(_ element: XCUIElement) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), "No \(element)")
        element.tap()
    }

    /// Waits until nothing moves anymore, such as the language checks.
    private func shoot(_ name: String) {
        count += 1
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

    /// One picture of everything, with each dark screen below its light one.
    nonisolated override class func tearDown() {
        MainActor.assumeIsolated { try? makeOverview() }
        super.tearDown()
    }

    private static func makeOverview() throws {
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        let screens = Dictionary(grouping: files.filter { $0.pathExtension == "png" }) {
            $0.deletingPathExtension().lastPathComponent.split(separator: "-").dropLast().joined(separator: "-")
        }.sorted { $0.key < $1.key }
        guard !screens.isEmpty else { return }

        let columns = 5, gap = 30.0, title = 40.0
        let size = CGSize(width: 400, height: 870)
        let rowHeight = title + 2 * (size.height + gap) + gap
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
                    let dark = file.lastPathComponent.hasSuffix("-dark.png")
                    let top = y + title + (dark ? size.height + gap : 0)
                    UIImage(contentsOfFile: file.path)?
                        .draw(in: CGRect(origin: CGPoint(x: x, y: top), size: size))
                }
            }
        }
        try overview.write(to: folder.deletingLastPathComponent().appendingPathComponent("all-screens.png"))
    }
}
