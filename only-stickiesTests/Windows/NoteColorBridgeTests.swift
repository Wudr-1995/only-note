import XCTest
@testable import only_stickies

final class NoteColorBridgeTests: XCTestCase {
    func testCSSColorMatchesStickyBackgroundPalette() {
        XCTAssertEqual(NoteColorBridge.cssColor(for: .yellow), "#fff2c2")
        XCTAssertEqual(NoteColorBridge.cssColor(for: .blue), "#c2e0ff")
        XCTAssertEqual(NoteColorBridge.cssColor(for: .pink), "#ffd9e0")
        XCTAssertEqual(NoteColorBridge.cssColor(for: .green), "#cff5c9")
        XCTAssertEqual(NoteColorBridge.cssColor(for: .purple), "#ded1ff")
        XCTAssertEqual(NoteColorBridge.cssColor(for: .orange), "#ffd4b0")
        XCTAssertEqual(NoteColorBridge.cssColor(for: .gray), "#dbdbdb")
    }
}
