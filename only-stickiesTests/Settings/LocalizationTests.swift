import XCTest
@testable import only_stickies

/// 本地化守卫。
///
/// - 中文表的键必须跟英文表**完全一致** —— 不多不少。
/// - 代码里用到的每个键都必须在表里 —— 新加一个字符串却忘了翻译，
///   这条测试会红。
final class LocalizationTests: XCTestCase {
    /// 源码目录（用 `#filePath` 定位，不依赖当前工作目录）。
    private var sourceRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    func testTheChineseTableHasExactlyTheSameKeysAsTheEnglishOne() throws {
        let english = try table(named: "en")
        let chinese = try table(named: "zh-Hans")

        XCTAssertFalse(english.isEmpty, "英文表是空的 —— 资源没进 bundle？")
        XCTAssertEqual(
            Set(chinese.keys).subtracting(english.keys),
            [],
            "中文表里有英文表没有的键"
        )
        XCTAssertEqual(
            Set(english.keys).subtracting(chinese.keys),
            [],
            "中文表漏翻译：\(Set(english.keys).subtracting(chinese.keys).sorted())"
        )
    }

    func testNoTranslationIsEmpty() throws {
        for (locale, entries) in [("en", try table(named: "en")), ("zh-Hans", try table(named: "zh-Hans"))] {
            for (key, value) in entries where value.trimmingCharacters(in: .whitespaces).isEmpty {
                XCTFail("\(locale) 表里的 \"\(key)\" 是空的")
            }
        }
    }

    /// 代码里用到的每个键都必须在表里。
    ///
    /// 扫源码里的 `L10n.string("…")`、`Text("…")`、`Button("…")` 这类字面量。
    func testEveryKeyUsedInTheCodeExistsInTheTable() throws {
        let english = try table(named: "en")
        let used = try keysUsedInSource()

        XCTAssertFalse(used.isEmpty, "一个键都没扫到 —— 扫描规则坏了？")
        let missing = used.keys.filter { english[$0] == nil }.sorted()
        XCTAssertEqual(missing, [], "这些字符串没进本地化表：\(missing)")
    }

    /// 带占位符的字符串不能崩。
    ///
    /// 格式化字符串曾经把 Swift 的 `[CVarArg]` 直接喂给
    /// `String(format:arguments:)` —— 那是未定义行为，实测 SIGSEGV。
    func testFormattedStringsDoNotCrash() {
        XCTAssertFalse(L10n.string("%d stickies · %@ on disk", 3, "12 KB").isEmpty)
        XCTAssertFalse(L10n.string("1 sticky · %@ on disk", "12 KB").isEmpty)
    }

    /// 中文表里的每个键都得真的不一样（不然等于没翻）。
    func testChineseTranslationsAreActuallyDifferent() throws {
        let english = try table(named: "en")
        let chinese = try table(named: "zh-Hans")
        for (key, chineseValue) in chinese {
            guard let englishValue = english[key] else { continue }
            // 这些是专有名词/快捷键，中英文一样是正常的。
            let exempt: Set<String> = ["Aa", "iCloud Drive", "Mono"]
            if exempt.contains(key) { continue }
            XCTAssertNotEqual(
                chineseValue,
                englishValue,
                "\"\(key)\" 的中文跟英文一样 —— 忘了翻？"
            )
        }
    }

    // MARK: - Helpers

    /// 从 app bundle 里读一张本地化表。
    ///
    /// 注意：`.strings` 进 bundle 后会被 Xcode **编译成二进制 plist**，
    /// 当文本读会报 "格式不正确"（NSCocoaErrorDomain 259）。
    private func table(named locale: String) throws -> [String: String] {
        let lproj = try XCTUnwrap(
            Bundle.main.url(forResource: locale, withExtension: "lproj"),
            "bundle 里找不到 \(locale).lproj"
        )
        let url = lproj.appendingPathComponent("Localizable.strings")
        let data = try Data(contentsOf: url)
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        let table = try XCTUnwrap(plist as? [String: String], "\(locale).lproj 不是字符串表")
        return table
    }

