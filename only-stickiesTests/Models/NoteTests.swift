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
        XCTAssertFalse(note.vimEnabled)
    }

    func testCodableRoundTripIncludesPresentationFields() throws {
        let date = Date(timeIntervalSince1970: 0)
        let note = Note(
            id: UUID(),
            color: .green,
            frame: .default,
            pinned: true,
            fontFamily: .mono,
            fontSize: 17,
            collapsed: true,
            vimEnabled: true,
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
        XCTAssertEqual(decoded.fontSize, 17)
        XCTAssertEqual(decoded.collapsed, true)
        XCTAssertTrue(decoded.vimEnabled)
    }

    // MARK: - Font size

    func testFontSizeDefaultsToThirteen() {
        let date = Date(timeIntervalSince1970: 0)
        let note = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                        createdAt: date, modifiedAt: date)
        XCTAssertEqual(note.fontSize, 13.0)
    }

    func testFontSizeIsClampedToTheSupportedRange() {
        let date = Date(timeIntervalSince1970: 0)
        let tooSmall = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                            fontSize: 2, createdAt: date, modifiedAt: date)
        let tooBig = Note(id: UUID(), color: .yellow, frame: .default, pinned: false,
                          fontSize: 99, createdAt: date, modifiedAt: date)
        XCTAssertEqual(tooSmall.fontSize, 10.0)
        XCTAssertEqual(tooBig.fontSize, 20.0)
    }

    /// 升级兼容：老库里没有 fontSize 字段。
    ///
    /// 老版本把字号存在全局，用户改过一次全局值，所有便签一起变。
    /// 升级后这些便签的字号不能跳回默认 —— 要沿用当时那份全局值。
    func testDecodingOldNoteUsesTheLegacyFontSizeFallback() throws {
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

        let note = try Note.withLegacyFontSizeFallback(18) {
            try decoder.decode(Note.self, from: Data(json.utf8))
        }

        XCTAssertEqual(note.fontSize, 18.0)
    }

    /// 回退值用完必须还原，不能漏给后面的解码。
    func testLegacyFontSizeFallbackIsRestoredAfterDecoding() throws {
        let json = """
        {
          "id": "00000000-0000-0000-0000-000000000002",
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

        _ = try Note.withLegacyFontSizeFallback(18) {
            try decoder.decode(Note.self, from: Data(json.utf8))
        }

        let second = try decoder.decode(Note.self, from: Data(json.utf8))
        XCTAssertEqual(second.fontSize, NoteFontSize.defaultValue)
    }
}
