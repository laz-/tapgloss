import XCTest
@testable import OnscreenTranslator

final class TranscriptTests: XCTestCase {
    func testReadingOrder() {
        let rects = [
            CGRect(x: 10, y: 100, width: 50, height: 20),
            CGRect(x: 200, y: 12, width: 50, height: 20),
            CGRect(x: 10, y: 10, width: 50, height: 20),
        ]
        XCTAssertEqual(Transcript.make(rects: rects, texts: ["below", "right", "left"]), "left right\nbelow")
    }

    func testEmpty() {
        XCTAssertEqual(Transcript.make(rects: [], texts: []), "")
    }
}
