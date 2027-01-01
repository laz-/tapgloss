import XCTest
@testable import OnscreenTranslator

final class ParagraphMergerTests: XCTestCase {
    func testWrappedLinesAreJoined() {
        XCTAssertEqual(merge([
            line("The bus leaves the square every thirty", width: 620, baseline: 100),
            line("minutes. The last one comes back at", width: 600, baseline: 146),
            line("eight.", width: 90, baseline: 192)
        ]), ["The bus leaves the square every thirty minutes. The last one comes back at eight."])
    }

    func testJapaneseLinesAreJoinedWithoutSpaces() {
        XCTAssertEqual(merge([
            line("午前十一時まで、お飲み物に", width: 416, baseline: 100),
            line("トーストとゆで卵が付きます。", width: 440, baseline: 146)
        ]), ["午前十一時まで、お飲み物にトーストとゆで卵が付きます。"])
    }

    /// "유|닉스" became "Nicks" on the phone.
    func testKoreanWordsSplitByAWrapAreRepaired() {
        for (first, second, joined) in [
            ("애플의 macOS도 유", "닉스를 기반으로 한다.", "유닉스를"),
            ("여러 리눅스 배포", "판과 안드로이드는 커널을 쓴다.", "배포판과"),
            ("리눅스와 macOS를 비", "롯한 여러 운영체제", "비롯한"),
            ("우리 주변 곳곳에 남아 있", "다. 데비안과 우분투", "있다."),
            ("새로 나온 macOS", "를 설치했다.", "macOS를")
        ] {
            XCTAssertTrue(korean(first, second).contains(joined), korean(first, second))
        }
    }

    func testKoreanLinesKeepTheirSpaces() {
        for (first, second) in [
            ("커널을 사용한다.", "맥과 아이폰에서"), ("커널을 사용한다. 맥과", "아이폰에서 동작하는"),
            ("반세기가 넘었지만, 그", "철학과 설계는"), ("윈도우에서도", "WSL을 쓸 수 있다.")
        ] {
            XCTAssertEqual(korean(first, second), first + " " + second)
        }
    }

    /// There was room for the next letter, so this page doesn't split words.
    func testKoreanPageThatKeepsWordsWhole() {
        XCTAssertEqual(merge([
            line("배송은 보통 이틀 정도 걸리며 산간", width: 480, baseline: 100),
            line("지역은 하루가 더 필요할 수 있습니다", width: 560, baseline: 146)
        ]), ["배송은 보통 이틀 정도 걸리며 산간 지역은 하루가 더 필요할 수 있습니다"])
    }

    /// Real sentences wrapped at many widths. A split word spoils the
    /// translation, and a missing space rarely does.
    func testKoreanWrapsAtManyWidths() {
        let text = "비가 오는 날에는 우산을 꼭 챙기세요. 지하철역까지 걸어서 십 분 정도 걸리지만, 그 길에는 비를 피할 곳이 거의 없습니다. 고양이는 하루에 열두 시간 이상 잠을 잔다. 깨어 있는 동안에도 대부분 창밖을 바라보며 시간을 보낸다."
        var wraps = 0, splitWords = 0
        for width in stride(from: CGFloat(420), through: 1000, by: 20) {
            let screen = Screen(background: .white)
            let lines = Screen.wrap(text, width: width, size: 40, splitsWords: true)
            screen.paragraph(lines, x: 40, y: 40, size: 40)
            let result = screen.recognized().map(\.text)
            XCTAssertEqual(result.count, 1, "\(result)")
            XCTAssertEqual(result.joined().filter { $0 != " " }, text.filter { $0 != " " })
            wraps += lines.count - 1
            let words = Set(text.split(separator: " "))
            splitWords += result.joined().split(separator: " ").filter { piece in
                !words.contains(piece) && words.contains { $0.count > piece.count && $0.hasPrefix(piece) }
            }.count
        }
        XCTAssertLessThanOrEqual(splitWords * 20, wraps, "\(splitWords) words still split in \(wraps) wraps")
    }

    private func korean(_ first: String, _ second: String) -> String {
        merge([line(first, width: 600, baseline: 100), line(second, width: 610, baseline: 146)]).joined(separator: " | ")
    }

    func testLatinLineInsideAKoreanParagraph() {
        XCTAssertEqual(merge([
            line("공원 안내 화면은 다른 컴퓨터에서도", width: 560, baseline: 100),
            line("SDK(Software Development Kit)", width: 560, baseline: 146),
            line("환경을 만들어 바꿀 수 있다.", width: 500, baseline: 192)
        ]).count, 1)
        // An English heading, and the English version of a Korean text.
        XCTAssertEqual(merge([
            line("A short guide to the lake path", width: 560, baseline: 100),
            line("산책로는 지금도 여러 곳에 남아 있다", width: 560, baseline: 146)
        ]).count, 2)
        XCTAssertEqual(merge([
            line("산책로는 지금도 호수를 따라 길게", width: 560, baseline: 100),
            line("이어지고 늘 열려 있다.", width: 550, baseline: 146),
            line("The path still follows the lake", width: 560, baseline: 192)
        ]).count, 2)
    }

    func testHeadingsStaySeparate() {
        let body = "Bring water and a jacket, even in summer"
        for heading in [
            line("Before you set off on the long trail", width: 640, baseline: 100, bold: true),
            line("Before you set off on the long trail", width: 800, baseline: 100, size: 42),
            line("Before you set off on the long trail", width: 640, baseline: 100, color: RGB(r: 200, g: 40, b: 40))
        ] {
            XCTAssertEqual(merge([heading, line(body, width: 640, baseline: 146)]).count, 2)
        }
    }

    func testListItemsStaySeparate() {
        // Far apart, like rows of a settings list.
        XCTAssertEqual(merge([
            line("notifications and sounds", width: 400, baseline: 100),
            line("privacy and security tools", width: 410, baseline: 180)
        ]).count, 2)
        // Close together, but the next item would have fit on the line above.
        XCTAssertEqual(merge([
            line("tea", width: 50, baseline: 100), line("coffee with oat milk", width: 330, baseline: 146)
        ]).count, 2)
        XCTAssertEqual(merge([
            line("Green tea", width: 150, baseline: 100), line("Black tea", width: 150, baseline: 146)
        ]).count, 2)
        XCTAssertEqual(merge([
            line("1. Boil the water for the tea", width: 440, baseline: 100),
            line("2. Warm the pot and the cups", width: 440, baseline: 146)
        ]).count, 2)
    }

    func testPricesStaySeparate() {
        XCTAssertEqual(merge([
            line("ブレンドコーヒー", width: 256, baseline: 100), line("480円", width: 90, baseline: 146)
        ]).count, 2)
    }

    private func merge(_ lines: [TextLine]) -> [String] {
        ParagraphMerger.merge(lines, confidences: lines.map { _ in 1 }).map(\.text)
    }

    private func line(
        _ text: String, width: CGFloat, baseline: CGFloat, size: CGFloat = 32, bold: Bool = false,
        color: RGB = RGB(r: 0, g: 0, b: 0)
    ) -> TextLine {
        let ink = CGRect(x: 40, y: baseline - size * 0.75, width: width, height: size)
        return TextLine(
            text: text, rect: ink, ink: ink, baseline: baseline, fontSize: size, rows: 1, isBold: bold,
            foreground: color, background: RGB(r: 255, g: 255, b: 255), isFlat: true
        )
    }
}
