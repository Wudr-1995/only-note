import XCTest
@testable import only_stickies

/// 参数解析的测试。
///
/// 解析错了比解析慢糟糕得多 —— 命令跑歪了还会写用户的便签。
final class CLIParserTests: XCTestCase {

    // MARK: - 基本命令

    func testWindowCommandsAndExportRequireTheApp() throws {
        for name in ["show", "hide"] {
            let invocation = try CLIParser.parse([name, "abc"])
            XCTAssertEqual(invocation.request.ids, ["abc"])
            XCTAssertFalse(invocation.allowsOffline)
            XCTAssertThrowsError(try CLIParser.parse([name]))
        }
        XCTAssertFalse(try CLIParser.parse(["focus"]).allowsOffline)
        XCTAssertFalse(try CLIParser.parse(["export", "--out", "/tmp"]).allowsOffline)
    }

    func testListNeedsNoArguments() throws {
        let invocation = try CLIParser.parse(["list"])
        XCTAssertEqual(invocation.request.cmd, CLICommand.list)
        XCTAssertFalse(invocation.isWrite)
        XCTAssertTrue(invocation.allowsOffline)
    }

    func testSetTextTakesTheBodyFromTheTextOption() throws {
        let invocation = try CLIParser.parse(["set-text", "abc", "--text", "hello"])
        XCTAssertEqual(invocation.request.cmd, CLICommand.setText)
        XCTAssertEqual(invocation.request.body, "hello")
        XCTAssertEqual(invocation.request.ids, ["abc"])
        XCTAssertTrue(invocation.isWrite)
        XCTAssertFalse(invocation.allowsOffline, "写命令不能离线跑")
    }

    func testSeveralIDsBecomeABatch() throws {
        let invocation = try CLIParser.parse(["set-color", "a", "b", "c", "--color", "blue"])
        XCTAssertEqual(invocation.request.ids, ["a", "b", "c"])
        XCTAssertEqual(invocation.request.args?["color"], "blue")
    }

    /// 写命令必须带 id —— 少了 id 又没 --all，就没东西可操作。
    func testAWriteCommandWithoutAnIDIsRejected() throws {
        XCTAssertThrowsError(try CLIParser.parse(["set-text", "--text", "x"]))
    }

    func testAnUnknownCommandIsRejected() throws {
        XCTAssertThrowsError(try CLIParser.parse(["frobnicate"]))
    }

    // MARK: - 开关

    /// `pin` 默认是置顶，`--off` 是取消。
    func testPinIsOnByDefaultAndOffWithTheFlag() throws {
        let on = try CLIParser.parse(["pin", "abc"])
        XCTAssertEqual(on.request.args?["pinned"], "true")

        let off = try CLIParser.parse(["pin", "abc", "--off"])
        XCTAssertEqual(off.request.args?["pinned"], "false")
    }

    /// `collapse --off` 只该影响折叠，不该顺手把置顶也关了。
    func testCollapseOffDoesNotTouchThePinnedFlag() throws {
        let invocation = try CLIParser.parse(["collapse", "abc", "--off"])
        XCTAssertEqual(invocation.request.args?["collapsed"], "false")
        XCTAssertNil(invocation.request.args?["pinned"])
    }

    func testAllIsCarriedAsAnArgument() throws {
        let invocation = try CLIParser.parse(["set-text", "--all", "--text", "x"])
        XCTAssertEqual(invocation.request.args?["all"], "true")
    }

    // MARK: - 读命令

    func testSearchTakesTheKeywordAsAPositionalArgument() throws {
        let invocation = try CLIParser.parse(["search", "needle"])
        XCTAssertEqual(invocation.request.query, "needle")
        XCTAssertTrue(invocation.allowsOffline)
    }

    func testSearchWithoutAKeywordIsRejected() throws {
        XCTAssertThrowsError(try CLIParser.parse(["search"]))
    }

    func testExportTakesTheOutputDirectory() throws {
        let invocation = try CLIParser.parse(["export", "--out", "/tmp/stickies"])
        XCTAssertEqual(invocation.request.outputPath, "/tmp/stickies")
    }

    func testJSONOutputIsRequestedWithTheFlag() throws {
        let invocation = try CLIParser.parse(["list", "--json"])
        XCTAssertTrue(invocation.wantsJSON)
    }

    // MARK: - raw

    /// `raw` 把一段 JSON 原样透传 —— Agent 想发什么就发什么。
    func testRawPassesThePayloadThrough() throws {
        let payload = #"{"cmd":"set-text","id":"abc","body":"hi"}"#
        let invocation = try CLIParser.parse(["raw", payload])
        XCTAssertEqual(invocation.request.cmd, CLICommand.setText)
        XCTAssertEqual(invocation.request.id, "abc")
        XCTAssertEqual(invocation.request.body, "hi")
        XCTAssertTrue(invocation.isWrite)
    }

    func testRawRejectsSomethingThatIsNotJSON() throws {
        XCTAssertThrowsError(try CLIParser.parse(["raw", "not json"]))
    }

    // MARK: - 输出

    /// CJK 字符占两列 —— 不按显示宽度算，表格会歪。
    ///
    /// 「黄」占两列，所以补到 6 列要补 4 个空格；「teal」占四列，补 2 个空格。
    /// 按字符数补的话，「黄」后面会补 5 个空格，这一列就比别行长一格。
    func testTablePaddingCountsWideCharactersAsTwoColumns() {
        let text = CLIFormatter.human(
            .array([
                .object([
                    "shortId": .string("AAAAAAAA"),
                    "title": .string("标题"),
                    "color": .string("yellow"),
                    "fontSize": .number(13),
                    "modifiedAt": .string("2026-10-25T10:00:00Z")
                ]),
                .object([
                    "shortId": .string("BBBBBBBB"),
                    "title": .string("teal"),
                    "color": .string("teal"),
                    "fontSize": .number(13),
                    "modifiedAt": .string("2026-10-25T10:00:00Z")
                ])
            ]),
            command: CLICommand.list)
        let lines = text.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.count, 2)
        // 「黄」两列 → 补 4 个空格；「teal」四列 → 补 2 个空格。
        XCTAssertTrue(lines[0].contains("黄    "), "实际是：\(lines[0])")
        XCTAssertTrue(lines[1].contains("teal  "), "实际是：\(lines[1])")
    }
}
