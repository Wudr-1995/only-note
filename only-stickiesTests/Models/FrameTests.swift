import XCTest
@testable import only_stickies

final class FrameTests: XCTestCase {
    func testDefaultFrame() {
        let frame = Frame.default
        XCTAssertEqual(frame.size, CGSize(width: 220, height: 160))
    }

    func testDefaultPositionIsOnActiveScreen() {
        var mock = MockScreen()
        mock.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = Frame.defaultCentered(on: mock)
        XCTAssertEqual(frame.origin.x, 850, accuracy: 0.5)
        XCTAssertEqual(frame.origin.y, 460, accuracy: 0.5)
        XCTAssertEqual(frame.size, CGSize(width: 220, height: 160))
    }

    func testCodableRoundTrip() throws {
        let original = Frame(origin: CGPoint(x: 100, y: 200), size: CGSize(width: 300, height: 250))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Frame.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}

// MARK: - Test helper (MockScreen stays in test file; ScreenInfo is in app target)

struct MockScreen: ScreenInfo {
    var frame: CGRect = .zero
}
