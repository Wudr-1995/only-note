import XCTest
@testable import only_stickies

final class SettingsStoreTests: XCTestCase {
    var defaults: UserDefaults!
    var store: SettingsStore!
    var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "test.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        store = SettingsStore(defaults: defaults)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testDefaultColorReturnsYellowWhenUnset() {
        XCTAssertEqual(store.defaultColor, .yellow)
    }

    func testDefaultColorRoundTrips() {
        store.defaultColor = .blue
        XCTAssertEqual(store.defaultColor, .blue)
    }

    func testDefaultColorFallsBackToYellowForUnknownRaw() {
        defaults.set("nonexistent", forKey: "defaultColor")
        XCTAssertEqual(store.defaultColor, .yellow)
    }

    func testDefaultFontSizeReturnsThirteenWhenUnset() {
        XCTAssertEqual(store.defaultFontSize, 13.0)
    }

    func testDefaultFontSizeRoundTrips() {
        store.defaultFontSize = 16
        XCTAssertEqual(store.defaultFontSize, 16.0)
    }

    func testHasOnboardedRoundTrips() {
        XCTAssertFalse(store.hasOnboarded)
        store.hasOnboarded = true
        XCTAssertTrue(store.hasOnboarded)
    }
}
