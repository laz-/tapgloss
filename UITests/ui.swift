import XCTest

final class ShortcutsTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.apple.shortcuts")
    let own = XCUIApplication()

    func shot(_ name: String, of app: XCUIApplication? = nil) {
        let app = app ?? self.app
        let image = app.screenshot().image
        let size = CGSize(width: 300, height: 300 * image.size.height / image.size.width)
        let small = UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }())
            .image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        print("@@SHOT \(name) \(small.jpegData(compressionQuality: 0.5)!.base64EncodedString())")
        print("@@TREE \(name)\n\(app.debugDescription)\n@@END")
    }

    override func setUp() { continueAfterFailure = true }

    func newShortcut() {
        app.terminate()
        app.open(URL(string: "shortcuts://create-shortcut")!)
        for label in ["Continue", "Not Now"] where app.buttons[label].waitForExistence(timeout: 2) { app.buttons[label].tap() }
        _ = app.searchFields.firstMatch.waitForExistence(timeout: 20)
    }

    func search(_ text: String) {
        let field = app.searchFields.firstMatch
        guard field.waitForExistence(timeout: 10) else { return XCTFail("no search field") }
        for _ in 0..<5 where !app.keyboards.firstMatch.exists {
            sleep(2)
            if field.isHittable { field.tap() } else { field.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap() }
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 4)
        }
        guard app.keyboards.firstMatch.exists else { shot("nokeyboard"); return XCTFail("no keyboard") }
        // The keyboard's first-use tip covers the keys.
        if app.buttons["Continue"].waitForExistence(timeout: 2) { app.buttons["Continue"].tap() }
        if app.buttons["Clear text"].exists { app.buttons["Clear text"].tap() }
        app.typeText(text)
        sleep(2)
    }

    /// A new simulator takes minutes to index apps' actions.
    static var ready = false
    func warmUp() {
        guard !Self.ready else { return }
        let start = Date()
        while Date().timeIntervalSince(start) < 720 {
            newShortcut()
            search("TapGloss")
            if app.cells["Translate Current Screenshot"].waitForExistence(timeout: 30) {
                Self.ready = true
                print("@@READY after \(Int(Date().timeIntervalSince(start))) s")
                shot("search-app")
                return
            }
        }
        shot("never-ready")
        XCTFail("actions never indexed")
    }

    func add(_ action: String) {
        search(action)
        let cell = app.cells[action].firstMatch
        guard cell.waitForExistence(timeout: 8) else { shot("missing-\(action.filter { $0 != " " })"); return XCTFail("no \(action)") }
        cell.tap()
        sleep(2)
    }

    func run(_ name: String, _ action: String, play: Bool = false) {
        warmUp()
        guard Self.ready else { return }
        newShortcut()
        add("Take Screenshot")
        add(action)
        shot("\(name)-added")
        add("Quick Look")
        shot("\(name)-quicklook")
        guard play else { return }
        let button = app.buttons.matching(NSPredicate(format: "label IN {'Run', 'Play', 'Run Shortcut'}")).firstMatch
        if button.exists { button.tap() } else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.945)).tap() }
        sleep(6)
        shot("\(name)-run1")
        let board = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for target in [app, board] {
            for label in ["Allow", "Always Allow", "Allow Once"] where target.buttons[label].exists { target.buttons[label].tap(); sleep(5) }
        }
        shot("\(name)-run2")
    }

    func testB_Both() { run("Both", "Zebra Both", play: true) }
    func testFlow() {
        own.launchArguments = ["-didCompleteSetup", "YES", "-ocrLanguages", "ja-JP,ko-KR"]
        own.launch(); sleep(3)
        shot("1-before", of: own)
        own.buttons.matching(NSPredicate(format: "label CONTAINS 'Set up one-press'")).firstMatch.tap(); sleep(2)
        shot("2-setup", of: own)
        own.swipeUp(); sleep(1)
        shot("3-setup-end", of: own)
        run("Real", "Translate Current Screenshot", play: true)
        own.launch(); sleep(3)
        shot("4-after", of: own)
        own.buttons["Settings"].firstMatch.tap(); sleep(1); own.swipeUp(); sleep(1)
        shot("5-settings", of: own)
        own.buttons["Set up one-press translation"].firstMatch.tap(); sleep(1); own.swipeUp(); sleep(1)
        shot("6-setup-done", of: own)
    }

    override class func setUp() {
        XCUIApplication().launch()
        sleep(3)
    }
}
