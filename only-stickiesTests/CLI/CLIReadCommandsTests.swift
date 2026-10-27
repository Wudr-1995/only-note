import XCTest
@testable import only_stickies

/// 只读命令的测试 —— 这部分 App 和 CLI 共用，两边算出来的东西必须一样。
final class CLIReadCommandsTests: XCTestCase {
    var storage: TestStorage!
    var store: NoteStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storage = try TestStorage()
        try storage.bootstrap()
        store = try NoteStore(rootURL: storage.url)
    }

    // MARK: - id 解析

    /// 完整 uuid 直接认。
    func testResolveAcceptsAFullUUID() throws {
        let id = UUID()
        try seed([id], bodies: ["hello"])
        XCTAssertEqual(try CLIReadCommands.resolve(id.uuidString, store: store), id)
    }

    /// 前缀能解析 —— 像 git 那样给个开头就够。
    func testResolveAcceptsAPrefix() throws {
        let id = UUID()
        try seed([id], bodies: ["hello"])
        let prefix = String(id.uuidString.prefix(8))
        XCTAssertEqual(try CLIReadCommands.resolve(prefix, store: store), id)
    }

    /// 前缀对不上就说找不到，别猜。
    func testResolveFailsWhenNothingMatches() throws {
        try seed([UUID()], bodies: ["hello"])
        XCTAssertThrowsError(try CLIReadCommands.resolve("zzzzzzzz", store: store)) { error in
            guard case CLIError.notFound = error else {
                return XCTFail("应该是 notFound，实际是 \(error)")
            }
        }
    }

    /// 前缀对上一张以上 —— 说清楚是哪几张，别替用户挑一张。
    func testResolveFailsWhenThePrefixIsAmbiguous() throws {
        // 造两个 id 前缀相同的便签。
        let base = "AAAAAAAA-0000-0000-0000-000000000000"
        let first = UUID(uuidString: base)!
        let second = UUID(uuidString: "AAAAAAAA-1111-1111-1111-111111111111")!
        try seed([first, second], bodies: ["a", "b"])
        XCTAssertThrowsError(try CLIReadCommands.resolve("AAAAAAAA", store: store)) { error in
            guard case CLIError.ambiguous = error else {
                return XCTFail("应该是 ambiguous，实际是 \(error)")
            }
        }
    }

    // MARK: - list / search / stats

    func testListDescribesEveryNote() throws {
        let id = UUID()
        try seed([id], bodies: ["# 标题\n正文"])
        let result = try CLIReadCommands.list(store: store, isOpen: { _ in true })
        let items = try XCTUnwrap(result.arrayValue)
        XCTAssertEqual(items.count, 1)
        let object = try XCTUnwrap(items.first?.objectValue)
        XCTAssertEqual(object["id"]?.stringValue, id.uuidString)
        XCTAssertEqual(object["shortId"]?.stringValue, String(id.uuidString.prefix(8)))
        XCTAssertEqual(object["title"]?.stringValue, "标题")
        XCTAssertEqual(object["open"]?.boolValue, true)
        XCTAssertEqual(object["characters"]?.numberValue, 7)
    }

    /// 搜索要给出命中的**行号** —— Agent 要的是这个，不是整篇正文。
    func testSearchReportsMatchingLinesWithNumbers() throws {
        let id = UUID()
        try seed([id], bodies: ["第一行\nneedle 在这里\n第三行"])
        let result = try CLIReadCommands.search(store: store, query: "needle")
        let items = try XCTUnwrap(result.arrayValue)
        XCTAssertEqual(items.count, 1)
        let matches = try XCTUnwrap(items.first?.objectValue?["matches"]?.arrayValue)
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.objectValue?["line"]?.numberValue, 2)
        XCTAssertEqual(matches.first?.objectValue?["text"]?.stringValue, "needle 在这里")
    }

    /// 搜索不区分大小写。
    func testSearchIgnoresCase() throws {
        try seed([UUID()], bodies: ["Needle"])
        let result = try CLIReadCommands.search(store: store, query: "needle")
        XCTAssertEqual(try XCTUnwrap(result.arrayValue).count, 1)
    }

    /// limit 是结果条数上限。
    func testSearchRespectsTheLimit() throws {
        try seed([UUID(), UUID(), UUID()], bodies: ["needle", "needle", "needle"])
        let result = try CLIReadCommands.search(store: store, query: "needle", limit: 2)
        XCTAssertEqual(try XCTUnwrap(result.arrayValue).count, 2)
    }

    func testStatsReportsCountsAndStoragePath() throws {
        try seed([UUID(), UUID()], bodies: ["a", "bb"])
        let result = try CLIReadCommands.stats(store: store)
        let object = try XCTUnwrap(result.objectValue)
        XCTAssertEqual(object["stickies"]?.numberValue, 2)
        XCTAssertEqual(object["storagePath"]?.stringValue, storage.url.path)
        XCTAssertGreaterThan(try XCTUnwrap(object["bytesOnDisk"]?.numberValue), 0)
    }

    // MARK: - 辅助

    /// 往库里塞几张便签。
    private func seed(_ ids: [UUID], bodies: [String]) throws {
        var db = Database(notes: [:])
        for (index, id) in ids.enumerated() {
            let stamp = Date(timeIntervalSince1970: TimeInterval(index))
            try store.writeNote(id: id, body: bodies[index])
            db.notes[id.uuidString] = Note(
                id: id, color: .yellow, frame: .default, pinned: false,
                createdAt: stamp, modifiedAt: stamp)
        }
        try store.saveDatabase(db)
    }
}
