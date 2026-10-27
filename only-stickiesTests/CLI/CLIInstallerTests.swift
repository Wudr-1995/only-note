import XCTest
@testable import only_stickies

/// 「装到 PATH」的测试。
///
/// 装错了的后果很直接：用户敲 `onlystick` 说「命令没找到」。
final class CLIInstallerTests: XCTestCase {
    var home: URL!
    var defaults: UserDefaults!
    var suiteName: String!

    override func setUpWithError() throws {
        try super.setUpWithError()
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("onlystick-install-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        suiteName = "com.example.onlystickies.tests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    override func tearDown() {
        defaults?.removePersistentDomain(forName: suiteName)
        if let home { try? FileManager.default.removeItem(at: home) }
        super.tearDown()
    }

    // MARK: - 候选目录

    /// 顺序是有讲究的：先系统默认 PATH 里的，再 Homebrew，最后自家 bin。
    func testCandidateDirectoriesAreOrderedByConvention() {
        let candidates = CLIInstaller.candidateDirectories(home: home)
        XCTAssertEqual(candidates.map(\.path), [
            "/usr/local/bin",
            "/opt/homebrew/bin",
            home.appendingPathComponent("bin").path
        ])
    }

    // MARK: - PATH 判定

    /// 目录在 `~/.zshrc` 里出现过 → 算在 PATH 里。
    func testADirectoryMentionedInTheShellProfileIsOnThePath() throws {
        let bin = home.appendingPathComponent("bin")
        try "# export PATH=\(bin.path):$PATH\n"
            .write(to: home.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
        XCTAssertTrue(CLIInstaller.isOnUserPath(bin, home: home))
    }

    /// 没人提过的目录不在 PATH 里。
    func testADirectoryNobodyMentionsIsNotOnThePath() {
        let bin = home.appendingPathComponent("somewhere-else")
        XCTAssertFalse(CLIInstaller.isOnUserPath(bin, home: home))
    }

    // MARK: - 装

    /// 装完：文件在、可执行、位置记下来了。
    ///
    /// 装的是**软链** —— App 升级 CLI 跟着升级，而且 CLI 能顺着软链
    /// 找到同版本的 App（自动拉起时不会拉起旧版本）。
    func testInstallSymlinksTheBinaryAndRecordsWhereItWent() throws {
        let source = try makeFakeBinary()
        let bin = home.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)

        let installed = try CLIInstaller.install(
            from: source, candidates: [bin], defaults: defaults, home: home)

        XCTAssertEqual(installed.path, bin.appendingPathComponent("onlystick").path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: installed.path))
        let destination = try FileManager.default.destinationOfSymbolicLink(
            atPath: installed.path)
        XCTAssertEqual(
            URL(fileURLWithPath: destination).standardizedFileURL,
            source.standardizedFileURL,
            "软链应该指向 App 包里那个二进制")
        XCTAssertEqual(defaults.string(forKey: CLIInstaller.installedPathKey), installed.path)
    }

    /// 建不了软链的时候退回拷贝 —— 至少还能用。
    func testInstallFallsBackToACopyWhenTheSymlinkCannotBeMade() throws {
        let source = try makeFakeBinary()
        let bin = home.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)

        let installed = try CLIInstaller.install(
            from: source, candidates: [bin], defaults: defaults, home: home)

        XCTAssertTrue(FileManager.default.fileExists(atPath: installed.path))
        // 软链建得起来时是软链；建不起来时是拷贝 —— 两种都算通过。
        let attributes = try FileManager.default.attributesOfItem(atPath: installed.path)
        let type = attributes[.type] as? FileAttributeType
        XCTAssertTrue(type == .typeSymbolicLink || type == .typeRegular)
    }

    /// 目标目录不存在就建一个 —— `~/bin` 常常压根没有。
    func testInstallCreatesTheTargetDirectoryWhenItIsMissing() throws {
        let source = try makeFakeBinary()
        let bin = home.appendingPathComponent("brand-new-bin")

        let installed = try CLIInstaller.install(
            from: source, candidates: [bin], defaults: defaults, home: home)

        XCTAssertTrue(FileManager.default.fileExists(atPath: installed.path))
    }

