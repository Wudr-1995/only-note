import XCTest
@testable import only_stickies

/// 诊断日志。
///
/// 这套东西的价值全在"用户崩了之后还能看到点什么"，
/// 所以测的都是**文件真的落盘了没有**。
final class DiagnosticsTests: XCTestCase {
    private var logDirectory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        // 指到临时目录去，别碰真实日志。
        logDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-diagnostics-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        Diagnostics.logDirectoryOverride = logDirectory
    }

    override func tearDownWithError() throws {
        Diagnostics.logDirectoryOverride = nil
        try? FileManager.default.removeItem(at: logDirectory)
        try super.tearDownWithError()
    }

    func testInstallingCreatesTheLogDirectoryAndAFile() {
        Diagnostics.install()

        XCTAssertTrue(FileManager.default.fileExists(atPath: Diagnostics.logDirectory.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: Diagnostics.logFileURL.path),
                      "装完诊断之后应该有日志文件")
    }

    func testLoggingAppendsALine() throws {
        Diagnostics.install()
        Diagnostics.log("存储位置换了")

        let contents = try String(contentsOf: Diagnostics.logFileURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("存储位置换了"))
        XCTAssertTrue(contents.contains("launched"), "启动那一行应该在")
    }

    func testTheLogTailShowsTheLastLines() throws {
        Diagnostics.install()
        Diagnostics.log("第一行")
        Diagnostics.log("第二行")

        let tail = Diagnostics.logTail()
        XCTAssertTrue(tail.contains("第一行"))
        XCTAssertTrue(tail.contains("第二行"))
    }

    func testACrashReportIsDetectedAndThenCleared() throws {
        XCTAssertFalse(Diagnostics.hasCrashReport())

        Diagnostics.writeCrashReport("boom")
        XCTAssertTrue(Diagnostics.hasCrashReport())
        XCTAssertTrue(try XCTUnwrap(Diagnostics.crashReportText()).contains("boom"))

        Diagnostics.clearCrashReport()
        XCTAssertFalse(Diagnostics.hasCrashReport())
    }

    func testSignalNamesAreHumanReadable() {
        XCTAssertEqual(Diagnostics.signalName(SIGSEGV), "SIGSEGV")
        XCTAssertEqual(Diagnostics.signalName(SIGABRT), "SIGABRT")
        XCTAssertEqual(Diagnostics.signalName(SIGBUS), "SIGBUS")
        XCTAssertEqual(Diagnostics.signalName(9999), "signal 9999")
    }
}