    /// 扫源码里用到的本地化键。
    private func keysUsedInSource() throws -> [String: Set<String>] {
        let swiftDir = sourceRoot.appendingPathComponent("only-stickies")
        let patternStrings = [
            #"L10n\.string\(\s*"((?:[^"\\]|\\.)*)""#,
            #"\b(?:Text|Button|Label|Toggle)\(\s*"((?:[^"\\]|\\.)*)""#,
            #"\.help\(\s*"((?:[^"\\]|\\.)*)""#,
            #"\.accessibilityLabel\(\s*"((?:[^"\\]|\\.)*)""#,
            #"setAccessibilityLabel\(\s*"((?:[^"\\]|\\.)*)""#,
            #"placeholderString\s*=\s*"((?:[^"\\]|\\.)*)""#
        ]
        var patterns: [NSRegularExpression] = []
        for pattern in patternStrings {
            patterns.append(try NSRegularExpression(pattern: pattern))
        }

        var used: [String: Set<String>] = [:]
        let files = try swiftSourceFiles(in: swiftDir)
        XCTAssertFalse(files.isEmpty, "找不到源码文件：\(swiftDir.path)")

        for file in files {
            let contents = try String(contentsOf: file, encoding: .utf8)
            // 注释里的示例不算 —— 只扫代码。
            // 要连 `///` 文档注释一起去掉，所以不能简单按 "//" 切。
            let noBlockComments = contents.replacingOccurrences(
                of: "/\\*[\\s\\S]*?\\*/", with: "", options: .regularExpression)
            let code = noBlockComments.replacingOccurrences(
                of: "//[^\\n]*", with: "", options: .regularExpression)
            for regex in patterns {
                let ns = code as NSString
                regex.enumerateMatches(in: code, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
                    guard let match, match.numberOfRanges >= 2 else { return }
                    let key = ns.substring(with: match.range(at: 1))
                        .replacingOccurrences(of: "\\\"", with: "\"")
                    used[key, default: []].insert(file.lastPathComponent)
                }
            }
        }
        return used
    }

    /// 源码文件清单。
    ///
    /// **运行时既不要遍历目录，也不要去列 `~/Documents`。** 源码在用户的
    /// `~/Documents` 下面，那是 iCloud 云盘管的目录：列它要走 FileProvider
    /// 守护进程来回一趟（实测 2.3 秒），云盘正忙的时候能卡好几分钟 ——
    /// 整个测试就挂在那儿，看起来像代码有问题。
    ///
    /// 构建时（`Copy sources for the localization check`）会把源码拷一份到
    /// DerivedData 里、并写好文件清单。测试只**读文件**，不列目录 ——
    /// 单个文件的读取是快的，目录遍历不是。
    ///
    /// 拷贝不在就直接失败，不退回目录遍历：宁可这条测试红，
    /// 也不能让它把整个测试进程挂死。
    private func swiftSourceFiles(in directory: URL) throws -> [URL] {
        if let copied = copiedSourceFiles(), !copied.isEmpty { return copied }
        XCTFail("""
            找不到构建时拷过来的源码副本（LocalizationScan）。
            检查 only-stickiesTests target 的 "Copy sources for the localization check" \
            构建阶段还在不在 —— 没有它这条测试没法扫源码。
            """)
        return []
    }

    /// 构建时拷过来的那一份源码。
    private func copiedSourceFiles() -> [URL]? {
        // 锚点用宿主 App 的位置（Products/Debug/only-stickies.app 的上一级）——
        // 测试 bundle 自己落在哪儿不一定好猜。
        var roots: [URL] = []
        roots.append(Bundle.main.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("LocalizationScan"))
        roots.append(Bundle(for: Self.self).bundleURL.deletingLastPathComponent()
            .appendingPathComponent("LocalizationScan"))
        for root in roots {
            let list = root.appendingPathComponent("files.txt")
            guard let contents = try? String(contentsOf: list, encoding: .utf8) else { continue }
            let files = contents
                .split(separator: "\n")
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { $0.hasSuffix(".swift") }
                .map { root.appendingPathComponent($0) }
            if !files.isEmpty { return files }
        }
        return nil
    }
}
