import XCTest
@testable import only_stickies

final class NoteTests: XCTestCase {
    func testCodableUsesISO8601Dates() throws {
        let date = Date(timeIntervalSince1970: 0)
        let note = Note(id: UUID(), color: .pink, frame: .default, pinned: true,
                        createdAt: date, modifiedAt: date)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(note)
        let json = String(data: data, encoding: .utf8)!
        XCTAssertTrue(json.contains("1970-01-01T00:00:00Z"), "Expected ISO 8601 UTC: \(json)")
    }

    func testCodableRoundTrip() throws {
        // Use a date on a second boundary: JSONEncoder/JSONDecoder's
        // .iso8601 date strategy is second-precision, so Date() (with
        // sub-second precision) loses precision in the round-trip.
        let date = Date(timeIntervalSince1970: 0)
        let note = Note(id: UUID(), color: .green, frame: .default, pinned: false,
                        createdAt: date, modifiedAt: date)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(note)
        let decoded = try decoder.decode(Note.self, from: data)
        XCTAssertEqual(decoded, note)
    }

    func testDecodingOldNotesDefaultsPresentationFields() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000001",
          "color": "yellow",
          "frame": {
            "origin": [10, 20],
            "size": [320, 240]
          },
          "pinned": false,
          "createdAt": "1970-01-01T00:00:00Z",
          "modifiedAt": "1970-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let note = try decoder.decode(Note.self, from: Data(json.utf8))

        XCTAssertEqual(note.fontFamily, .sans)
        XCTAssertEqual(note.collapsed, false)
    }

    func testCodableRoundTripIncludesPresentationFields() throws {
        let date = Date(timeIntervalSince1970: 0)
        let note = Note(
            id: UUID(),
            color: .green,
            frame: .default,
            pinned: true,
            fontFamily: .mono,
            collapsed: true,
            createdAt: date,
            modifiedAt: date
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let decoded = try decoder.decode(Note.self, from: try encoder.encode(note))

        XCTAssertEqual(decoded, note)
        XCTAssertEqual(decoded.fontFamily, .mono)
        XCTAssertEqual(decoded.collapsed, true)
    }
}
