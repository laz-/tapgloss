import SwiftUI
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

    func testEmailNamesTheSender() {
        XCTAssertEqual(
            ReportLink.emailBody(name: "Kim", description: "No prices", details: "iOS: 27.2.1"),
            "No prices\n\nName: Kim\niOS: 27.2.1"
        )
    }

    func testEmailLink() throws {
        let url = try XCTUnwrap(ReportLink.email(to: "support@example.com", subject: "A & B", body: "1 + 1\n가격"))
        XCTAssertEqual(url.scheme, "mailto")
        XCTAssertEqual(query(url), ["subject": "A & B", "body": "1 + 1\n가격"])
    }

    /// The email screen once closed by itself right after it opened.
    @MainActor
    func testEmailScreenStaysOpen() async throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { _ in }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        defer { window.isHidden = true }

        // The email section has more rows when there are pictures.
        for report in [ProblemReport(), ProblemReport(original: picture, translated: picture)] {
            let mail = MailAttempt()
            var appeared = 0
            var disappeared = 0
            let screen = Text("Email").onAppear { appeared += 1 }.onDisappear { disappeared += 1 }
            window.rootViewController = UIHostingController(rootView: ReportView(
                report: report, canSendMail: true, mail: mail, testMailScreen: AnyView(screen)
            ))
            window.makeKeyAndVisible()
            try await Task.sleep(for: .seconds(1))
            mail.open()
            try await Task.sleep(for: .seconds(3))
            XCTAssertTrue(mail.isOpen)
            XCTAssertEqual(appeared, 1)
            XCTAssertEqual(disappeared, 0)
            XCTAssertNotNil(window.rootViewController?.presentedViewController)
        }
    }

    @MainActor
    func testEmailScreenThatClosesByItselfIsAFailure() {
        let mail = MailAttempt()
        let start = Date()
        mail.open(now: start)
        XCTAssertEqual(mail.outcome(now: start + 0.5), .failed)
        XCTAssertEqual(mail.outcome(now: start + 10), .cancelled)
        mail.finish(.cancelled)
        XCTAssertFalse(mail.isOpen)
        XCTAssertEqual(mail.outcome(now: start + 0.5), .failed)
        mail.finish(.sent)
        XCTAssertEqual(mail.outcome(now: start + 0.5), .failed)
        XCTAssertEqual(mail.outcome(now: start + 10), .sent)
        mail.finish(.failed)
        XCTAssertEqual(mail.outcome(now: start + 10), .failed)
    }
}
