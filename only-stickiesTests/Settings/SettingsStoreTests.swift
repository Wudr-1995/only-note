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

    func testDefaultFontSizeIsClampedToSupportedRange() {
        store.defaultFontSize = 4
        XCTAssertEqual(store.defaultFontSize, 10.0)

        store.defaultFontSize = 42
        XCTAssertEqual(store.defaultFontSize, 20.0)
    }

    func testHasOnboardedRoundTrips() {
        XCTAssertFalse(store.hasOnboarded)
        store.hasOnboarded = true
        XCTAssertTrue(store.hasOnboarded)
    }

    func testCurrentStorageURLDefaultsToNotesRootURL() {
        XCTAssertEqual(store.currentStorageURL, store.notesRootURL)
        XCTAssertTrue(store.usesDefaultStorageURL)
    }

    func testDocumentsFolderSelectionUsesOnlyStickiesSubfolder() {
        let documentsURL = FileManager.default.urls(
            for: .documentDirectory, in: .userDomainMask).first!

        let normalized = store.normalizedStorageURL(for: documentsURL)

        XCTAssertEqual(normalized, documentsURL.appendingPathComponent("only-stickies"))
    }

    func testDedicatedFolderSelectionIsUnchanged() {
        let dedicatedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-custom-\(UUID().uuidString)")

        XCTAssertEqual(store.normalizedStorageURL(for: dedicatedURL), dedicatedURL)
    }

    func testInvalidStorageBookmarkIsCleared() {
        defaults.set(Data([0, 1, 2, 3]), forKey: "storagePathBookmark")

        XCTAssertNil(store.resolveStorageBookmark())
        XCTAssertNil(defaults.data(forKey: "storagePathBookmark"))
    }

    func testClearStorageBookmarkReturnsToDefaultStorage() {
        defaults.set(Data([0, 1, 2, 3]), forKey: "storagePathBookmark")

        store.clearStorageBookmark()

        XCTAssertNil(defaults.data(forKey: "storagePathBookmark"))
        XCTAssertNil(store.resolveStorageBookmark())
    }
}
