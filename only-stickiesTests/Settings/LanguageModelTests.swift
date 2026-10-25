import XCTest
@testable import only_stickies

/// App 内语言切换。
@MainActor
final class LanguageModelTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "test.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        L10n.useBundle(.main)
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    // MARK: - 选项

    func testTheOptionsCoverSystemChineseAndEnglish() {
        XCTAssertEqual(LanguageModel.Option.allCases.count, 3)
        XCTAssertNil(LanguageModel.Option.system.code)
        XCTAssertEqual(LanguageModel.Option.zhHans.code, "zh-Hans")
        XCTAssertEqual(LanguageModel.Option.english.code, "en")
    }

    func testAnUnknownStoredCodeFallsBackToSystem() {
        XCTAssertEqual(LanguageModel.Option.option(for: nil), .system)
        XCTAssertEqual(LanguageModel.Option.option(for: "fr"), .system)
        XCTAssertEqual(LanguageModel.Option.option(for: "zh-Hans"), .zhHans)
        XCTAssertEqual(LanguageModel.Option.option(for: "en"), .english)
    }

    // MARK: - 切换

    func testSwitchingTheLanguageChangesTheBundleAndTheStrings() throws {
        let model = LanguageModel(defaults: defaults)
        // 先钉到英文 —— 这台机器的系统语言本来就是中文，
        // 直接拿"切换前"当参照会两边都是「语言」。
        model.set(.english)
        XCTAssertEqual(L10n.string("Language"), "Language")

        model.set(.zhHans)

        XCTAssertEqual(model.code, "zh-Hans")
        XCTAssertEqual(L10n.string("Language"), "语言")
    }

    func testSwitchingBackToEnglishRestoresTheEnglishStrings() throws {
        let model = LanguageModel(defaults: defaults)
        model.set(.zhHans)
        XCTAssertEqual(L10n.string("Language"), "语言")

        model.set(.english)
        XCTAssertEqual(L10n.string("Language"), "Language")
    }

    func testFollowingTheSystemUsesTheMainBundle() throws {
        let model = LanguageModel(defaults: defaults)
        model.set(.zhHans)
        model.set(.system)

        XCTAssertNil(model.code)
        XCTAssertNil(model.locale, "跟随系统的时候不该有指定 locale")
        XCTAssertEqual(L10n.bundle, Bundle.main)
    }

    func testTheChosenLanguageSurvivesARestart() throws {
        let model = LanguageModel(defaults: defaults)
        model.set(.zhHans)

        // 新开一个 —— 模拟重启。
        let restarted = LanguageModel(defaults: defaults)
        XCTAssertEqual(restarted.code, "zh-Hans")
        XCTAssertEqual(L10n.string("Language"), "语言")
    }

    func testChoosingTheSameLanguageTwiceChangesNothing() throws {
        let model = LanguageModel(defaults: defaults)
        model.set(.english)
        let bundleAfterFirst = L10n.bundle

        model.set(.english)

        XCTAssertEqual(L10n.bundle, bundleAfterFirst)
    }

    func testTheLanguageChangeNotificationIsPosted() throws {
        let model = LanguageModel(defaults: defaults)
        var notified = false
        let token = NotificationCenter.default.addObserver(
            forName: .appLanguageDidChange, object: nil, queue: nil
        ) { _ in
            notified = true
        }
        defer { NotificationCenter.default.removeObserver(token) }

        model.set(.zhHans)

        XCTAssertTrue(notified, "切语言要发通知 —— 主菜单和便签的 tooltip 靠它刷新")
    }

    func testTheStoredValueUsesTheSystemKeywordForFollowingTheSystem() throws {
        let model = LanguageModel(defaults: defaults)
        model.set(.zhHans)
        model.set(.system)

        XCTAssertEqual(defaults.string(forKey: "appLanguage"), "system")
    }

    /// 主菜单的标题要跟着语言走。
    ///
    /// 菜单是建的时候定死的 —— 不重建的话切了语言菜单还是旧的。
    func testTheMainMenuFollowsTheSelectedLanguage() throws {
        let storage = try TestStorage()
        let store = try NoteStore(rootURL: storage.url)
        let windowManager = WindowManager(store: store)
        let model = LanguageModel(defaults: defaults)

        model.set(.english)
        let englishMenu = AppDelegate.buildMainMenu(windowManager: windowManager)
        let englishEdit = try XCTUnwrap(englishMenu.item(withTitle: "Edit")?.submenu)
        XCTAssertNotNil(englishEdit.item(withTitle: "Undo"))

        model.set(.zhHans)
        let chineseMenu = AppDelegate.buildMainMenu(windowManager: windowManager)
        let chineseEdit = try XCTUnwrap(chineseMenu.item(withTitle: "编辑")?.submenu)
        XCTAssertNotNil(chineseEdit.item(withTitle: "撤销"))
    }
}
