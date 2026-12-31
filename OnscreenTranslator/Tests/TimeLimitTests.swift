import XCTest
@testable import OnscreenTranslator

final class TimeLimitTests: XCTestCase {
    private struct Failure: Error {}

    func testReturnsResultInTime() async throws {
        let value = try await withTimeLimit(seconds: 5) { 42 }
        XCTAssertEqual(value, 42)
    }

    /// The bug behind the Shortcut's "unknown error": work that never reacts
    /// to cancellation must not hold up the timeout.
    func testGivesUpOnWorkThatIgnoresCancellation() async {
        let start = Date()
        do {
            _ = try await withTimeLimit(seconds: 0.2, onTimeout: { Failure() }) { () -> Int in
                await withCheckedContinuation { continuation in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                        continuation.resume(returning: 1)
                    }
                }
            }
            XCTFail("Expected a timeout")
        } catch {
            XCTAssertTrue(error is Failure)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
    }

    func testRetriesUntilSuccess() async throws {
        var calls = 0
        let value = try await retrying(delays: [0.01, 0.01], until: Date().addingTimeInterval(5)) { () -> Int in
            calls += 1
            if calls < 3 { throw Failure() }
            return calls
        }
        XCTAssertEqual(value, 3)
    }

    func testStopsWhenDelaysRunOut() async {
        var calls = 0
        do {
            try await retrying(delays: [0.01], until: Date().addingTimeInterval(5)) {
                calls += 1
                throw Failure()
            }
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is Failure)
        }
        XCTAssertEqual(calls, 2)
    }

    func testDoesNotWaitPastDeadline() async {
        var calls = 0
        do {
            try await retrying(delays: [10], until: Date().addingTimeInterval(1)) {
                calls += 1
                throw Failure()
            }
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error is Failure)
        }
        XCTAssertEqual(calls, 1)
    }

    func testShortcutsGetsTheRealMessage() {
        let error = TranslationError.requestFailed("Korean isn't 100% ready")
        XCTAssertEqual(String(localized: error.localizedStringResource), "Korean isn't 100% ready")
    }
}
