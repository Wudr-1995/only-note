import XCTest
@testable import only_stickies

final class StorageLocationTests: XCTestCase {
    /// iCloud Drive 的路径里有 `com~apple~CloudDocs` 这个容器目录名。
    ///
    /// 用户不认识它 —— 设置页要显示 "iCloud Drive" 这个产品名，
    /// 不能把这串内部实现名甩给用户当标题。
    func testDetectsICloudDrivePaths() {
        let icloud = URL(fileURLWithPath:
            "/Users/someone/Library/Mobile Documents/com~apple~CloudDocs/only-stickies")
        XCTAssertTrue(StorageLocation.isICloudDrive(icloud))
        XCTAssertEqual(StorageLocation.displayName(for: icloud, isDefault: false), L10n.string("iCloud Drive"))
        XCTAssertEqual(StorageLocation.symbolName(for: icloud), "icloud")
    }

    func testLocalFoldersUseTheirOwnName() {
        let local = URL(fileURLWithPath: "/Users/someone/Documents/only-stickies")
        XCTAssertFalse(StorageLocation.isICloudDrive(local))
        XCTAssertEqual(StorageLocation.displayName(for: local, isDefault: false), "only-stickies")
        XCTAssertEqual(StorageLocation.symbolName(for: local), "folder")
    }

    func testDefaultLocationIsCalledOutAsSuch() {
        let defaultURL = URL(fileURLWithPath: "/Users/someone/Documents/only-stickies")
        XCTAssertEqual(
            StorageLocation.displayName(for: defaultURL, isDefault: true),
            L10n.string("Default Location")
        )
    }
}