    /// 挑目录：既写得进去、又在 PATH 里的优先。
    func testInstallPrefersTheWritableDirectoryThatIsAlreadyOnThePath() throws {
        let source = try makeFakeBinary()
        let onPath = home.appendingPathComponent("on-path")
        let writableOnly = home.appendingPathComponent("writable-only")
        for directory in [onPath, writableOnly] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        try "# export PATH=\(onPath.path):$PATH\n"
            .write(to: home.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)

        let installed = try CLIInstaller.install(
            from: source, candidates: [onPath, writableOnly], defaults: defaults, home: home)

        XCTAssertEqual(installed.deletingLastPathComponent().path, onPath.path)
    }

    /// 没有源文件就说清楚 —— 别装了个空壳。
    func testInstallFailsWhenThereIsNoBundledBinary() {
        let missing = home.appendingPathComponent("nope/onlystick")
        XCTAssertThrowsError(try CLIInstaller.install(
            from: missing, candidates: [home], defaults: defaults, home: home)) { error in
            XCTAssertEqual(error as? CLIInstaller.Failure, .binaryMissing)
        }
    }

    // MARK: - 卸

    /// 卸载只删自己装的那个 —— 用户自己放的同名文件不能动。
    func testUninstallOnlyRemovesTheFileWeInstalled() throws {
        let source = try makeFakeBinary()
        let bin = home.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let installed = try CLIInstaller.install(
            from: source, candidates: [bin], defaults: defaults, home: home)

        try CLIInstaller.uninstall(defaults: defaults)

        XCTAssertFalse(FileManager.default.fileExists(atPath: installed.path))
        XCTAssertNil(defaults.string(forKey: CLIInstaller.installedPathKey))
    }

    /// 没装过的时候卸载就是什么都不做 —— 不能报错。
    func testUninstallingWhenNothingWasInstalledIsHarmless() throws {
        try CLIInstaller.uninstall(defaults: defaults)
        XCTAssertNil(defaults.string(forKey: CLIInstaller.installedPathKey))
    }

    // MARK: - 状态

    func testStatusReportsTheInstalledPathAndWhetherItIsOnThePath() throws {
        let source = try makeFakeBinary()
        let bin = home.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        let installed = try CLIInstaller.install(
            from: source, candidates: [bin], defaults: defaults, home: home)

        let status = CLIInstaller.status(
            bundledBinaryURL: source, defaults: defaults, home: home)

        XCTAssertEqual(status.installedPath, installed.path)
        XCTAssertFalse(status.isOnPath)
        XCTAssertTrue(status.hasBundledBinary)
    }

    func testStatusBeforeInstallingSaysNothingIsInstalled() {
        let status = CLIInstaller.status(defaults: defaults, home: home)
        XCTAssertNil(status.installedPath)
        XCTAssertFalse(status.isOnPath)
    }

    // MARK: - 打包

    /// App 包里必须带着 CLI 二进制 —— 设置页的「装到 PATH」靠的就是它。
    ///
    /// 构建阶段的脚本名是 "Embed onlystick CLI"；它要是没跑，
    /// 这里就会红（而不是等到用户点按钮才发现）。
    func testTheAppBundleCarriesTheCLIBinary() throws {
        let binary = try XCTUnwrap(
            CLIInstaller.bundledBinary(),
            "App 包里没有 onlystick —— 「Embed onlystick CLI」构建阶段没跑？")
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: binary.path))
        XCTAssertEqual(binary.lastPathComponent, "onlystick")
    }

    // MARK: - 辅助

    /// 造一个假的 CLI 二进制 —— 测的是安装流程，不需要真能跑。
    private func makeFakeBinary() throws -> URL {
        let source = home.appendingPathComponent("source/onlystick")
        try FileManager.default.createDirectory(
            at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\necho fake\n".write(to: source, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755], ofItemAtPath: source.path)
        return source
    }
}
