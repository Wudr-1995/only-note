import XCTest
@testable import only_stickies

final class TitleExtractorTests: XCTestCase {
    func testEmptyContent() {
        XCTAssertEqual(TitleExtractor.extract(from: ""), "无标题便笺")
    }

    func testWhitespaceOnly() {
        XCTAssertEqual(TitleExtractor.extract(from: "   \n\n  "), "无标题便笺")
    }

    func testH1Title() {
        XCTAssertEqual(TitleExtractor.extract(from: "# 周计划\n\nbody"), "周计划")
    }

    func testH1WithExtraHashes() {
        XCTAssertEqual(TitleExtractor.extract(from: "## 副标题\nbody"), "副标题")
    }

    func testPlainTextTitle() {
        XCTAssertEqual(TitleExtractor.extract(from: "Just a plain line\nmore"), "Just a plain line")
    }

    func testTruncatesLongTitle() {
        let long = String(repeating: "a", count: 50)
        let title = TitleExtractor.extract(from: long)
        XCTAssertEqual(title.count, 30)
    }

    func testSkipsLeadingBlankLines() {
        XCTAssertEqual(TitleExtractor.extract(from: "\n\n# Real Title"), "Real Title")
    }
}
