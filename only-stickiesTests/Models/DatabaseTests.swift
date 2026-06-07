import XCTest
@testable import only_stickies

final class DatabaseTests: XCTestCase {
    func testEmptyDatabase() {
        let db = Database()
        XCTAssertEqual(db.schemaVersion, 1)
        XCTAssertTrue(db.notes.isEmpty)
    }

    func testCodableRoundTrip() throws {
        let id = UUID()
        let note = Note(id: id, color: .blue, frame: .default, pinned: true,
                        createdAt: Date(timeIntervalSince1970: 0),
                        modifiedAt: Date(timeIntervalSince1970: 0))
        var db = Database()
        db.notes[id.uuidString] = note

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(db)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Database.self, from: data)

        XCTAssertEqual(decoded.notes[id.uuidString], note)
    }
}
