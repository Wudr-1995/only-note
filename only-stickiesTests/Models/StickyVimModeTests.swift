import XCTest
@testable import only_stickies

final class StickyVimModeTests: XCTestCase {
    func testChipLettersCoverTheThreeModes() {
        XCTAssertEqual(StickyVimMode.normal.chipLetter, "N")
        XCTAssertEqual(StickyVimMode.insert.chipLetter, "I")
        XCTAssertEqual(StickyVimMode.visual.chipLetter, "V")
    }

    func testChipLettersAreDistinct() {
        let letters = StickyVimMode.allCases.map(\.chipLetter)
        XCTAssertEqual(Set(letters).count, letters.count)
    }

    func testRawValuesMatchTheEditorProtocol() {
        XCTAssertEqual(StickyVimMode(rawValue: "normal"), .normal)
        XCTAssertEqual(StickyVimMode(rawValue: "insert"), .insert)
        XCTAssertEqual(StickyVimMode(rawValue: "visual"), .visual)
        XCTAssertNil(StickyVimMode(rawValue: "replace"))
    }
}

final class MarkdownEditorVimModeTests: XCTestCase {
    func testMapsKnownModeStrings() {
        XCTAssertEqual(MarkdownEditor.vimMode(from: "normal"), .normal)
        XCTAssertEqual(MarkdownEditor.vimMode(from: "insert"), .insert)
        XCTAssertEqual(MarkdownEditor.vimMode(from: "visual"), .visual)
    }

    func testTreatsMissingAndUnknownModesAsNoMode() {
        // A null mode is what the editor sends when Vim is switched off.
        XCTAssertNil(MarkdownEditor.vimMode(from: nil))
        XCTAssertNil(MarkdownEditor.vimMode(from: NSNull()))
        XCTAssertNil(MarkdownEditor.vimMode(from: 42))
        XCTAssertNil(MarkdownEditor.vimMode(from: "something-else"))
    }
}
