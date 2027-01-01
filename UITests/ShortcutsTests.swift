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
        // Shortcuts seems to index while it's left alone, so restart it rarely.
        newShortcut()
        sleep(90)
        while Date().timeIntervalSince(start) < 1200 {
            newShortcut()
            for _ in 0..<5 {
                search("TapGloss")
                if app.cells["Translate Current Screenshot"].waitForExistence(timeout: 40) {
                    Self.ready = true
                    print("@@READY after \(Int(Date().timeIntervalSince(start))) s")
                    return
                }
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

    func testOptionalStep() {
        own.launchArguments = ["-didCompleteSetup", "YES"]
        own.launch(); sleep(3)
        own.buttons.matching(NSPredicate(format: "label CONTAINS 'Set up one-press'")).firstMatch.tap(); sleep(2)
        shot("1-page", of: own)
        warmUp()
        guard Self.ready else { return }
        newShortcut()
        for action in ["Take Screenshot", "Translate Current Screenshot", "Quick Look", "Get Current App"] { add(action) }
        shot("2-four")
        // The new action is last, just under Quick Look.
        let last = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'app'")).allElementsBoundByIndex.last
        print("@@LAST \(last?.label ?? "none") \(last?.frame ?? .zero)")
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let y = last?.frame.midY ?? 395
        let from = origin.withOffset(CGVector(dx: 60, dy: y))
        from.press(forDuration: 1.2, thenDragTo: origin.withOffset(CGVector(dx: 60, dy: 130)), withVelocity: .slow, thenHoldForDuration: 1)
        sleep(3)
        shot("3-dragged")
        let arrow = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'show more' OR label CONTAINS[c] 'expand' OR label CONTAINS[c] 'disclos'")).firstMatch
        print("@@ARROW \(arrow.exists)")
        if arrow.exists { arrow.tap() } else {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.79, dy: 0.335)).tap()
        }
        sleep(2)
        shot("4-arrow")
        let fields = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Source App' OR placeholderValue == 'Source App'"))
        print("@@FIELDS \(fields.count)")
        if fields.count > 0 { fields.element(boundBy: fields.count - 1).tap() }
        sleep(3)
        shot("5-field")
        let variable = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Current App'")).allElementsBoundByIndex.last
        if let variable { variable.tap() }
        sleep(2)
        shot("6-chosen")
    }

    override class func setUp() {
        XCUIApplication().launch()
        sleep(3)
    }
}
