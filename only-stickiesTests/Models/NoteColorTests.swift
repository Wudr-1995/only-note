import XCTest
@testable import only_stickies

final class NoteColorTests: XCTestCase {
    func testDefaultIsYellow() {
        XCTAssertEqual(NoteColor.defaultValue, .yellow)
    }

    func testRawValuesAreStable() {
        // Raw values are persisted to db.json. They MUST not change.
        XCTAssertEqual(NoteColor.yellow.rawValue, "yellow")
        XCTAssertEqual(NoteColor.blue.rawValue, "blue")
        XCTAssertEqual(NoteColor.pink.rawValue, "pink")
        XCTAssertEqual(NoteColor.green.rawValue, "green")
        XCTAssertEqual(NoteColor.purple.rawValue, "purple")
        XCTAssertEqual(NoteColor.orange.rawValue, "orange")
        XCTAssertEqual(NoteColor.gray.rawValue, "gray")
    }

    func testCodableRoundTrip() throws {
        let original = NoteColor.pink
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(NoteColor.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testAllCases() {
        XCTAssertEqual(NoteColor.allCases.count, 7)
    }
}
