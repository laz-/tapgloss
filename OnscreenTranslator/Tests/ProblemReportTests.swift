import XCTest
@testable import OnscreenTranslator

final class ProblemReportTests: XCTestCase {
    private func query(_ url: URL) -> [String: String] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
    }

    func testDetailsNameTheBuildAndTheLanguages() {
        let report = ProblemReport(languagePair: "KO→EN", message: "Translation timed out.")
        let details = report.details(
            settings: AppSettings.fromDefaults().withTarget("en"), version: "270115 (142)", system: "27.2.1", model: "iPhone18,3"
        )
        for line in ["TapGloss: 270115 (142)", "iOS: 27.2.1", "Model: iPhone18,3", "Languages: KO→EN",
                     "Translate into: en", "Message: Translation timed out."] {
            XCTAssertTrue(details.components(separatedBy: "\n").contains(line), line)
        }
    }

    func testGitHubFormIsFilledIn() {
        let description = "1 + 1 & \"café\" #2\n가격이 없어요"
        let link = ReportLink.gitHub(description: description, details: "iOS: 27.2.1")
        XCTAssertFalse(link.isCut)
        XCTAssertFalse(link.url.absoluteString.contains("+"))
        XCTAssertEqual(query(link.url), ["template": "problem.yml", "description": description, "details": "iOS: 27.2.1"])
    }

    func testLongDescriptionIsPastedInstead() {
        let link = ReportLink.gitHub(description: String(repeating: "가격", count: 1000), details: "iOS: 27.2.1")
        XCTAssertTrue(link.isCut)
        XCTAssertEqual(query(link.url)["description"], ReportLink.pasteNote)
        XCTAssertEqual(query(link.url)["details"], "iOS: 27.2.1")
    }

    func testEmailLink() throws {
        let url = try XCTUnwrap(ReportLink.email(to: "support@example.com", subject: "A & B", body: "1 + 1\n가격"))
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertEqual(query(url), ["subject": "A & B", "body": "1 + 1\n가격"])
    }
}
